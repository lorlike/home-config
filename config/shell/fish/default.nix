{pkgs, ...}: {
  programs.fish = {
    enable = true;

    # 注意：这里只放跨机器通用的初始化。
    # `exec startx`（桌面会话）在 config/desktop/session.nix，服务器不导入。
    interactiveShellInit = ''
      set -g fish_greeting ""
      source ${./config/agenix-env.fish}
      source ${./config/cargo.fish}
      source ${./config/proxy.fish}
    '';
  };

  # fzf 键位绑定：Ctrl-R 反查历史 / Ctrl-T 选文件 / Alt-C 进目录
  home.packages = with pkgs; [
    # fishPlugins.fzf
    fishPlugins.bass
  ];
}
