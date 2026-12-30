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
    ./translate # 离线整句中英互译：Argos 模型 + TUI / Tk 窗口 / fy CLI
    ./umbriel # Umbriel + Noctalia（主会话）
    ./perf-mode.nix # 模式键 KEY_F14 → ppd 档位切换
    ../cli # 桌面额外 CLI：uv / fastfetch / lazyjj ...
    ../dev # mise / wrk / direnv
  ];

  home.packages = with pkgs; [
    nur.repos.lorlike.pigma # 网易云 TUI，但需要声卡
    nerd-fonts."jetbrains-mono" # 终端/编辑器图标字体
  ];

  # 默认等宽字体换成 JetBrains Mono。系统默认的 Noto Sans Mono CJK
  # 里大写 O 和数字 0 几乎一样，Umbriel 的 cheatsheet 里 Mod+O / Mod+0
  # 会看起来像同一个键出现两遍。中文仍由 Noto Sans CJK 兜底。
  xdg.configFile."fontconfig/fonts.conf".text = ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <match target="pattern">
        <test qual="any" name="family"><string>monospace</string></test>
        <edit name="family" mode="prepend" binding="strong"><string>JetBrainsMono Nerd Font Mono</string></edit>
      </match>
    </fontconfig>
  '';

  # 配置 OpenGL / Vulkan 驱动路径（non-nixos-gpu）。纯 CLI 服务器上无意义。
  targets.genericLinux.gpu.enable = true;

}
