# ==================================================================================================
# Neovim (Text Editor)
# ==================================================================================================

{
  pkgs,
  ...
}:

{
  programs.neovim = {
    enable = true;
    vimAlias = true;
    viAlias = true;
    defaultEditor = false;
    withPython3 = true;
    withRuby = true;

    plugins = with pkgs.vimPlugins; [
      catppuccin-nvim
      comment-nvim
      fzf-lua
      gitsigns-nvim
      lualine-nvim
      nvim-autopairs
      nvim-treesitter.withAllGrammars
      oil-nvim
      vim-repeat
      vim-surround
    ];

    initLua = builtins.readFile ./init.lua;
  };

  # Prevent Neovim from persisting decrypted SOPS edits to disk.
  home.sessionVariables.SOPS_EDITOR = "nvim -n -i NONE -c 'set noundofile'";
}
