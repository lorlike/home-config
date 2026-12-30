# herdr-app（herdr-desktop）的键位、配色与外观。
#
# 从旧 herdr（~/.dotfiles/herdr 的 config.toml）迁移而来：
#   [keys] 的 alt+… 绑定 -> keys.json 的 global 段
#   theme = "nord"       -> themes/nord.json + settings.json 的 theme
#   auto_switch = false  -> settings.json 的 appearance = "dark"
#
# prefix（ctrl+b）模式在新 app 里不存在，对应的内置键是 ctrl-shift-* / ctrl-1..9；
# alt-nav.sh 的“按前台程序让行”逻辑也没有等价能力，alt+h/j/k/l 现在直接切焦点。
#
# keys.json 与 themes/*.json 是只读的 store 链接：app 不会写这两个文件。
# settings.json 例外 —— Settings 界面（外观/声音/隐私）会原子改写它，挂只读链接
# 会让保存失败并漂移，所以只在首次缺失时播种，之后由 app 自己拥有。
{ lib, ... }: let
  home = ".config/herdr-app";
in {
  # force：app 在文件缺失时会用内置默认值重新生成 keys.json，HM 默认遇到
  # “内容不同的已存在文件”会中止激活，所以这里强制接管。
  home.file."${home}/keys.json" = {
    source = ./keys.json;
    force = true;
  };
  home.file."${home}/themes/nord.json" = {
    source = ./themes/nord.json;
    force = true;
  };

  # herdr-core 只在启动时读这个文件（从不写），所以挂只读链接是安全的。
  # restore_screen：终端丢失（core 重启 / 重启 / 登出）后，在恢复出来的新 shell
  # 上方显示它上次保存的屏幕内容。默认 false，只在下次 recovery 时生效。
  xdg.configFile."herdr-core/config.toml".text = ''
    restore_screen = true
  '';

  home.activation.herdrAppSeedSettings =
    lib.hm.dag.entryAfter ["writeBoundary"] ''
      target="$HOME/${home}/settings.json"
      if [ ! -e "$target" ]; then
        run mkdir -p "$(dirname "$target")"
        run install -m 644 ${./settings.json} "$target"
      fi
    '';
}
