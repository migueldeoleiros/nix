# nix-config

My NixOS and Home Manager configuration.

## Machines

| Machine | Configuration |
| --- | --- |
| Framework | NixOS + Home Manager; current work laptop |
| Nitro | NixOS + Home Manager; NVIDIA/AMD laptop |
| vm-shell | Standalone Home Manager for shell-focused Linux VMs |
| asus-laptop | Minimal headless NixOS server; ASUS X551CA, UEFI, 1 TB HDD |

## Apply changes

Run from this repository. Choose the command for the machine:

```bash
sudo nixos-rebuild switch --flake '.#miguel@framework'
sudo nixos-rebuild switch --flake '.#miguel@nitro'
home-manager switch --flake '.#miguel@vm-shell'
```

Update packages and check the configuration:

```bash
nix flake update
nix flake check
```

To build a NixOS configuration without applying it, use `build` instead of `switch`.

## Agent tooling

Pi and OpenCode are configured under `modules/home-manager/agentic-code/`.

- With a single profile enabled, the launcher is just `opencode` or `pi`; with several, use `opencode-<profile>` / `pi-<profile>`.

## Layout

- `hosts/` — machine-specific configuration
- `modules/home-manager/` — shared apps and user settings
- `modules/nixos/` — shared system settings
- `pkgs/` — custom packages
- `AGENTS.md` — conventions and configuration notes for coding agents
