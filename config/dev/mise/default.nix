{config,...}:
{
  programs.mise = {
    enable = true;
    globalConfig = {
      tools = {
        node = "26";
        pnpm = "12";
        bun = "1.4";
        go = "1.27";
        java = "27";
        just = "1.59";
        cmake = "4";
        rust = "stable";
      };
      env.GOPATH = "$HOME/.go";
      settings = {
        activate_aggressive = true;
        node.mirror_url = "https://npmmirror.com/mirrors/node/";
        # 让 mise 读取项目里的 rust-toolchain.toml
        idiomatic_version_file_enable_tools = [ "rust" ];
        # rust 由 mise 的 rust 插件托管（底层用 rustup），
        # rustup/cargo 状态与 mise 一起放在 ~/.local/share/mise 下，不再用 ~/.rustup ~/.cargo
        rust = {
          rustup_home = "${config.xdg.dataHome}/mise/rustup";
          cargo_home = "${config.xdg.dataHome}/mise/cargo";
        };
        url_replacements = {
          "https://github.com/" = "https://gh-proxy.org/https://github.com/";
        };
      };
    };
  };

  home.sessionPath = [
    "${config.xdg.dataHome}/pnpm/bin"
  ];
}
