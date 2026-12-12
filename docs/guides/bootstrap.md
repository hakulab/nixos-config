# Bootstrap

These steps install a managed configuration or build the `devvm` image, while later updates go through [`nixsw` and `nixdp`](deployment.md). Run commands that take a `.#...` flake reference from the repository root.

## NixOS server

NixOS servers partition their disks with [disko](https://github.com/nix-community/disko) and install over SSH via [nixos-anywhere](https://github.com/nix-community/nixos-anywhere). Provision one from a workstation with the flake checked out:

```bash
nix run github:nix-community/nixos-anywhere -- --flake '.#us-1' root@<host>
```

Then deploy the configuration from a managed workstation with `nixdp --on <host>`.

### Google Compute Engine

`us-2` uses an on-demand `e2-standard-2` in `us-west1-b` with a 100 GB SCSI boot disk named `us-2`. Start from Debian 12 with UEFI enabled and Secure Boot disabled for kexec. Configure `hakula` with the public key corresponding to `~/.ssh/GCP/id_ed25519` and passwordless sudo. The host needs outbound access to the Nix cache and installer image. It has no application secrets to provision.

Grant the operator [IAP TCP forwarding access](https://cloud.google.com/iap/docs/using-tcp-forwarding) to this VM. Target the ingress rule at the `us-2` network tag and allow only IAP (`35.235.240.0/20`) to reach TCP 22 during installation and TCP 35060 for the installed system. Keep port 22 available until the new SSH service is verified.

Open a loopback tunnel to the Debian SSH port and leave it running in a separate terminal. If gcloud is absent, enter `nix shell nixpkgs#google-cloud-sdk` there first.

```bash
gcloud compute start-iap-tunnel us-2 22 --local-host-port=127.0.0.1:32222 \
  --project=hakula-infra --zone=us-west1-b
```

Verify the SSH host key through an independent GCE administration channel and compare it with the pinned `us-2` key in `data/keys.nix`. Use that pin for bootstrap SSH checks, including the temporary installer. Start the installer without partitioning the disk. Run both phases from the repository root in Bash:

```bash
installer=(nix run github:nix-community/nixos-anywhere --)
args=(--flake '.#us-2' --build-on remote -i "$HOME/.ssh/GCP/id_ed25519"
      -p 32222 --post-kexec-ssh-port 32222)
"${installer[@]}" "${args[@]}" --phases kexec --target-host hakula@127.0.0.1
```

Reconnect as `root` through the same tunnel. Verify the installer is running, the host key matches and `/dev/disk/by-id/scsi-0Google_PersistentDisk_us-2` identifies the intended 100 GB disk. The next command erases that disk, builds NixOS on the target, preserves its SSH host keys and reboots:

```bash
"${installer[@]}" "${args[@]}" --copy-host-keys --phases disko,install,reboot \
  --target-host root@127.0.0.1
```

Use the managed workstation's `ssh GCP-US-2` alias to open a fresh IAP connection on TCP 35060. Before the workstation has this alias, open a second IAP tunnel to port 35060 and connect as `hakula` with the same private key and trusted host key. Verify the pinned host key and `sudo -n true` before removing the temporary TCP 22 rule. Stop the bootstrap tunnel and remove the Debian bootstrap SSH metadata.

## NixOS-WSL workstation

`wsl` is a full NixOS workstation under WSL2 via [NixOS-WSL](https://github.com/nix-community/NixOS-WSL). Build and run the tarball builder on x86_64 Linux:

```bash
nix build '.#nixosConfigurations.wsl.config.system.build.tarballBuilder'
sudo ./result/bin/nixos-wsl-tarball-builder    # produces ./nixos.wsl
```

Move `nixos.wsl` to the Windows side and import it (PowerShell):

```powershell
wsl --shutdown
wsl --install --from-file .\nixos.wsl    # WSL >= 2.4.4
wsl -d NixOS                             # first launch
```

On older WSL versions, use `wsl --import NixOS C:\WSL\NixOS .\nixos.wsl`.

Inside the new distro, copy the SOPS decryption identity from the Windows side and apply the managed configuration:

```bash
git clone https://github.com/hakulab/nixos-config ~/nixos-config
mkdir -p ~/.ssh
chmod 700 ~/.ssh
cp /mnt/c/Users/<name>/.ssh/id_ed25519     ~/.ssh/id_ed25519
cp /mnt/c/Users/<name>/.ssh/id_ed25519.pub ~/.ssh/id_ed25519.pub
chmod 600 ~/.ssh/id_ed25519

sudo nixos-rebuild switch --flake ~/nixos-config#wsl
```

## macOS

`macbook` is a macOS workstation managed by [nix-darwin](https://github.com/LnL7/nix-darwin), including Homebrew cask installation.

Install Nix with the Determinate Nix Installer, then bootstrap nix-darwin:

```bash
curl -fsSL https://install.determinate.systems/nix | sh -s -- install
sudo nix run nix-darwin/nix-darwin-26.11#darwin-rebuild -- switch --flake '.#macbook'
```

## Docker image

`devvm` packages its NixOS system closure as a Docker image for transfer to restricted networks. The [Compose file](../../hosts/images/devvm/docker-compose.yml) also requires host files and directories for credentials, workspace data, and the Docker socket, and the container reads its SOPS decryption identity from `/root/.config/sops/identity` inside the `devvm-root` volume. Public packages and GitHub repositories over git reach the image through the corp mirrors, so `npx` and `uvx` resolve at runtime without public internet access.

Build the image with Nix, then load and start it with Docker:

```bash
nix build '.#packages.x86_64-linux.devvm-docker'
docker load < result
docker compose -f hosts/images/devvm/docker-compose.yml up -d
```

Attach with the VS Code / Cursor Dev Containers command, or connect over SSH on port `2222` as `root`.
