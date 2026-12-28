# 桌面会话相关：tty1/tty2 登录时自动启动 X。
#
# 装上 greetd 后 tty1 由登录器接管（见 scripts/setup-greetd-umbriel.sh），
# tty2 保留作 dwm 回退入口（Ctrl+Alt+F2）。
#
# 只在桌面机器上导入。服务器上这段脚本会在每次 tty 登录时尝试 startx，
# 没有 X 会直接失败，所以放在 desktop 层。
{lib, ...}: {
  programs.zsh.profileExtra = lib.mkAfter ''
    if [[ -z "$DISPLAY" && -z "$WAYLAND_DISPLAY" \
          && "''${XDG_SESSION_TYPE:-}" != "wayland" \
          && ( "$(tty)" == "/dev/tty1" || "$(tty)" == "/dev/tty2" ) ]]; then
      exec startx
    fi
  '';

  programs.fish.loginShellInit = lib.mkAfter ''
    if not set -q DISPLAY; and not set -q WAYLAND_DISPLAY
      and test "$XDG_SESSION_TYPE" != "wayland"
      and test (tty) = /dev/tty1 -o (tty) = /dev/tty2
      exec startx
    end
  '';
}
