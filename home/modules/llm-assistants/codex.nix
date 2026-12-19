# ==================================================================================================
# Codex Worktree Permissions
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.llm-assistants;
  acp = config.agents.acp;

  gitRoots = repoLib.mkNuCommand {
    inherit pkgs;
    name = "codex-git-roots";
    script = ./codex-git-roots.nu;
    runtimeInputs = [ pkgs.git ];
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.programs.codex.package = lib.mkOption {
    apply =
      pkg:
      if !cfg.enable || pkg == null then
        pkg
      else
        repoLib.wrapPackage {
          inherit pkgs pkg;
          bin = "codex";
          wrapArgs = [
            "--run"
            ''
              use_cwd=true
              if [[ -v GIT_DIR || -v GIT_WORK_TREE || -v GIT_COMMON_DIR ]]; then
                use_cwd=false
              fi

              for arg in "$@"; do
                case "$arg" in
                  --) break ;;
                  -C*|--cd|--cd=*|--worktree|--remote|--remote=*|--cloud|mcp-server)
                    use_cwd=false
                    break
                    ;;
                  app-server) [[ "''${CODEX_ACPX_WORKTREE:-}" == 1 ]] || use_cwd=false ;;
                esac
              done
              unset CODEX_ACPX_WORKTREE
              if "$use_cwd" && roots="$(${lib.getExe gitRoots})" && [[ -n "$roots" ]]; then
                set -- -c "sandbox_workspace_write.writable_roots=$roots" "$@"
              fi
            ''
          ];
        };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf (cfg.enable && acp.enable && acp.codexAdapter.enable) {
    # acpx starts an adapter per workspace. Other app servers can serve multiple workspaces.
    home.file.".acpx/config.json" = _: {
      options.source = lib.mkOption {
        apply =
          source:
          pkgs.runCommand "acpx-config.json" { } ''
            ${lib.getExe pkgs.jq} \
              '.agents.codex.argv |= ["env", "CODEX_ACPX_WORKTREE=1"] + .' \
              ${source} > "$out"
          '';
      };
    };
  };
}
