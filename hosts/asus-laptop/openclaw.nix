{ config, inputs, lib, pkgs, vars, ... }:

# OpenClaw trial (spec: asustor openclaw-trial). Build-only until approved.
# Runs as a Home Manager systemd *user* service for `miguel` (not a dedicated
# unprivileged user: nix-openclaw only supports user services).
# Secrets live outside the Nix store; this file holds paths only.

let
  home = "/home/${vars.user}";
  stateDir = "${home}/.openclaw-trial"; # local disk, not NFS
  secretsRoot = "/var/lib/openclaw-trial";
  secrets = "${secretsRoot}/secrets";
  stt = import ./stt { inherit pkgs; };
  mcp = import ./mcp/wrappers.nix { inherit pkgs; lib = pkgs.lib; inherit secrets; dataDir = stateDir; };
  grp = config.users.users.${vars.user}.group;
in
{
  # Keep the user manager (and the gateway) running without a login session.
  users.users.${vars.user}.linger = true;

  # Parent is root-only for writes but traversable (0711) so the service user can
  # reach its own files. Secrets dir is readable but not writable by the service
  # user; files are 0600 owned by the service user. Created empty on purpose:
  # values are delivered attended from nitro (root writes via sudo).
  systemd.tmpfiles.rules = [
    "d ${secretsRoot} 0711 root root -"
    "d ${secrets} 0750 root ${config.users.users.${vars.user}.group} -"
    "f ${secrets}/telegram-token 0600 ${vars.user} ${config.users.users.${vars.user}.group} -"
    "f ${secrets}/brave-api-key 0600 ${vars.user} ${config.users.users.${vars.user}.group} -"
    "f ${secrets}/inference-api-key 0600 ${vars.user} ${config.users.users.${vars.user}.group} -"
    "f ${secrets}/gateway-token 0600 ${vars.user} ${config.users.users.${vars.user}.group} -"
    "f ${secrets}/opencode-go-api-key 0600 ${vars.user} ${grp} -"
    "f ${secrets}/purelymail-address 0600 ${vars.user} ${grp} -"
    "f ${secrets}/purelymail-allowed-recipients 0600 ${vars.user} ${grp} -"
    "f ${secrets}/purelymail-password 0600 ${vars.user} ${grp} -"
    "f ${secrets}/ha-mcp-url 0600 ${vars.user} ${grp} -"
  ];

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit inputs vars; };
    users.${vars.user} = {
      imports = [ inputs.nix-openclaw.homeManagerModules.openclaw ];

      home.username = vars.user;
      home.homeDirectory = home;
      home.stateVersion = "26.11";

      # nix-openclaw defines the service but does not install it into the
      # user manager's default target. This makes it start at boot under linger.
      systemd.user.services.openclaw-gateway.Install.WantedBy = [ "default.target" ];

      programs.openclaw = {
        enable = true;
        installApp = false;
        stateDir = stateDir;
        workspaceDir = "${stateDir}/workspace";

        # Values are file paths, read by the gateway wrapper at start-up.
        # Empty/missing file makes startup fail instead of falling back.
        environment = {
          OPENCLAW_GATEWAY_TOKEN = "${secrets}/gateway-token";
          BRAVE_API_KEY = "${secrets}/brave-api-key";
          CLIPROXYAPI_API_KEY = "${secrets}/inference-api-key";
          OPENCODE_API_KEY = "${secrets}/opencode-go-api-key";
          MAIL_IMAP_USER = "${secrets}/purelymail-address";
          MAIL_IMAP_PASSWORD = "${secrets}/purelymail-password";
          HA_MCP_URL = "${secrets}/ha-mcp-url";
          CLAWHUB_DISABLE_TELEMETRY = "1";
        };

        # Chromium on the gateway PATH only.
        runtimePlugins = [ "brave" ];
        runtimePackages = [ pkgs.chromium config.virtualisation.podman.package ];

        config = {
          gateway = {
            mode = "local";
            bind = "loopback";
            port = 18789;
            resources.profile = "lean";
            # token comes from OPENCLAW_GATEWAY_TOKEN (file above)
          };

          browser = {
            enabled = true;
            headless = true;
            executablePath = "${pkgs.chromium}/bin/chromium";
            # Explicit empty policy: default (strict) SSRF protection, no
            # private-network allowance. Must stay {} / unset-dangerous flags.
            ssrfPolicy = { };
          };

          commands.ownerAllowFrom = [ "telegram:52876310" ];

          channels.telegram = {
            tokenFile = "${secrets}/telegram-token";
            dmPolicy = "allowlist";
            # Owner's numeric Telegram user ID (not a secret). Only this sender is accepted.
            allowFrom = [ 52876310 ];
            groups."*".requireMention = true;
          };

          # The pinned Nix runtime packages the official Brave plugin.
          tools.web.search = {
            enabled = true;
            provider = "brave";
          };
          plugins.entries.brave.enabled = true;

          # Local speech-to-text for voice notes: transcribe.cpp + parakeet-ultra
          # Q8_0 (es/en auto-detect). Explicit model list means no auto-detected
          # hosted audio provider is tried. See hosts/asus-laptop/stt/.
          tools.media = {
            models = [
              {
                type = "cli";
                command = "${stt.openclaw-stt}/bin/openclaw-stt";
                args = [ "{{AttachmentPath}}" ];
                capabilities = [ "audio" ];
                timeoutSeconds = 300;
                maxBytes = 20971520;
              }
            ];
            audio = {
              enabled = true;
              preferredModel = "cli:${stt.openclaw-stt}/bin/openclaw-stt";
              echoTranscript = true;
              timeoutSeconds = 300;
              maxBytes = 20971520;
            };
          };

          # Stdio MCP servers (Nix-packaged, pinned; credentials from files).
          mcp.servers = {
            brave = {
              command = mcp.braveCommand;
              args = [ ];
              enabled = true;
              toolFilter.include = [ "brave_web_search" ];
            };
            email = {
              command = mcp.emailCommand;
              args = [ ];
              enabled = true;
              connectionTimeoutMs = 60000;
              # Full server, same as Pi (no toolFilter).
            };
            # Home Assistant ha-mcp (Streamable HTTP, MCP OAuth, shared operator
            # credentials, no toolFilter). URL embeds the webhook id, so it is read
            # from a file at runtime via env substitution; never in repo/store.
            ha = {
              url = "\${HA_MCP_URL}";
              transport = "streamable-http";
              auth = "oauth";
              enabled = true;
              connectionTimeoutMs = 60000;
            };
          } // lib.optionalAttrs config.services.org-kb-pilot.enable {
            # Org knowledge-base pilot (see org-kb.nix). Thin adapter over the local API.
            org_kb = {
              command = config.services.org-kb-pilot.mcpCommand;
              args = [ ];
              enabled = true;
            };
          };

          # Sandbox backend: rootless Podman (see podman.nix). Only agents that
          # opt in with sandbox.mode are sandboxed; the main agent is unchanged.
          # Image is loaded into miguel's podman store out of band (not built here).
          # Concurrency 1: one agent run at a time, so at most one sandbox exists.
          agents.defaults.maxConcurrent = 1;
          agents.defaults.sandbox = {
            mode = "off";
            backend = "podman";
            scope = "session";
            workspaceAccess = "none";
            docker = {
              image = "openclaw-sandbox:trixie-slim";
              network = "none";
              readOnlyRoot = true;
              capDrop = [ "ALL" ];
              memory = "512m";
              memorySwap = "512m";
              cpus = 1;
              pidsLimit = 128;
            };
            prune = { idleHours = 1; maxAgeDays = 1; };
          };

          # Explicit agent ownership: the main agent keeps Telegram through an
          # explicit binding. mail_reader is a restricted, sandboxed reader used
          # only by the IMAP trigger; it has no channel binding of its own.
          agents.ownership = "explicit";
          # Give managed background jobs such as Memory Dreaming an execution owner.
          agents.defaults.systemAgent.agentId = "main";
          agents.entries = {
            # Explicit ownership defaults an entry's workspace to <workspace>/<id>;
            # pin main to the existing workspace so it keeps its files and memory.
            main.workspace = "${stateDir}/workspace";
            mail_reader = {
              workspace = "${stateDir}/workspace-mail-reader";
              model = "cliproxyapi/claude-sonnet-5-5";
              sandbox = {
                mode = "all";
                scope = "session";
                workspaceAccess = "none";
              };
              tools = {
                profile = "minimal";
                allow = [ "session_status" ];
                deny = [ "group:fs" "group:runtime" "group:web" "browser" "cron" "gateway" "nodes" ];
              };
            };
          };
          bindings = [
            { agentId = "main"; match = { channel = "telegram"; accountId = "*"; }; }
          ];

          # IMAP trigger (bundled plugin): new mail in the agent mailbox wakes the
          # sandboxed mail_reader, which only summarizes. The plugin has NO
          # wildcard for allowedSenders (exact addresses or @domain only, checked
          # in matchesImapSender), so "all senders" is not expressible. Allowed:
          # the mailbox itself (self-test) and the owner's address. senderAuth.min
          # stays at the default `verified` (aligned DMARC pass).
          plugins.entries.imap = {
            enabled = true;
            config.accounts.agent = {
              host = "imap.purelymail.com";
              port = 993;
              secure = true;
              user = "\${MAIL_IMAP_USER}";
              password = { source = "env"; provider = "default"; id = "MAIL_IMAP_PASSWORD"; };
              mailbox = "INBOX";
              watch = { mode = "auto"; pollSeconds = 60; };
              allowedSenders = [ "\${MAIL_IMAP_USER}" "migueldeoleiros@gmail.com" ];
              senderAuth.min = "verified";
              agentId = "mail_reader";
              # The plugin cannot target a chat: it announces on the reader's
              # implicit "last" route, which OpenClaw refuses for isolated runs
              # ("ambiguous across conversations"). Delivery stays off; summaries
              # are kept in the reader's session transcripts.
              deliver = false;
              includeBody = true;
              maxBytes = 8000;
              timeoutSeconds = 120;
            };
          };

          # CLIProxyAPI on the NAS (OpenAI-compatible), via the LAN-restricted
          # NPM host. See asustor/services/cliproxyapi.md.
          # TODO(owner): confirm laptop resolves/reaches p.migueldeoleiros.com
          # (host allows 192.168.1.0/24 only) and the client key is enrolled.
          models.providers.cliproxyapi = {
            baseUrl = "https://p.migueldeoleiros.com/v1";
            api = "openai-completions";
            apiKey = {
              source = "env";
              provider = "default";
              id = "CLIPROXYAPI_API_KEY";
            };
            models = [
              {
                id = "claude-sonnet-5-5";
                name = "Claude Sonnet 5.5 (CLIProxyAPI)";
                input = [ "text" "image" ];
              }
            ];
          };
          # Use the existing vision-capable model with local PDF extraction.
          plugins.entries.document-extract.enabled = true;
          agents.defaults.pdfModel.primary = "cliproxyapi/claude-sonnet-5-5";

          agents.defaults.model = {
            primary = "cliproxyapi/claude-sonnet-5-5";
            fallbacks = [ "opencode-go/glm-5.3" ];
          };
        };
      };
    };
  };
}
