# 跨主机共享的基础配置。
#
# 取舍原则：只保留“任何 Linux 机器都真的会用”的东西。
#
#   config/editor    helix（纯 CLI）
#   config/vcs       git / jj / delta
#   config/shell     fish / starship / zoxide / yazi
#
# 只在桌面用的东西不在这里：
#   config/desktop   GUI、字体、终端、外设脚本
#   config/cli       桌面额外 CLI 工具（uv / fastfetch 等）
#   config/dev       mise / wrk / direnv
#
# hosts/server.nix 在此基础上再关掉 jj / delta / zoxide，并裁剪 helix 与 yazi。
{
  ...
}: {
  imports = [
    ./config/editor
    ./config/vcs
    ./config/shell
  ];

  home.username = "lorlike";
  home.homeDirectory = "/home/lorlike";
  home.stateVersion = "26.05";

  # 非 NixOS 主机（Arch / 服务器）靠它设置动态链接器与 XDG 搜索路径
  targets.genericLinux.enable = true;

  # 不生成 man-db 缓存（每次加减包都要跑 mandb，实测 ~5s）。
  # fish 模块会默认打开 programs.man.generateCaches，这里显式关掉；
  # 系统自带的 man 不受影响。
  programs.man.generateCaches = false;
  manual.manpages.enable = false;

  programs.home-manager.enable = true;
}
