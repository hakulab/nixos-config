# Deployment

These commands update hosts after initial [Bootstrap](bootstrap.md). Run them from the repository root in the managed Zsh environment.

## Local workstation

Run `nixsw` to apply the local configuration.

## NixOS servers

`nixdp` wraps `colmena apply` and accepts its flags. Without an explicit `--on` flag, `nixdp` defaults to `--on @always-on`, skipping on-demand hosts such as `us-3`. Pass `--on` with a host name such as `us-4`, a lifecycle tag (`@always-on` or `@on-demand`), or a provider tag such as `@cloudcone`.

`us-3` shuts down automatically when idle. On personal desktop hosts, run `up <host>` (for example, `up us-3`) to start any GCP server defined in `data/servers.nix` and wait until Tailscale SSH is ready, then deploy it with `nixdp --on @on-demand` or `nixdp --on us-3`.

The servers build on target and fetch store paths that GitHub CI pushes to the `niks3` binary cache. Before running `nixdp`, sync to the `main` commit you want to deploy and wait for its CI run to pass.

Server SSH aliases use Tailscale by default. For direct access to CloudCone or DMIT, append `-Direct` to the alias. For GCP, sign in to gcloud with IAP permissions and run `ssh GCP-US-2-IAP`.

Before deploying a proxy node, switch to another node. When rotating proxy credentials, deploy `us-4` first, then refresh the client subscription before deploying the rest.

## Downstream overlay flake

To delegate `nixsw` and `nixdp` to a downstream overlay flake, write its directory path to `${XDG_CONFIG_HOME:-$HOME/.config}/nixos-config/overlay`.

- From the overlay directory, `nixsw` and `nixdp` run against that directory directly.
- From a `nixos-config` checkout whose overlay locks a `nixos-config` input, `nixsw` delegates to the overlay with `--override-input nixos-config path:$PWD`, while `nixdp` passes `-f <overlay>/flake.nix` and uses the overlay's locked `nixos-config` input (since Colmena does not support `--override-input`).
- From any other directory, both commands delegate directly to the configured overlay.
