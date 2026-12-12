## Host Environment

Read `${XDG_CONFIG_HOME:-$HOME/.config}/nixos-config/repository` to get the checkout path, then open `AGENTS.md` in that checkout to locate the configuration sources. If a tool or the environment misbehaves, hand the repair to `harness-repair` and continue the main task.

- **Secrets**: Managed secrets live at `/run/secrets/<service>/<secret>`. Write new values only into their SOPS secret or the untracked file that consumes them.
- **Computer use**: Prefer the client's native Computer Use tool for GUI tasks, such as `cua_repl` in Codex Desktop and ChatGPT. Use CuaDriver only when the client lacks native Computer Use.
- **Browser tools**: Get Playwright / Chromium tools from `nix develop nixos-config#browser`.
