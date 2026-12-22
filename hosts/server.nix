# 服务器主机：只保留有使用记录的部分。
#
# 裁剪依据（2026-12 统计 lorlike 的 fish_history + 当前运行进程）：
#
#   用过：fish / git / hx(helix) / ra(yazi) / pproxy / nix / home-manager
#   没碰过：mise、minikube、uv、cachix、apacheHttpd、asciinema、fastfetch、
#          wrk、direnv、trashy、ragenix、jj、lazyjj、delta、zoxide
#
# 服务器真实工作负载是 Docker 容器（bilibili-live-subscription、my-docker）
# 加 cloudflared，node/bun 都跑在容器里，所以 mise 那 650 MB 完全没派上用场。
#
# 需要临时用什么，直接在这里加 home.packages 即可。
{
  lib,
  pkgs,
  ...
}: {
  imports = [
    ../home.nix
  ];

  # 服务器专用工具
  home.packages = with pkgs; [
    btop # 资源监控 TUI
    herdr-core # 持久终端 / agent 后端（客户端在桌面，herdr-desktop）
  ];

  # 默认值会随 genericLinux.enable 打开，headless 机器上没必要
  targets.genericLinux.gpu.enable = lib.mkForce false;

  # --- 版本控制：只有 git 在用，jj / delta / zoxide 关掉 ---
  programs.jujutsu.enable = lib.mkForce false;
  programs.delta.enable = lib.mkForce false;
  programs.zoxide.enable = lib.mkForce false;

  # 只做 clone/pull/status/log，不需要 git 的 python/perl 附属工具，
  # git-minimal 的闭包比全量 git 小约 300 MB。
  programs.git.package = lib.mkForce pkgs.gitMinimal;

  # --- 编辑器：保留 helix，但只装编辑 Nix 配置用得上的 LSP ---
  # 去掉 gopls / rust-analyzer / typescript-language-server /
  # vscode-langservers-extracted，约省 600 MB。
  programs.helix.extraPackages = lib.mkForce [
    pkgs.nil
    pkgs.nixd
  ];

  # --- 文件管理器：yazi 保留，去掉图形预览依赖 ---
  # 默认 optionalDeps 会拉进 ffmpeg(302MB) / imagemagick(213MB) /
  # poppler / chafa / resvg 等，SSH 无头环境用不到。文件操作功能不受影响。
  programs.yazi.package = lib.mkForce (pkgs.yazi.override {
    optionalDeps = [
      pkgs.jq
      pkgs._7zz
      pkgs.fd
      pkgs.ripgrep
      pkgs.fzf
    ];
  });

  # 密钥按主机公钥加密。在服务器上生成公钥后需要把它加进
  # secrets/secrets.nix 的 systems 列表并重新 agenix -r，
  # 然后打开下面这行（见 README 的说明）。
  #
  # age.secrets.apikey.file = ../secrets/apikey.age;
}
