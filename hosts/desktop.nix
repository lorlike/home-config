# 桌面主机（本机 Arch / 笔记本）：基础配置 + 图形界面层。
{
  pkgs,
  ...
}: {
  imports = [
    ../home.nix
    ../config/desktop
    ../config/editor/nixvim
  ];

  # agenix 的密钥按主机公钥加密，见 secrets/secrets.nix
  age.secrets.apikey.file = ../secrets/apikey.age;

  # herdr-core：持久终端 / agent 后端；herdr-desktop：桌面 app（herdr-app）。
  # 不装 pkgs.herdr：系统已有 /usr/bin/herdr 0.9.5，避免 PATH 遮蔽。
  home.packages = with pkgs; [
    herdr-core
    # nixpkgs 的 herdr-desktop 漏了 zstd，zstd-sys 找不到 libzstd；这里补上
    (herdr-desktop.overrideAttrs (o: {
      buildInputs = (o.buildInputs or []) ++ [ zstd ];
    }))
  ];
}
