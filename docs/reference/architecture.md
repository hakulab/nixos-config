# Architecture

A flake-based NixOS / nix-darwin configuration. Every host registers through one of the four `mk*` builders in `lib/builders.nix`.

## Hosts

| Output                               | Platform         | Role                                                            |
| ------------------------------------ | ---------------- | --------------------------------------------------------------- |
| `nixosConfigurations.tw-1`           | `x86_64-linux`   | NixOS server, GCP (exit node, PostgreSQL)                       |
| `nixosConfigurations.us-1`           | `x86_64-linux`   | NixOS server, CloudCone SC2 (PeerTube, proxy)                   |
| `nixosConfigurations.us-2`           | `x86_64-linux`   | NixOS server, GCP (Vaultwarden)                                 |
| `nixosConfigurations.us-3`           | `x86_64-linux`   | NixOS server, GCP (CI runner, Nix remote builder)               |
| `nixosConfigurations.us-4`           | `x86_64-linux`   | NixOS server, DMIT (proxy, niks3, Beszel hub, Cloudreve, Umami) |
| `nixosConfigurations.wsl`            | `x86_64-linux`   | NixOS-WSL workstation                                           |
| `darwinConfigurations.macbook`       | `aarch64-darwin` | macOS workstation with nix-darwin                               |
| `packages.x86_64-linux.devvm-docker` | `x86_64-linux`   | NixOS Docker image for dev containers                           |

## Layout

```text
.
├── flake.nix                       # Inputs, special args, host registration, outputs
├── hosts/
│   ├── _profiles/
│   │   ├── platform/               # Hardware / runtime shape (cloudcone-sc2, container, wsl, ...)
│   │   └── role/                   # Server or workstation role
│   ├── servers/                    # NixOS servers (tw-1, us-1, us-2, us-3, us-4), all personal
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
│   └── tailscale.nix               # Tailscale IPv4 and IPv6 address ranges
├── lib/                            # Pure helpers and framework code
│   ├── default.nix                 # Repository helper namespace exposed as repoLib
│   ├── aria2.nix                   # Shared aria2 download and RPC settings
│   ├── builders.nix                # mk* host builders
│   ├── dev-shells.nix              # `devShells.<system>`, the default and browser shells
│   ├── overlays.nix                # nixpkgs overlay (channels, CLIs, toolchains, custom packages)
│   ├── packages.nix                # Base and font package groups for each package set
│   ├── pre-commit.nix              # Shared devkit hook configuration
│   ├── secrets.nix                 # Secret catalog, declarations, and path helpers
│   ├── ssh.nix                     # Builder and SSH configuration from server inventory
│   ├── systemd.nix                 # Shared systemd hardening and restart policies
│   ├── telemetry.nix               # Classical rule and /etc/hosts telemetry blocking helpers
│   ├── tooling.nix                 # Shared development tool groups
│   ├── wrap-package.nix            # Package wrappers preserving upstream launcher identity
│   ├── backup/                     # Shared backup heartbeat reporter script and Nix helper
│   ├── heartbeat/                  # Shared HTTP liveness heartbeat script and Nix helper
│   ├── hosts/                      # Shared `/etc/hosts` updater script and Nix helper
│   ├── mihomo/                     # Shared mihomo settings, update / start / port-check commands
│   ├── nginx/                      # Shared Nginx virtual host builder, presets, and Cloudflare CA
│   ├── nu-command/                 # Nushell command adapter over devkit
│   ├── proxy/                      # Proxy options, wrappers, environment scripts, and rule definitions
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
