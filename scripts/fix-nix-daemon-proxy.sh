#!/usr/bin/env bash
# 让 nix-daemon 重新加载 /etc/nix/nix.custom.conf 里的 substituters，
# 并给 daemon 挂上 mihomo 代理（cache.nixos.org 直连只有 ~10 KB/s）。
#
#   sudo bash ~/.config/home-manager/scripts/fix-nix-daemon-proxy.sh
#
# 背景：
#   nix-daemon 只在启动时读配置。2026-12-29 23:09 改了 nix.custom.conf 换成
#   SJTU 镜像，但 daemon 是 16:34 启动的，之后一直在用旧配置里的 tuna，
#   于是 substitution 全部 DNS 失败。
#
# 2026-12-30 补充：daemon 走代理访问 cache.nixos.org 时，每次 narinfo 查询
# 要 ~5.5s（代理链路延迟），导致每次本地 build 一个 derivation 都要多等 6s，
# home-manager switch 变成十几秒。SJTU 镜像（mirror/ftp.sjtu.edu.cn）直连和
# 代理都很快，所以把 SJTU 和 cache.nixos.org 加进 NO_PROXY：
#   - SJTU 的 narinfo/下载走直连（3.6MB/s）
#   - cache.nixos.org 的 narinfo 走直连（0.4s vs 5.6s）；只有 SJTU 没镜像的
#     包才会从 cache.nixos.org 下，直连慢（~60KB/s）但只是少数兜底。
#
# 回退（如不需要代理）：
#   rm -rf /etc/systemd/system/nix-daemon.service.d
#   sudo systemctl daemon-reload && sudo systemctl restart nix-daemon
set -euo pipefail

# 仅适用非 NixOS（Arch）。NixOS 上等价物是 configuration.nix 里的声明式选项，
# 对照表见 scripts/README.md。
if [ -e /etc/NIXOS ]; then
  echo "检测到 NixOS（/etc/NIXOS）：本脚本只针对 Arch 等非 NixOS 系统。" >&2
  echo "NixOS 请改用 configuration.nix，对照表见 scripts/README.md" >&2
  exit 1
fi

PROXY_URL="${PROXY_URL:-http://127.0.0.1:7897}"
DROPIN_DIR=/etc/systemd/system/nix-daemon.service.d
DROPIN="$DROPIN_DIR/proxy.conf"

[ "$(id -u)" = "0" ] || {
  echo "需要 root：sudo bash $0" >&2
  exit 1
}

echo "==> 检查代理 $PROXY_URL 是否可用"
if ! curl -sS -o /dev/null --max-time 5 -x "$PROXY_URL" https://cache.nixos.org/nix-cache-info; then
  echo "警告：通过 $PROXY_URL 访问 cache.nixos.org 失败；仍会写入配置，但代理可能是坏的。" >&2
fi

echo "==> 写 systemd drop-in: $DROPIN"
mkdir -p "$DROPIN_DIR"
cat > "$DROPIN" <<EOF
[Service]
Environment=HTTPS_PROXY=$PROXY_URL
Environment=HTTP_PROXY=$PROXY_URL
Environment=NO_PROXY=localhost,127.0.0.1,::1,cache.nixos.org,mirror.sjtu.edu.cn,ftp.sjtu.edu.cn
EOF
cat "$DROPIN"

echo "==> 重新加载并重启 nix-daemon"
systemctl daemon-reload
systemctl restart nix-daemon
systemctl --no-pager --lines=0 status nix-daemon | head -4

echo "==> 确认 daemon 已拿到新配置（当前 substituters 来自 nix.conf，daemon 已重读）"
nix config show 2>/dev/null | grep -E "^substituters " || true
echo "    daemon 环境中的代理: $(systemctl show nix-daemon -p Environment --value)"

echo
echo "完成。现在可以跑升级："
echo "  home-manager switch --flake ~/.config/home-manager#lorlike   # 以普通用户运行"
