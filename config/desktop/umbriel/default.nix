# Umbriel（合成器）+ Noctalia（桌面壳）桌面层。
#
# 取代 dwm + slstatus + dunst + i3lock 那一套：
#   Umbriel   = 合成器，master 布局对得上 dwm 的 master-stack 模型
#   Noctalia  = bar / launcher / 通知 / 锁屏 / OSD / 壁纸，一个进程全包
#   登录器    = Noctalia Greeter（系统级 greetd，见 scripts/setup-greetd-umbriel.sh）
#
# 配置写在外部的 config.toml / noctalia.toml 里（原始 TOML，便于直接对照官方文档），
# 由 HM 以 store 软链落到 ~/.config/umbriel/ 和 ~/.config/noctalia/。
{
  pkgs,
  lib,
  config,
  ...
}:
let
  # Umbriel 的 systemd 用户单元由包自带；Home Manager 不会像 NixOS 模块那样
  # 自动 systemd.packages，所以这里手动软链到 ~/.config/systemd/user 并 reload。
  # 不装这些单元时，start-umbriel 在"显示管理器"启动路径会报
  #   Failed to start umbriel.service: Unit umbriel.service not found.
  umbrielPkg = config.programs.umbriel.package;
in {
  # programs.umbriel 由 umbriel flake 的 homeModules 提供（见 flake.nix）。
  programs.umbriel = {
    enable = true;
    settings = ./config.toml;
  };

  programs.noctalia = {
    enable = true;
    settings = ./noctalia.toml;
    # 不用 systemd.enable：Umbriel 不是 niri 那种 systemd 会话，
    # 由 Umbriel 的 [general].autostart 拉起 noctalia 更直接。
  };

  home.packages = with pkgs; [
    # 屏幕共享/截图 portal 后端
    xdg-desktop-portal-umbriel
    xdg-desktop-portal-gtk
    # 剪贴板（Noctalia 的截图/历史走 wl-clipboard）
    wl-clipboard
    # 亮度/音量键的兜底 CLI（夜灯、外接屏等）
    brightnessctl
    # 让 xdg-terminal-exec 这类通用入口也落到 kitty
    xdg-terminal-exec
    # 触控板运行时开关：改 ~/.config/umbriel/runtime.toml 后热重载。
    (writeShellScriptBin "touchpad-toggle" ''
      state_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/umbriel"
      f="$state_dir/runtime.toml"
      mkdir -p "$state_dir"
      cur=true
      [ -f "$f" ] && cur=$(sed -n 's/.*enabled *= *\(true\|false\).*/\1/p' "$f" | head -1)
      [ -z "$cur" ] && cur=true
      if [ "$cur" = "true" ]; then
        enabled=false
      else
        enabled=true
      fi
      printf '[input.touchpad]\nenabled = %s\n' "$enabled" > "$f"
      umbriel msg config-reload >/dev/null 2>&1 || true
      if [ "$enabled" = true ]; then
        noctalia msg notification-show "触控板" "已启用" || true
      else
        noctalia msg notification-show "触控板" "已禁用" || true
      fi
    '')
    # polkit 认证代理：GUI 里的关机/重启要走 logind + polkit，
    # 没有 agent 时认证无法交互 → Noctalia 的电源菜单点了没反应。
    (writeShellScriptBin "polkit-agent" ''
      exec ${polkit_gnome}/libexec/polkit-gnome-authentication-agent-1 "$@"
    '')
  ];

  # xdg-desktop-portal 的接口优先级：屏幕/截图走 Umbriel，其余走 gtk。
  xdg.configFile = {
    "xdg-desktop-portal/portals.conf".text = ''
      [preferred]
      default=gtk
      org.freedesktop.impl.portal.ScreenCast=umbriel
      org.freedesktop.impl.portal.Screenshot=umbriel
      org.freedesktop.impl.portal.Secret=gnome-keyring
    '';
  } // lib.optionalAttrs (umbrielPkg != null) {
    "systemd/user/umbriel.service".source = "${umbrielPkg}/share/systemd/user/umbriel.service";
    "systemd/user/umbriel-session.target".source = "${umbrielPkg}/share/systemd/user/umbriel-session.target";
    "systemd/user/umbriel-shutdown.target".source = "${umbrielPkg}/share/systemd/user/umbriel-shutdown.target";
    # 屏幕共享/截图 portal 后端：dbus 服务文件里写了 SystemdService= 这个名字，
    # 没有这个 unit 时 OBS/浏览器 的 ScreenCast 激活会失败。
    "systemd/user/xdg-desktop-portal-umbriel.service".source =
      "${pkgs.xdg-desktop-portal-umbriel}/lib/systemd/user/xdg-desktop-portal-umbriel.service";
  };

  # HM 默认会在激活时 start/restart 变动的用户单元，但 umbriel.service 属于当前
  # 图形会话，从会话内部重启它就是 TransactionIsDestructive（会把 graphical-session.target
  # 停掉）。这些单元本来由会话启动时拉起，所以关掉自动 start/restart。
  systemd.user.startServices = false;

  # 软链完让用户级 systemd 重新读取单元。
  # 激活阶段 PATH 里不一定有 systemctl，用绝对路径（否则这一步静默失败）。
  home.activation.umbrielUnitsReload = lib.hm.dag.entryAfter ["writeBoundary"] ''
    $DRY_RUN_CMD ${lib.getExe' pkgs.systemd "systemctl"} --user daemon-reload || true
  '';

  # Wayland 会话环境变量（start-umbriel 会把这些传给子进程）。
  home.sessionVariables = {
    TERMINAL = "kitty";
    NIXOS_OZONE_WL = "1"; # Electron/Chrome 走 Wayland
    MOZ_ENABLE_WAYLAND = "1";
    QT_QPA_PLATFORM = "wayland;xcb";
    XMODIFIERS = "@im=fcitx";
    QT_IM_MODULE = "fcitx";
    INPUT_METHOD = "fcitx";
  };
}
