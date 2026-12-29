let
  windows = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAoyDyrTwS+/Sa4lR5SIbs7Pojq3L/YlFAPvgjhLXR0K lorlike@DESKTOP-BMVK2JC";
  wsl = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFLZLrFnSYLl2dqObi9P38WW6NtTJfZPuE6SBYWwBU80 lorlike@nixos";
  arch = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJNveZNW6t01h0UcHVGtIrWpqDojEOFv48kF7IMwFcRu lorlike@arch";
  systems = [ windows wsl arch];
in
{
  "apikey.age" = {
    publicKeys = systems;
    armor = true;
  };
  # mihomo 的订阅地址（含 token），每行 key=url，见 config/desktop/proxy/gen.jq
  "mihomo-subs.age" = {
    publicKeys = systems;
    armor = true;
  };
  # COCODUCK 的静态节点备份（订阅链接已失效，含 uuid）
  "cocoduck-nodes.age" = {
    publicKeys = systems;
    armor = true;
  };
}
