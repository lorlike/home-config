# 编辑器：helix 是纯 CLI，两台机器都用；另外装一个最小 neovim 兜底。
{pkgs, ...}: {
  imports = [
    ./helix.nix
  ];

  # 不再用 nixvim（闭包 6.27 GB，其中 90% 是 rustc/llvm/gcc 等语言工具链）。
  # 只保留一个最小 neovim 跑 ~/.config/nvim 里自带的配置，
  # 免得某些工具/脚本调用 `nvim` 时找不到命令。
  #
  # Markdown 的「读」交给终端渲染器：
  #   glow  —— 纯文本渲染，适合长文档和 `glow .` 目录浏览
  #   mdcat —— 支持 kitty 内联图片 + 可点击链接，适合带图的文档
  # 编辑仍然用 helix（自带 markdown tree-sitter 高亮，无需额外配置）。
  home.packages = [
    pkgs.neovim
    pkgs.glow
    pkgs.mdcat
  ];
}
