# 只在带图形界面的机器（本机 / 笔记本）上导入。
#
# hosts/server.nix 不引用这个目录，所以这里可以放心依赖 GUI 程序、字体、
# 声卡以及需要实体外设的脚本。
{
  pkgs,
  ...
}: {
  imports = [
    ./session.nix
    ./proxy
    ./term
    ./herdr-app
    ./umbriel # Umbriel + Noctalia（主会话）
    ./perf-mode.nix # 模式键 KEY_F14 → ppd 档位切换
    ../cli # 桌面额外 CLI：uv / fastfetch / lazyjj ...
    ../dev # mise / wrk / direnv
  ];

  home.packages = with pkgs; [
    nur.repos.lorlike.pigma # 网易云 TUI，但需要声卡
    nerd-fonts."jetbrains-mono" # 终端/编辑器图标字体
  ];

  # 配置 OpenGL / Vulkan 驱动路径（non-nixos-gpu）。纯 CLI 服务器上无意义。
  targets.genericLinux.gpu.enable = true;

}
