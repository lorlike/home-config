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

# 非 NixOS 上 nix 在 /nix/var/nix/profiles/default/bin；NixOS 上在 /run/current-system/sw/bin。
# 两处都找一遍，所以本脚本在 NixOS 上也能用。
NIX=""
for c in /nix/var/nix/profiles/default/bin/nix /run/current-system/sw/bin/nix; do
  [ -x "$c" ] && { NIX="$c"; break; }
done

[ "$(id -u)" = "0" ] || {
  echo "需要 root：sudo bash $0" >&2
  exit 1
}

[ -n "$NIX" ] || {
  echo "找不到 nix 可执行文件（非 NixOS 装法 / NixOS 都查过了）" >&2
  exit 1
}

echo "==> 回收前"
df -h /nix | tail -1

echo "==> 待删路径数（预演）"
"$NIX" store gc --dry-run 2>&1 | tail -1 || true

echo "==> 开始 GC（可能需要一两分钟）"
"$NIX" store gc

# GC 后剩下的都是活路径。optimise 会把不同 store 路径里内容相同的文件
# 硬链接去重，多世代/多版本并存时通常还能再挤出 1-2 GB。
echo "==> 硬链接去重（nix store optimise，可选但推荐）"
"$NIX" store optimise || echo "optimise 跳过（失败不影响已完成的 GC）"

echo "==> 回收后"
df -h /nix | tail -1
echo
echo "完成。想进一步缩小保留的世代数量（之后可再跑一次本脚本）："
echo "  nix-env --delete-generations +3 -p ~/.local/state/nix/profiles/home-manager"
echo "  nix-env --delete-generations +3 -p ~/.local/state/nix/profiles/profile"
