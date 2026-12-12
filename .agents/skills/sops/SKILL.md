---
name: sops
description: >-
  Declare, decrypt, edit, and re-key this repository's sops-nix secrets without overwriting or
  exposing plaintext. Use when a task touches a secret, its catalog entry, or `.sops.yaml`
  recipient rules.
---

# sops

Secrets are encrypted with [sops](https://github.com/getsops/sops) and decrypted at runtime into `/run/secrets/` via [sops-nix](https://github.com/Mic92/sops-nix).

## Declare

Register each secret in `lib/secrets.nix` (`catalog`):

- `bundle` / `yaml` for keys inside a domain YAML bundle.
- `wholeFile "<file>" "<format>"` for native whole-file formats (`dotenv`, `ini`, `json`, `binary`).
- `hostBundle "<host>" [ "<service>/<key>" ... ]` for per-host bundles (`secrets/<host>.yaml`) whose internal keys repeat across hosts; registers catalog names as `"<host>/<service>/<key>"` while keeping the YAML keys inside `secrets/<host>.yaml` free of host suffixes.
- `secrets/operator.yaml` holds operator-only personal API credentials (nested lowercase kebab-case grouped by service, e.g. `cloudflare.api-token`). It is intentionally omitted from `lib/secrets.nix` and `sops-nix` so plaintext never persists under `/run/secrets/`.

Declare and consume by layer:

| Layer          | Declaration                                           | Path lookup                       |
| -------------- | ----------------------------------------------------- | --------------------------------- |
| NixOS / Darwin | `repoLib.secrets.mkSecret`                            | `config.sops.secrets.<attr>.path` |
| Home Manager   | `hakula.secrets.required."<service>/<secret>" = { };` | `secretPath "<service>/<secret>"` |

```nix
# System module (optional overrides: owner, group, mode, path, restartUnits, reloadUnits)
sops.secrets.<attr> = repoLib.secrets.mkSecret { name = "<service>/<secret>"; };

# Home Manager module (optional overrides: name, path). Keep paths unique.
hakula.secrets.required."<service>/<secret>" = { };
```

- `sops-nix` derives `/run/secrets/<attr>` from the attribute key regardless of `name` unless `path` is overridden.
- `modules/shared/user-secrets` bridges `hakula.secrets.required` into user-owned `sops.secrets`.

## Recipients and identities

Group entries by the workloads that need to decrypt them. Every recipient in a file rule can read every entry in that file. Match the encrypted file's recipients to the rule in `.sops.yaml`, including whole-file formats. Only GitHub Actions provisions the Cachix publishing token. Hosts verify cache signatures with the public key.

Runtime identities use the following paths:

| Host class                             | Runtime identity path           |
| -------------------------------------- | ------------------------------- |
| NixOS servers (`us-1`, `us-2`, `us-4`) | `/etc/ssh/ssh_host_ed25519_key` |
| Workstations (`wsl`, `macbook`)        | `~/.ssh/id_ed25519`             |
| `devvm` container                      | `/root/.config/sops/identity`   |

The `devvm` identity uses its existing SSH Ed25519 host key, supplied at the identity path in the persistent Docker volume. The container also mounts the workstation SSH directory and Docker socket, so the separate recipient does not isolate it from the Docker host.

## Commands

Run from the repository root inside `nix develop`. For a file whose rule includes `operator`, point SOPS at the operator's native age identity on the trusted Mac. Keep the file mode at `0600`. Files restricted to a workstation use that workstation's authorized identity. Current recipient rules exclude provider SSH login keys. A former recipient can still decrypt earlier file revisions. Replace any still-valid credential exposed by those revisions at its issuer.

```bash
export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"

# Interactive edit
sops secrets/<file>

# Non-interactive single-key update (nested YAML keys indexed by segment)
sops set --value-stdin secrets/<file> '["<section>"]["<key>"]' <<<"\"<value>\""

# Re-key after .sops.yaml recipient changes
sops updatekeys secrets/<file>

# Rotate data key after revoking a compromised key
sops rotate -i secrets/<file>

# Inject decrypted env into a command without eval or shell pollution
sops exec-env secrets/<file>.env '<command>'

# Extract a single on-demand operator secret directly into a command or variable (never print it)
sops -d --extract '["<service>"]["<key>"]' secrets/operator.yaml
```

- Pass `--input-type binary` (and `--output-type binary` when editing) for extensionless binary files such as `secrets/builders-ssh-key`.
- Never print decrypted values, leave plaintext files in the working tree, or overwrite a secret with empty stdin.
