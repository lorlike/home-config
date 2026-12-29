# 把 nix 生成的 base 配置 + agenix 解密的订阅拼成最终的 mihomo config.yaml。
#
#   jq --slurpfile subs subs.json -f gen.jq base.json
#
# $subs 形如 {"yue":"https://..."}；缺哪个就跳过哪个 provider。
# $free = true 时才会加载免费节点池（几千个节点，费内存），默认关。
# $staticcocoduck = true 时用「静态节点文件」（订阅链接已失效，节点从备份落地）。
#
# 为什么在这里而不是在 nix 里：订阅地址是凭证，走 agenix 解密到
# $XDG_RUNTIME_DIR，nix 求值阶段拿不到，所以订阅相关段只能启动时拼。

# 订阅顺序与中文标签固定在这里
#   kind: http（默认，从订阅地址拉）/ file（静态节点文件，不联网）
def catalog:
  [
    {id: "yue", label: "悦通"},
    # cocoduck 的订阅链接已失效（返回「订阅链接无效」），节点改为静态文件：
    # secrets/cocoduck-nodes.age 解密后写到 providers/cocoduck-static.yaml。
    {id: "cocoduck", label: "COCODUCK", kind: "file"},
    {id: "edgetunnel", label: "edgetunnel"},
    {id: "freenode", label: "免费节点"}
  ];

($subs[0] // {}) as $s
| [catalog[]
   # 免费池节点多、重解析费内存，默认不加载；挂掉时用 enableFreePool = true 开
   | select(($free // false) or .id != "freenode")
   | if (.kind // "http") == "file"
     then (if ($staticcocoduck // false) then . else empty end)
     else (if (($s[.id] // "") | length) > 0 then . + {url: $s[.id]} else empty end)
     end] as $have
| .["proxy-providers"] = (
    reduce $have[] as $p ({};
      .[$p.id] =
        if ($p.kind // "http") == "file"
        then {
          type: "file",
          path: "./providers/\($p.id)-static.yaml"
        }
        else {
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
        end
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
