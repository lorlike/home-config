# 外设 / 桌面会话的 shell 辅助函数。
#
#   wifi.*  -> 需要无线网卡 + NetworkManager
#
# 触摸板不再需要手动开关：Wayland 会话里由 Umbriel 的
# `input.touchpad.disable_while_typing` 自动处理（打字时禁用）。
#
# shell 模块只负责在初始化时 source 这个目录；服务器（hosts/server.nix）
# 不导入本模块时，shell 仍然能正常启动。
{
  xdg.configFile = {
    "zsh/peripherals/wifi.zsh".source = ./wifi.zsh;
    "fish/peripherals/wifi.fish".source = ./wifi.fish;
  };
}
