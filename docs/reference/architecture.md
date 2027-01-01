# Architecture

A flake-based NixOS / nix-darwin configuration. Every host registers through one of the `mk*` builders in `lib/builders.nix`.

## Hosts

| Output                               | Platform         | Role                                  | Purpose                                                      |
| ------------------------------------ | ---------------- | ------------------------------------- | ------------------------------------------------------------ |
| `nixosConfigurations.tw-1`           | `x86_64-linux`   | NixOS server, GCP                     | Asia-Pacific exit node and PostgreSQL                        |
| `nixosConfigurations.us-1`           | `x86_64-linux`   | NixOS server, CloudCone SC2           | Self-hosted media and proxy                                  |
| `nixosConfigurations.us-2`           | `x86_64-linux`   | NixOS server, GCP                     | Password manager, monitoring hub, and heartbeat monitor      |
| `nixosConfigurations.us-3`           | `x86_64-linux`   | NixOS server, GCP                     | Remote dev host, Nix builder, and container host (on-demand) |
| `nixosConfigurations.us-4`           | `x86_64-linux`   | NixOS server, DMIT                    | Proxy, self-hosted services, and binary cache                |
| `nixosConfigurations.wsl`            | `x86_64-linux`   | NixOS-WSL workstation                 | Work development environment                                 |
| `darwinConfigurations.macbook`       | `aarch64-darwin` | macOS workstation with nix-darwin     | Personal workstation                                         |
| `packages.x86_64-linux.devvm-docker` | `x86_64-linux`   | NixOS Docker image for dev containers | Portable development container                               |

## Layout

```text
.
├── flake.nix                       # Inputs, special args, host registration, outputs
├── hosts/
│   ├── _profiles/
│   │   ├── platform/               # Hardware / runtime shape (cloudcone-sc2, container, wsl, ...)
│   │   └── role/                   # Server or workstation role
│   ├── servers/                    # NixOS servers, all personal
│   ├── workstations/
│   │   ├── personal/               # macbook (Darwin)
│   │   └── work/                   # wsl (NixOS-WSL)
│   └── images/                     # Buildable images (devvm)
├── data/                           # Static configuration and inventory
│   ├── default.nix                 # Index of shared data sets passed as special args
│   ├── backblaze.nix               # Backblaze B2 S3 endpoint
│   ├── caches.nix                  # Binary cache URLs and public keys by name
│   ├── corp-domain.nix             # Corp-internal domain
│   ├── corp-hosts.nix              # Corp-internal hostnames and URLs
│   ├── domains/                    # Domain rule lists (custom proxy, telemetry)
│   ├── keys.nix                    # SSH public keys (users, servers, workstations, builder)
│   ├── llm-models.nix              # Local gateway model aliases and billed rates
│   ├── platform-settings.nix       # Cross-platform locale, time zone, Nix, and GC settings
│   ├── servers.nix                 # Deployment inventory, including SSH and optional proxy settings
│   ├── ssh.nix                     # SSH port shared by every sshd and client entry
│   └── tailscale.nix               # Tailscale address ranges and internal domains
├── lib/                            # Pure helpers and framework code
│   ├── default.nix                 # Repository helper namespace exposed as repoLib
│   ├── aria2.nix                   # Shared aria2 download and RPC settings
│   ├── backup.nix                  # Shared backup retention helpers
│   ├── builders.nix                # mk* host builders
│   ├── dev-shells.nix              # `devShells.<system>`, the default and browser shells
│   ├── overlays.nix                # nixpkgs overlay (channels, CLIs, toolchains, custom packages)
│   ├── packages.nix                # Base and font package groups for each package set
│   ├── pre-commit.nix              # Shared devkit hook configuration
│   ├── rclone.nix                  # Shared rclone remote environment helpers
│   ├── secrets.nix                 # Secret catalog, declarations, and path helpers
│   ├── ssh.nix                     # Builder and SSH configuration from server inventory
│   ├── systemd.nix                 # Shared systemd hardening, command helper, and restart policies
│   ├── telemetry.nix               # Classical rule and /etc/hosts telemetry blocking helpers
│   ├── tooling.nix                 # Shared development tool groups
│   ├── wrap-package.nix            # Package wrappers preserving upstream launcher identity
│   ├── heartbeat/                  # Shared heartbeat reporters, systemd units, and ping URLs
│   ├── hosts/                      # Shared `/etc/hosts` updater script and Nix helper
│   ├── mihomo/                     # Shared mihomo settings, update / start / port-check commands
│   ├── nginx/                      # Shared Nginx virtual host builder, presets, and Cloudflare CA
│   ├── nu/                         # Shared Nushell library modules exposed as repoLib.nuLib
│   ├── nu-command/                 # Nushell command adapter over devkit
│   ├── proxy/                      # Proxy environment scripts and rule definitions
│   ├── tmux/                       # Shared tmux launcher for editors
│   └── wsl/                        # Windows interop helpers (windows-interop.nu)
├── modules/
│   ├── darwin/                     # macOS-specific modules
│   ├── nixos/                      # NixOS service modules (most carry an `enable` option)
│   └── shared/                     # Modules imported by more than one tree
├── home/
│   ├── hakula.nix                  # Home Manager entry point
│   └── modules/                    # Home Manager modules (incl. `wsl.nix` workstation bundle)
├── packages/                       # Custom package definitions called by lib/overlays.nix
├── secrets/                        # SOPS-encrypted secrets (YAML bundles and native formats)
├── tests/                          # `checks.<system>`, one aggregator over per-case directories
│   ├── default.nix                 # Aggregator importing each check case
│   ├── nu-command/                 # Nushell command adapter check with its fixtures
│   ├── scripts/                    # `checks.<system>.scripts`, Nushell script tests
│   └── sops/                       # SOPS recipient rules and encrypted file metadata
├── .sops.yaml                      # SOPS age recipients and file creation rules
├── docs/                           # This knowledge base
└── .github/workflows/ci.yml        # CI pipeline
```
