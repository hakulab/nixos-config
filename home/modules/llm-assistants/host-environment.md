## Host Environment

Read `${XDG_CONFIG_HOME:-$HOME/.config}/nixos-config/repository` to get the checkout path, then open `AGENTS.md` in that checkout to locate the configuration sources. If a tool or the environment misbehaves, hand the repair to `harness-repair` and continue the main task.

- **Secrets**: Managed secrets live at `/run/secrets/<service>/<secret>`. Write new values only into their SOPS secret or the untracked file that consumes them.

- **Computer use**: Use the client's native Computer Use tool (e.g., `cua_repl`) for GUI tasks. Use CuaDriver only if the client has no native tool.

- **Browser tools**: Get Playwright / Chromium tools from `nix develop nixos-config#browser`.

- **Remote builds**: Heavy cross-platform builds or checks such as `cargo llvm-cov`, workspace tests, and Linux sandbox checks can be offloaded over SSH to `GCP-US-3` (`x86_64-linux`), while macOS-specific builds and tests stay local. `GCP-US-3` is on-demand and shuts down when idle, so run `up us-3` first from a personal desktop host if it is offline.

  - Sync sources into `~/.cache/remote-builds/<repo>/<worktree>` with `rsync`, respecting `.gitignore` and excluding `.git/` and `target/`.
  - Share `CARGO_TARGET_DIR=~/.cache/remote-builds/_target/<repo>`.
  - On `GCP-US-3`, `tmpfiles` prunes stale entries under `~/.cache/remote-builds` after 5 days (`cmBM:5d`), and `disk-guard` caps `_target` at 44 GiB.
