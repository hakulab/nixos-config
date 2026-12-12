# Deployment

These commands update hosts after initial [Bootstrap](bootstrap.md). Run them from the repository root in the managed Zsh environment.

## Local workstation

Run `nixsw` to apply the local configuration.

On the Mac, the Nix daemon sends `x86_64-linux` builds to `us-2` over Tailscale using the `nix-ssh` account and a dedicated builder key. The Mac trusts the build outputs and is the sole SOPS recipient of the private key, which grants root-equivalent access to the Nix store on `us-2`. SSH checks the server against the `us-2` host key in `data/keys.nix`. After both configurations are active, verify access to the remote Nix store from the Mac.

```bash
sudo nix store info --store 'ssh-ng://nix-ssh@us-2-builder?ssh-key=/run/secrets/builder-ssh-key'
```

## NixOS servers

`nixdp` aliases `colmena apply` and accepts its flags: `nixdp` deploys every server, and `nixdp --on us-4` or `nixdp --on @cloudcone` selects hosts by name or provider tag.

The servers build on target and fetch store paths that GitHub CI pushes to Cachix. Before running `nixdp`, sync to the `main` commit you want to deploy and wait for its CI run to pass.

The deployment inventory includes proxy nodes and private hosts. For `us-2`, authenticate gcloud with an account that has IAP TCP forwarding access, verify `ssh GCP-US-2`, then run `nixdp --on us-2`. The managed SSH alias uses IAP and the GCP identity at `~/.ssh/GCP/id_ed25519`. Deploying this host requires no proxy switch.

For `us-1` and `us-4`, switch the workstation's proxy client to another node before deployment, because activation can restart its nginx or Xray and cut off a session routed through it. When proxy credentials rotate, deploy the subscription host `us-4` first through an undeployed node, then refresh the client's subscription before deploying the rest.
