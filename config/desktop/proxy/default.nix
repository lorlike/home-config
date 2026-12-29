# mihomo (Clash.Meta) 内核 + metacubexd 面板，用来替代 Clash Verge。
#
# 设计取舍：
#   - 全声明式：内核来自 nixpkgs，配置由 HM 生成，面板是 nixpkgs 的
#     metacubexd 包。Verge 那种「GUI 退出时覆写配置文件」的问题从根上不存在。
#   - 订阅走 proxy-providers：mihomo 自己每 interval 秒拉一次订阅并热更新，
#     换节点 / 订阅过期都不用 rebuild。
#   - 规则自己写（国内直连 / 国外走代理 / 广告拦截），不依赖订阅自带规则，
#     所以换订阅不会把规则一起换掉。
#   - 订阅地址是凭证：加密在 secrets/mihomo-subs.age，由 agenix 解密到
#     $XDG_RUNTIME_DIR/agenix/mihomo-subs，启动时用 jq 拼进 config.yaml
#     （见 gen.jq）。所以 config.yaml 是运行时产物，不在 store 里。
#   - 只开 mixed-port 7897，不开 TUN：TUN 需要 root + systemd system service，
#     Home Manager 管不到。沿用 shell 里 pproxy / withproxy 手动注入代理。
{
  config,
  lib,
  pkgs,
  ...
}: let
  # 端口沿用 Verge 的 7897，config/shell/**/proxy.* 里的开关一行不用改。
  port = 7897;
  ctlPort = 9090;

  # 免费节点池（freenode，几千个节点）：常开多占约 50MB RSS，而且定时刷新重解析
  # 会把堆推高，所以默认关。付费订阅全挂时当应急方案，改 true 再 switch 即可。
  enableFreePool = false;

  # COCODUCK 的订阅链接已失效，节点用备份做静态文件（不联网、不刷新）。
  # 节点存在 secrets/cocoduck-nodes.age，解密后写到 providers/cocoduck-static.yaml。
  # 不想要就改 false；真拿到新链接就把它改成 false 并恢复 http provider。
  enableCocoduckStatic = true;

  cfgDir = "${config.xdg.configHome}/mihomo";
  runtimeDir = "\${XDG_RUNTIME_DIR:-/run/user/$(id -u)}";
  subsSecret = "${runtimeDir}/agenix/mihomo-subs";
  nodesSecret = "${runtimeDir}/agenix/cocoduck-nodes";

  # 订阅无关的部分（端口 / DNS / 规则 …）由 nix 生成；
  # proxy-providers 和 proxy-groups 依赖订阅，交给 gen.jq 运行时补。
  settings = {
    mixed-port = port;
    allow-lan = false;
    bind-address = "127.0.0.1";
    mode = "rule";
    log-level = "warning";
    ipv6 = true;
    unified-delay = true;
    tcp-concurrent = true;
    find-process-mode = "off";
    keep-alive-interval = 15;
    keep-alive-idle = 300;

    external-controller = "127.0.0.1:${toString ctlPort}";
    # 不设 secret：控制器只监听 127.0.0.1，面板打开就能用，不用记密码。
    # 代价是同机进程可以直接改代理配置；要收紧就把它加回 agenix。
    # 面板文件由 metacubexd 包提供，映射到 <cfgDir>/ui
    external-ui = "ui";

    profile = {
      store-selected = true;
      store-fake-ip = true;
    };

    # GeoIP/GeoSite 缺失时自动下载，之后每 24h 更新
    geo-auto-update = true;
    geo-update-interval = 24;

    # 先关着；将来想开 TUN 把 enable 改 true，并改成 system service 跑
    tun = {
      enable = false;
      stack = "gvisor";
      auto-route = true;
      auto-detect-interface = true;
      dns-hijack = ["any:53"];
      device = "Mihomo";
    };

    dns = {
      enable = true;
      ipv6 = true;
      listen = "127.0.0.1:1053";
      enhanced-mode = "fake-ip";
      fake-ip-range = "198.18.0.1/16";
      fake-ip-filter = [
        "*.lan"
        "*.local"
        "+.local"
        "*.msftconnecttest.com"
        "*.msftncsi.com"
        "localhost.ptlogin2.qq.com"
        "+.stun.*.*"
      ];
      default-nameserver = ["223.5.5.5" "119.29.29.29"];
      # 解析节点域名不能走代理，否则死循环
      proxy-server-nameserver = ["https://dns.alidns.com/dns-query"];
      nameserver = [
        "https://dns.alidns.com/dns-query"
        "https://doh.pub/dns-query"
      ];
      nameserver-policy = {
        "geosite:cn,private" = [
          "https://dns.alidns.com/dns-query"
          "https://doh.pub/dns-query"
        ];
        "geosite:geolocation-!cn" = [
          "https://1.1.1.1/dns-query"
          "https://8.8.8.8/dns-query"
        ];
      };
    };

    sniffer = {
      enable = true;
      parse-pure-ip = true;
      override-destination = false;
      sniff = {
        HTTP = {
          ports = [80 "8080-8880"];
          override-destination = true;
        };
        TLS.ports = [443];
        QUIC.ports = [443];
      };
    };

    rules = [
      "GEOSITE,category-ads-all,🛑 广告拦截"
      "GEOSITE,private,DIRECT"
      "IP-CIDR,127.0.0.0/8,DIRECT,no-resolve"
      "IP-CIDR,10.0.0.0/8,DIRECT,no-resolve"
      "IP-CIDR,172.16.0.0/12,DIRECT,no-resolve"
      "IP-CIDR,192.168.0.0/16,DIRECT,no-resolve"
      "IP-CIDR,100.64.0.0/10,DIRECT,no-resolve"
      "IP-CIDR6,::1/128,DIRECT,no-resolve"
      "IP-CIDR6,fc00::/7,DIRECT,no-resolve"
      "GEOSITE,cn,DIRECT"
      "GEOIP,CN,DIRECT"
      "GEOSITE,geolocation-!cn,🚀 代理"
      "MATCH,🚀 代理"
    ];
  };

  # JSON 是合法 YAML，省掉一个 yaml 生成器
  baseConfig = pkgs.writeText "mihomo-base.json" (builtins.toJSON settings);

  genConfig = pkgs.writeShellScript "mihomo-gen-config" ''
    set -eu
    export PATH=${lib.makeBinPath [pkgs.jq pkgs.coreutils]}:$PATH

    subs="${subsSecret}"
    cfg="${cfgDir}/config.yaml"
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT

    mkdir -p "${cfgDir}/providers"

    if [ -r "$subs" ]; then
      # 每行 key=url，转成 {"key": "url"}
      jq -R -s '
        split("\n")
        | map(select(test("^[A-Za-z][A-Za-z0-9_-]*=")))
        | map(capture("^(?<k>[^=]+)=(?<v>.+)$"))
        | map({(.k): .v})
        | add // {}
      ' "$subs" > "$tmp/subs.json"
    else
      echo "mihomo: 订阅文件 $subs 不可读，先以「全部直连」模式启动" >&2
      echo '{}' > "$tmp/subs.json"
    fi

    # 静态节点（COCODUCK 备份）：agenix 解密出来的就是一份 providers 格式的 yaml
    static=false
    nodes="${nodesSecret}"
    if [ "${if enableCocoduckStatic then "1" else "0"}" = 1 ] && [ -r "$nodes" ]; then
      install -m 0600 "$nodes" "${cfgDir}/providers/cocoduck-static.yaml"
      static=true
    else
      rm -f "${cfgDir}/providers/cocoduck-static.yaml"
    fi

    jq --slurpfile subs "$tmp/subs.json" \
      --argjson free ${if enableFreePool then "true" else "false"} \
      --argjson staticcocoduck "$static" \
      -f ${./gen.jq} ${baseConfig} > "$tmp/config.yaml"
    install -m 0600 "$tmp/config.yaml" "$cfg"
  '';
