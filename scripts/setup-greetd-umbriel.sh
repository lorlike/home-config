#!/usr/bin/env bash
# 一次性 root 设置：greetd + Noctalia Greeter + Umbriel 会话注册。
#
#   sudo bash ~/.config/home-manager/scripts/setup-greetd-umbriel.sh
#
# 前置：已经跑过 `home-manager switch --flake ~/.config/home-manager#lorlike`，
# 即 ~/.nix-profile/bin/{umbriel,start-umbriel,noctalia} 存在。
#
# 为什么需要 root：greetd 是系统服务；/etc/greetd 与 /usr/local 由系统管理。
# 为什么不能直接用 nix 里的 session 文件：家目录是 0700，greeter 用户读不到，
# 所以会话入口写成 /usr/local/bin/umbriel-session（root 可读），由它转调 nix 里的
# start-umbriel，并先 source home-manager 的会话环境变量。
set -euo pipefail

# 仅适用非 NixOS（Arch）。NixOS 上等价物是 configuration.nix 里的声明式选项，
# 对照表见 scripts/README.md。
if [ -e /etc/NIXOS ]; then
  echo "检测到 NixOS（/etc/NIXOS）：本脚本只针对 Arch 等非 NixOS 系统。" >&2
  echo "NixOS 请改用 configuration.nix，对照表见 scripts/README.md" >&2
  exit 1
fi

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
TARGET_USER="${SUDO_USER:-lorlike}"
USER_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
START_UMBRIEL="$USER_HOME/.nix-profile/bin/start-umbriel"
HM_VARS="$USER_HOME/.nix-profile/etc/profile.d/hm-session-vars.sh"

[ -x "$START_UMBRIEL" ] || {
  echo "找不到 $START_UMBRIEL；先运行:"
  echo "  home-manager switch --flake $USER_HOME/.config/home-manager#lorlike"
  exit 1
}

echo "==> 安装 greetd 与 noctalia-greeter（Arch extra 仓库）"
pacman -S --needed --noconfirm greetd noctalia-greeter

echo "==> 补跑 non-nixos-gpu-setup（home-manager 激活时提示过）"
GPU_SETUP="$(ls -d /nix/store/*-non-nixos-gpu/bin/non-nixos-gpu-setup 2>/dev/null | tail -1 || true)"
[ -n "$GPU_SETUP" ] && "$GPU_SETUP" || true

echo "==> 写 /usr/local/bin/umbriel-session"
cat > /usr/local/bin/umbriel-session <<EOF
#!/bin/sh
# greetd 以登录用户身份执行本脚本。
[ -r "$HM_VARS" ] && . "$HM_VARS"
export XDG_CURRENT_DESKTOP=Umbriel
export XDG_SESSION_TYPE=wayland
exec "$START_UMBRIEL" "\$@"
EOF
chmod 0755 /usr/local/bin/umbriel-session

echo "==> 注册 Umbriel 会话（greeter 可读路径）"
install -d /usr/local/share/wayland-sessions
cat > /usr/local/share/wayland-sessions/umbriel.desktop <<'EOF'
[Desktop Entry]
Name=Umbriel
Comment=Umbriel Wayland Compositor
Exec=/usr/local/bin/umbriel-session
Type=Application
DesktopNames=Umbriel
EOF

echo "==> 写 /etc/greetd/config.toml"
install -d /etc/greetd
[ -f /etc/greetd/config.toml ] && cp -n /etc/greetd/config.toml /etc/greetd/config.toml.bak
cat > /etc/greetd/config.toml <<'EOF'
[terminal]
vt = 1

[default_session]
command = "/usr/bin/noctalia-greeter-session"
user = "greeter"
EOF

echo "==> 安装 greeter.toml（NumLock / 键盘布局）"
install -d -o greeter -g greeter -m 0750 /var/lib/noctalia-greeter
install -o greeter -g greeter -m 0644 "$SCRIPT_DIR/greeter.toml" /var/lib/noctalia-greeter/greeter.toml

echo "==> dwm 回退入口：tty2 保留 getty，tty1 交给 greetd"
systemctl enable getty@tty2.service
systemctl disable getty@tty1.service 2>/dev/null || true

echo "==> 启动 greetd"
systemctl enable greetd.service
systemctl restart greetd.service

echo
echo "完成。重启后：tty1 = Noctalia Greeter；Ctrl+Alt+F2 = tty2（dwm 回退）。"
echo "回退：sudo systemctl disable --now greetd && sudo systemctl enable --now getty@tty1"
