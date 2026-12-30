# 桌面常用的额外 CLI 工具。
#
# 这些在服务器上按使用记录都是 0 次（见 hosts/server.nix 的说明），
# 所以从 home.nix 移出来，只由桌面主机导入。需要时把包加回 server 即可。
{
  pkgs,
  ...
}: {
  home.packages = with pkgs; [
    ragenix # agenix CLI（只有启用 age.secrets 的机器需要）
    uv # Python 包管理
    lazyjj # jj 的 TUI
    fastfetch # 系统信息展示
  ];

  # lazygit 由 home-manager 接管（包 + config.yml），不再走 pacman。
  # 默认配置里 gui.nerdFontsVersion 是空串 => lazygit 完全不用图标，
  # 这里显式设成 "3"，配合 nerd-fonts.jetbrains-mono（v3 图标集）。
  programs.lazygit = {
    enable = true;
    settings.gui.nerdFontsVersion = "3";
  };
}
