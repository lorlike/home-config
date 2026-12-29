# home-manager 配置

同一份配置同时支持**桌面机器**和**纯 CLI 服务器**，靠模块分层来区分。

## 目录结构

```
home.nix                  # 跨主机共享：编辑器、版本控制、shell
flake.nix                 # 暴露两个 homeConfiguration
hosts/
  desktop.nix             # home.nix + config/desktop
  server.nix              # 只有 home.nix + 服务器专用裁剪
config/
  editor/                 # helix（编辑）+ glow / mdcat（渲染）+ 最小 neovim 兜底
  vcs/                    # git / jj / delta
  shell/                  # zsh / fish / starship / zoxide / yazi
  dev/                    # mise / wrk / direnv
  cli/                    # ragenix / uv / lazyjj / fastfetch
  desktop/                # ★ 只在有图形界面的机器上导入
    default.nix           #   pigma、Nerd Font、genericLinux.gpu
    umbriel/              #   Umbriel 合成器 + Noctalia 壳（config.toml / noctalia.toml）
    session.nix           #   tty1/tty2 自动 startx（dwm 回退）
    term/                 #   kitty
    herdr-app/            #   herdr 桌面 app 设置与主题
    proxy/                #   mihomo 配置生成
    peripherals/          #   wifi shell 函数（NetworkManager）
scripts/                  # 一次性系统脚本（greetd、PAM 修复、GC、nix 代理）
secrets/                  # 按主机公钥加密的 agenix 密钥
```

判定规则很简单：**只要跑起来需要窗口、显卡、声卡、字体渲染或实体外设，就放
`config/desktop/`。** 剩下的一律进 `home.nix` 及其 imports。

## 桌面会话

* 合成器 **Umbriel**，桌面壳 **Noctalia**，登录器 **Noctalia Greeter**（greetd）。
* 配置在 `config/desktop/umbriel/config.toml`（键位/布局/规则）和
  `config/desktop/umbriel/noctalia.toml`；改完跑 `home-manager switch` 即可，
  运行时可用 `umbriel msg config-reload` 热重载。
* **回退**：`Ctrl+Alt+F2` 进 tty2 → `exec startx` → dwm（系统级 X11 工具仍保留）。

## 用法

```bash
# 桌面机器
home-manager switch --flake ~/.config/home-manager#lorlike

# 服务器
home-manager switch --flake ~/.config/home-manager#lorlike-server
```

## 服务器与桌面的差异

| 内容 | 桌面 | 服务器 |
| --- | --- | --- |
| Umbriel / Noctalia / kitty | ✅ | ❌ |
| Nerd Font 字体 | ✅ | ❌ |
| `targets.genericLinux.gpu` | ✅ | ❌（`mkForce false`） |
| pigma（需声卡、ALSA） | ✅ | ❌ |
| `exec startx`（tty 自动启动 X） | ✅ | ❌ |
| `wifi` shell 函数 | ✅ | ❌ |
| helix / yazi / git / mise 等 CLI | ✅ | ✅ |
| jj / delta / zoxide | ✅ | ❌（`mkForce false`） |

## 服务器首次部署

1. 在服务器上生成 age 公钥：

   ```bash
   nix shell nixpkgs#ssh-to-age -c sh -c \
     'cat /etc/ssh/ssh_host_ed25519_key.pub | ssh-to-age'
   # 若使用用户密钥：
   nix shell nixpkgs#ssh-to-age -c ssh-to-age < ~/.ssh/id_ed25519.pub
   ```

2. 把得到的 `age1...` 加进 `secrets/secrets.nix` 的 `systems` 列表。
3. 在**已有密钥的机器**上重新加密：`agenix -r`。
4. 服务器上打开 `hosts/server.nix` 里被注释的

   ```nix
   age.secrets.apikey.file = ../secrets/apikey.age;
   ```

5. `home-manager switch --flake .#lorlike-server`

未完成第 2～4 步时，服务器配置**不会**引用 agenix 密钥，shell 初始化脚本也用
`[ -r ... ]` 做了保护，所以激活不会因为缺密钥而失败。
