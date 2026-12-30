{pkgs, ...}: {
  imports = [
    ./mise
  ];
  home.packages = with pkgs; [
    wrk
  ];

  # direnv + shell hook。原来只在 home.packages 里装了包，没接进 fish，
  # 所以 `cd` 进带 .envrc 的目录不会自动加载。
  programs.direnv = {
    enable = true;
    # 生成 $XDG_CONFIG_HOME/direnv/lib/hm-nix-direnv.sh，提供 use flake / use nix
    nix-direnv.enable = true;
  };
}
