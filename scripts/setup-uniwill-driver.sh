#!/usr/bin/env bash
# 让 Uniwill/Tongfang 的 WMI 驱动的模式键在开机时自动生效。
#
#   sudo bash ~/.config/home-manager/scripts/setup-uniwill-driver.sh
#
# 这台 MECHREVO JiguangE (GM5AR0E) 不在 uniwill-laptop 的白名单里，需要 force=1。
# 加载后：
#   - 多出 input "Uniwill WMI hotkeys"（event 节点）→ 模式键发 KEY_F14
#   - 多出 hwmon7 "uniwill"（风扇转速/温度，pwm 只读）
#   - 键盘背光变成 LED uniwill:multicolor:kbd_backlight
# 不加载则模式键没有事件，Umbriel 里绑的 F14 按了也不会触发。
set -euo pipefail

if [ "$(id -u)" != 0 ]; then
  echo "需要 root：sudo bash $0" >&2
  exit 1
fi

echo "==> /etc/modprobe.d/uniwill-laptop.conf"
cat > /etc/modprobe.d/uniwill-laptop.conf <<'EOF'
# MECHREVO GM5AR0E：DMI 不在 uniwill-laptop 白名单里，强制加载
options uniwill-laptop force=1
EOF

echo "==> /etc/modules-load.d/uniwill-laptop.conf"
cat > /etc/modules-load.d/uniwill-laptop.conf <<'EOF'
uniwill-laptop
EOF

echo "==> udev 规则：让 libinput 认出这个热键设备"
# 「Uniwill WMI hotkeys」没有 EV_REP，udev 不给它 ID_INPUT_KEYBOARD，
# libinput/Umbriel 就会忽略它的按键（哪怕 evtest 看得到）。
cat > /etc/udev/rules.d/70-uniwill-hotkeys.rules <<'EOF'
ACTION=="add|change", SUBSYSTEM=="input", ATTRS{name}=="Uniwill WMI hotkeys", ENV{ID_INPUT_KEYBOARD}="1"
EOF
# Super(Win) 键开关：驱动 probe 后默认是 0（禁用）。
# 不能用 udev RUN —— platform 设备的 add 事件早于驱动绑定、那时属性还不存在。
# 用一个 systemd oneshot 服务在开机后写回 1。
cat > /etc/systemd/system/uniwill-super-key.service <<'EOF'
[Unit]
Description=Enable Super key (uniwill-laptop EC switch)
After=systemd-modules-load.service
Wants=systemd-modules-load.service

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'for i in $(seq 1 50); do [ -e /sys/devices/platform/INOU0000:00/super_key_enable ] && break; sleep 0.2; done; echo 1 > /sys/devices/platform/INOU0000:00/super_key_enable'
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
rm -f /etc/udev/rules.d/71-uniwill-super-key.rules
systemctl daemon-reload
systemctl enable uniwill-super-key.service

udevadm control --reload
udevadm trigger --action=change --sysname-match="event*" || true

echo "==> 立即加载"
modprobe uniwill-laptop force=1

# 驱动会暴露 Super(Win) 键开关；为 0 时 Umbriel 的 Mod 组合键全部失效。
echo "==> 启用 Super 键"
echo 1 > /sys/devices/platform/INOU0000:00/super_key_enable 2>/dev/null || true

echo "==> 结果"
ls /sys/devices/platform/INOU0000:00/input/ 2>/dev/null && echo "(hotkeys input 已就绪)"
ls /sys/class/hwmon/ | while read h; do
  n=$(cat "/sys/class/hwmon/$h/name" 2>/dev/null)
  [ "$n" = uniwill ] && echo "hwmon: $h ($n)"
done
echo "完成。模式键（KEY_F14）现在由 Umbriel 绑定到 perf-mode-toggle。"
