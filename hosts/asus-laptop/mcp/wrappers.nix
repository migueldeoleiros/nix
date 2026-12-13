# Stdio MCP wrappers for the OpenClaw trial. Credentials are read from files
# under the secrets dir (delivered from nitro over SSH); nothing is fetched at
# runtime and no keyring exists on this host.
{ pkgs, lib, secrets, dataDir }:
let
  brave = pkgs.callPackage ./brave-search-mcp-server.nix { };
  email = pkgs.callPackage ./mcp-email-server.nix { };

  # Email MCP confinement (bubblewrap). Inside the sandbox only these exist:
  # the read-only Nix store, resolver files, a private tmpfs HOME and /tmp, the
  # email DB dir, an attachments download dir (rw, the server's default
  # Downloads/mcp-email-server under HOME) and read-only "outbox" sources the
  # agent may attach: workspace/outbox plus OpenClaw's inbound media folders.
  # Secrets, the OpenClaw state DB and the rest of the home are not mounted.
  mailDir = "${dataDir}/mail";
  attachDir = "${mailDir}/Downloads/mcp-email-server";
  outboxDir = "${dataDir}/workspace/outbox";

  emailConfig = pkgs.writeText "openclaw-email.toml" ''
    db_location = ${builtins.toJSON "${dataDir}/email/db.sqlite3"}
    allowed_mutations = ["draft", "send"]
    enable_attachment_download = false
    enable_attachment_content = false
  '';

  braveWrapper = pkgs.writeShellApplication {
    name = "openclaw-brave-mcp";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      set +x
      umask 077
      f=${secrets}/brave-api-key
      [[ -s "$f" ]] || { echo "Brave MCP: missing or empty $f" >&2; exit 1; }
      BRAVE_API_KEY="$(tr -d '\r\n' < "$f")"
      [[ -n "$BRAVE_API_KEY" ]] || { echo "Brave MCP: empty key" >&2; exit 1; }
      export BRAVE_API_KEY
      export BRAVE_MCP_ENABLED_TOOLS=brave_web_search
      unset BRAVE_MCP_DISABLED_TOOLS
      cd /
      exec ${brave}/bin/brave-search-mcp-server --transport stdio
    '';
  };

  emailWrapper = pkgs.writeShellApplication {
    name = "openclaw-email-mcp";
    runtimeInputs = [ pkgs.coreutils pkgs.jq ];
    text = ''
      set +x
      umask 077
      fail() { echo "Email MCP: $*" >&2; exit 1; }

      # Drop any inherited mail-server settings.
      for v in "''${!MCP_EMAIL_SERVER_@}"; do unset "$v"; done

      readf() { [[ -s "${secrets}/$1" ]] || fail "missing or empty $1"; cat "${secrets}/$1"; }

      address="$(readf purelymail-address | tr -d '\r\n')"
      [[ "$address" =~ ^[^@[:space:]]+@[^@[:space:]]+$ ]] || fail "invalid address"

      recipients_json="$(readf purelymail-allowed-recipients | tr -d '\r\n')"
      printf '%s' "$recipients_json" | jq -es '
        def recipients:
          type == "array" and length <= 1000 and
          all(.[]; type == "string" and length > 0 and (test("[,\u0000-\u0020]") | not));
        length == 1 and (.[0] | recipients)
      ' >/dev/null 2>&1 || fail "invalid recipient policy"
      recipients="$(printf '%s' "$recipients_json" | jq -r 'join(",")')"

      password="$(readf purelymail-password)"
      [[ -n "$password" && ! "$password" =~ [[:cntrl:]] ]] || fail "invalid password"

      export MCP_EMAIL_SERVER_CONFIG_PATH=${emailConfig}
      export MCP_EMAIL_SERVER_ACCOUNT_NAME=main
      export MCP_EMAIL_SERVER_FULL_NAME="Miguel Lopez's Agent"
      export MCP_EMAIL_SERVER_EMAIL_ADDRESS="$address"
      export MCP_EMAIL_SERVER_PASSWORD="$password"
      export MCP_EMAIL_SERVER_ALLOWED_RECIPIENTS="$recipients"

      export MCP_EMAIL_SERVER_IMAP_HOST=imap.purelymail.com
      export MCP_EMAIL_SERVER_IMAP_PORT=993
      export MCP_EMAIL_SERVER_IMAP_SSL=true
      export MCP_EMAIL_SERVER_IMAP_START_SSL=false
      export MCP_EMAIL_SERVER_IMAP_VERIFY_SSL=true
      export MCP_EMAIL_SERVER_SMTP_HOST=smtp.purelymail.com
      export MCP_EMAIL_SERVER_SMTP_PORT=465
      export MCP_EMAIL_SERVER_SMTP_SSL=true
      export MCP_EMAIL_SERVER_SMTP_START_SSL=false
      export MCP_EMAIL_SERVER_SMTP_VERIFY_SSL=true

      export MCP_EMAIL_SERVER_ALLOWED_MUTATIONS=draft,send
      export MCP_EMAIL_SERVER_ACCOUNT_ALLOWED_MUTATIONS=draft,send
      export MCP_EMAIL_SERVER_ALLOW_PROTOCOL_COMMANDS=false
      export MCP_EMAIL_SERVER_ENABLE_ATTACHMENT_DOWNLOAD=false
      export MCP_EMAIL_SERVER_ENABLE_ATTACHMENT_CONTENT=false
      export MCP_EMAIL_SERVER_ALLOWED_SENDERS=""
      export MCP_EMAIL_SERVER_LOG_LEVEL=WARNING

      mkdir -p ${dataDir}/email ${attachDir} ${outboxDir}
      chmod 700 ${dataDir}/email ${mailDir} ${attachDir} ${outboxDir}

      # Only what the server needs survives into the sandbox. Everything else
      # inherited from the gateway (tokens, API keys, ...) is dropped here,
      # before bwrap, so no secret ever appears in bwrap's argv.
      export HOME=${mailDir}
      export PATH=${pkgs.coreutils}/bin
      export SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt
      export LANG=C.UTF-8
      export PYTHONDONTWRITEBYTECODE=1
      for v in $(compgen -e); do
        case "$v" in
          HOME|PATH|SSL_CERT_FILE|LANG|PYTHONDONTWRITEBYTECODE|MCP_EMAIL_SERVER_*) ;;
          *) unset "$v" ;;
        esac
      done

      exec ${pkgs.bubblewrap}/bin/bwrap \
        --unshare-all --share-net --die-with-parent --new-session \
        --cap-drop ALL \
        --ro-bind /nix/store /nix/store \
        --proc /proc --dev /dev --tmpfs /tmp \
        --ro-bind-try /etc/resolv.conf /etc/resolv.conf \
        --ro-bind-try /etc/hosts /etc/hosts \
        --ro-bind-try /etc/nsswitch.conf /etc/nsswitch.conf \
        --tmpfs ${mailDir} \
        --bind ${attachDir} ${attachDir} \
        --bind ${dataDir}/email ${dataDir}/email \
        --ro-bind-try ${outboxDir} ${outboxDir} \
        --ro-bind-try ${dataDir}/media/inbound ${dataDir}/media/inbound \
        --ro-bind-try ${dataDir}/workspace/media/inbound ${dataDir}/workspace/media/inbound \
        --chdir ${dataDir}/email \
        ${email}/bin/mcp-email-server stdio
    '';
  };
in
{
  braveCommand = "${braveWrapper}/bin/openclaw-brave-mcp";
  emailCommand = "${emailWrapper}/bin/openclaw-email-mcp";
  packages = [ braveWrapper emailWrapper ];
}
