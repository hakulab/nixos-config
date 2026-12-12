# Deployment

These commands update hosts after initial [Bootstrap](bootstrap.md). Run them from the repository root in the managed Zsh environment.

## Local workstation

Run `nixsw` to apply the local configuration.

## NixOS servers

`nixdp` aliases `colmena apply` and accepts its flags: `nixdp` deploys every server, and `nixdp --on us-4` or `nixdp --on @cloudcone` selects hosts by name or provider tag.

The servers build on target and fetch store paths that GitHub CI pushes to Cachix. Before running `nixdp`, sync to the `main` commit you want to deploy and wait for its CI run to pass.

`ssh GCP-US-2` uses Tailscale. For fallback access, sign in to gcloud with IAP permissions and run `ssh GCP-US-2-IAP`.

Before deploying a proxy node, switch to another node. When rotating proxy credentials, deploy `us-4` first, then refresh the client subscription before deploying the rest.
