# 性能模式键（Uniwill WMI 热键 KEY_F14）的处理。
#
# 这台 MECHREVO GM5AR0E（Tongfang/Uniwill）的 uniwill-laptop 驱动只暴露只读风扇/温度，
# 没有 platform_profile，风扇 pwm 也写不了 —— 所以「办公/均衡/狂暴」只能在这一层
# 模拟：切 power-profiles-daemon 的三档（intel_pstate EPP/governor）。
#
# 直连 D-Bus（busctl），不依赖 powerprofilesctl（那个缺 python-gobject）。
{pkgs, ...}: {
  home.packages = [
    (pkgs.writeShellScriptBin "perf-mode-toggle" ''
      set -eu
      PPD=net.hadess.PowerProfiles
      OBJ=/net/hadess/PowerProfiles
      get() {
        busctl --system get-property "$PPD" "$OBJ" "$PPD" ActiveProfile |
          sed 's/^s "//; s/"$//'
      }
      cur=$(get)
      case "$cur" in
        power-saver) next=balanced;     label="均衡" ;;
        balanced)    next=performance;  label="狂暴（性能）" ;;
        *)           next=power-saver;  label="办公（省电）" ;;
      esac
      busctl --system set-property "$PPD" "$OBJ" "$PPD" ActiveProfile s "$next" >/dev/null
      noctalia msg notification-show "性能模式" "$label" >/dev/null 2>&1 || true
    '')
  ];
}
