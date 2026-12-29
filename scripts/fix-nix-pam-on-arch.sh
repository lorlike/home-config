#!/usr/bin/env bash
# 修复「nix 装的 Noctalia 锁屏无法用密码解锁」（Arch 等非 NixOS 系统）。
#
#   sudo bash ~/.config/home-manager/scripts/fix-nix-pam-on-arch.sh
#
# 原理：
#   Noctalia 链接的是 nix store 里的 libpam，它的 pam_unix.so 把密码校验
#   交给硬编码路径 /run/wrappers/bin/unix_chkpwd —— 这是 NixOS 的 setuid
#   wrapper 目录，Arch 上不存在，所以非 root 的 PAM 密码校验必然失败，
#   锁屏会拒绝任何密码。
#   解决办法：把该路径指向 Arch 自带的 setuid 助手 /usr/bin/unix_chkpwd。
#
# 这条修复对所有「nix 装、但要用系统 PAM」的应用都有效。
# 回退：删除 /usr/lib/tmpfiles.d/50-nix-pam-chkpwd.conf 与 /run/wrappers/bin/unix_chkpwd。
set -euo pipefail

# 仅适用非 NixOS（Arch）。NixOS 上等价物是 configuration.nix 里的声明式选项，
# 对照表见 scripts/README.md。
if [ -e /etc/NIXOS ]; then
  echo "检测到 NixOS（/etc/NIXOS）：本脚本只针对 Arch 等非 NixOS 系统。" >&2
  echo "NixOS 请改用 configuration.nix，对照表见 scripts/README.md" >&2
  exit 1
fi

CHKPWD_SRC=/usr/bin/unix_chkpwd

[ -x "$CHKPWD_SRC" ] || {
  echo "$CHKPWD_SRC 不存在；先 pacman -S pam" >&2
  exit 1
}
[ -u "$CHKPWD_SRC" ] || echo "警告：$CHKPWD_SRC 不是 setuid，密码校验仍会失败" >&2

echo "==> 写 tmpfiles 规则（重启后依然有效）"
cat > /usr/lib/tmpfiles.d/50-nix-pam-chkpwd.conf <<'EOF'
# nix 的 pam_unix.so 需要这个路径；指向系统自带的 setuid 助手
d /run/wrappers/bin 0755 root root -
L+ /run/wrappers/bin/unix_chkpwd - - - - /usr/bin/unix_chkpwd
EOF

echo "==> 立即生效"
systemd-tmpfiles --create --prefix /run/wrappers

echo "==> 结果"
ls -l "$CHKPWD_SRC" /run/wrappers/bin/unix_chkpwd
echo
echo "完成。直接去锁屏再输一次密码即可（Noctalia 每次尝试都会重新走 PAM，不用重启会话）。"