in {
  home.packages = [pkgs.mihomo];

  # 订阅地址：agenix 加密，解密到 $XDG_RUNTIME_DIR/agenix/mihomo-subs
  age.secrets.mihomo-subs.file = ../../../secrets/mihomo-subs.age;
  # COCODUCK 静态节点（含 uuid，勿明文提交），解密到 $XDG_RUNTIME_DIR/agenix/cocoduck-nodes
  age.secrets.cocoduck-nodes.file = ../../../secrets/cocoduck-nodes.age;

  # 面板是 store 里的只读目录，软链成 <cfgDir>/ui
  xdg.configFile."mihomo/ui".source = pkgs.metacubexd;

  # 用户级服务：登录即起，崩了自动拉起
  systemd.user.services.mihomo = {
    Unit = {
      Description = "mihomo (Clash.Meta) proxy";
      Documentation = ["https://wiki.metacubex.one/"];
      After = ["network-online.target" "agenix.service"];
      Wants = ["network-online.target" "agenix.service"];
      # 这些一换就重启，从而重跑 ExecStartPre 重新生成 config.yaml
      X-Restart-Triggers = [baseConfig genConfig];
    };
    Service = {
      # config.yaml 依赖 agenix 的解密结果，所以启动前现拼
      ExecStartPre = "${genConfig}";
      ExecStart = "${pkgs.mihomo}/bin/mihomo -d ${cfgDir}";
      Restart = "always";
      RestartSec = 3;
      LimitNOFILE = 65535;
    };
    Install.WantedBy = ["default.target"];
  };
}
