# 把 nix 生成的 base 配置 + agenix 解密的订阅拼成最终的 mihomo config.yaml。
#
#   jq --slurpfile subs subs.json -f gen.jq base.json
#
# $subs 形如 {"yue":"https://...", "cocoduck":"..."}；缺哪个就跳过哪个 provider。
# $free = true 时才会加载免费节点池（几千个节点，费内存），默认关。
#
# 为什么在这里而不是在 nix 里：订阅地址是凭证，走 agenix 解密到
# $XDG_RUNTIME_DIR，nix 求值阶段拿不到，所以订阅相关段只能启动时拼。

# 订阅顺序与中文标签固定在这里
def catalog:
  [
    {id: "yue", label: "悦通"},
    # cocoduck 的订阅链接已失效（返回「订阅链接无效」），先注释掉；
    # 换新链接后把它和 secrets/mihomo-subs.age 里的 cocoduck= 一起恢复。
    # {id: "cocoduck", label: "COCODUCK"},
    {id: "edgetunnel", label: "edgetunnel"},
    {id: "freenode", label: "免费节点"}
  ];

($subs[0] // {}) as $s
# 免费池节点多、每小时刷新重解析，默认不加载；挂掉时用 enableFreePool = true 开
| [catalog[] | select(($free // false) or .id != "freenode")
   | select((($s[.id] // "") | length) > 0) | . + {url: $s[.id]}] as $have
| .["proxy-providers"] = (
    reduce $have[] as $p ({};
      .[$p.id] = {
        type: "http",
        url: $p.url,
        interval: 21600,
        path: "./providers/\($p.id).yaml",
        "health-check": {
          enable: true,
          url: "https://www.gstatic.com/generate_204",
          interval: 600,
          lazy: true
        }
      }
    )
  )
# 免费节点有几千个，全塞进 url-test 会测速测到天荒地老，而且选出来多是垃圾节点；
# 所以「自动选择」只覆盖付费订阅 + 自建，免费池保留为手动逃生舱。
| (([$have[] | select(.id != "freenode") | .id]) as $paid
   | if ($paid | length) > 0 then $paid else [$have[].id] end) as $auto_use
| .["proxy-groups"] = (
    [
      {
        name: "🚀 代理",
        type: "select",
        proxies: (
          if ($have | length) > 0
          then ["♻️ 自动选择"] + [$have[] | "📡 \(.label)"] + ["DIRECT"]
          else ["DIRECT"]
          end
        )
      }
    ]
    + (
      if ($have | length) > 0
      then [
        {
          name: "♻️ 自动选择",
          type: "url-test",
          use: $auto_use,
          url: "https://www.gstatic.com/generate_204",
          interval: 300,
          tolerance: 50,
          lazy: true
        }
      ]
      else []
      end
    )
    + [{name: "🛑 广告拦截", type: "select", proxies: ["REJECT", "DIRECT"]}]
    + [$have[] | {name: "📡 \(.label)", type: "select", use: [.id]}]
  )
