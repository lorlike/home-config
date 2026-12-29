#!/usr/bin/env bash
# 回收无引用的 nix store 路径（GC）。
#
#   sudo bash ~/.config/home-manager/scripts/gc-nix.sh
#
# 为什么不能直接 `sudo nix-collect-garbage`：
#   sudo 会用 sudoers 里的 secure_path（/usr/local/bin:/usr/bin:...），
#   其中没有 /nix，所以 nix 系列命令在 sudo 下"command not found"。
#   这里统一用绝对路径调用。
#
# 只删无引用路径，不会动当前世代；世代数量本身由
#   nix-env --delete-generations +N -p ~/.local/state/nix/profiles/home-manager
# 控制。
set -euo pipefail

NIX=/nix/var/nix/profiles/default/bin/nix

[ "$(id -u)" = "0" ] || {
  echo "需要 root：sudo bash $0" >&2
  exit 1
}

[ -x "$NIX" ] || {
  echo "找不到 $NIX" >&2
  exit 1
}

echo "==> 回收前"
df -h /nix | tail -1

echo "==> 待删路径数（预演）"
"$NIX" store gc --dry-run 2>&1 | tail -1 || true

echo "==> 开始 GC（可能需要一两分钟）"
"$NIX" store gc

echo "==> 回收后"
df -h /nix | tail -1
echo
echo "完成。想进一步缩小可用世代数量："
echo "  nix-env --delete-generations +10 -p ~/.local/state/nix/profiles/home-manager"
