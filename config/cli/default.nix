# 桌面常用的额外 CLI 工具。
#
# 这些在服务器上按使用记录都是 0 次（见 hosts/server.nix 的说明），
# 所以从 home.nix 移出来，只由桌面主机导入。需要时把包加回 server 即可。
{
  pkgs,
  ...
}: {
  home.packages = with pkgs; [
    ragenix # agenix CLI（只有启用 age.secrets 的机器需要）
    trashy # trash CLI，配合桌面回收站
    uv # Python 包管理
    cachix # 推二进制缓存（桌面负责 push）
    lazyjj # jj 的 TUI
    apacheHttpd # httpd
    asciinema # 终端录制
    fastfetch # 系统信息展示
  ];
}
