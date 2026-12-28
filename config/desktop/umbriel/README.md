# Umbriel + Noctalia（替代 dwm）

迁移日期：2026-12-29。回退目标：GitHub 上的 dwm 仓库 / 本机 `~/dev/projects/dwm`。

## 组成

| 层 | 组件 | 来源 |
| --- | --- | --- |
| 合成器 | Umbriel 1.1.0（wlroots + umbrielfx） | 本 flake 的 `umbriel` 输入 |
| 桌面壳 | Noctalia 5.4.1（bar/launcher/通知/锁屏/OSD/壁纸） | nixpkgs |
| 门户 | `xdg-desktop-portal-umbriel` + `-gtk` | nixpkgs |
| 登录器 | Noctalia Greeter 1.7.x | Arch `extra`，由 `scripts/setup-greetd-umbriel.sh` 装 |

`niri` 仍保留在 `config/desktop/default.nix`，作为另一个可选会话（迁移稳定后可删）。

## 配置在哪

- `config.toml` → `~/.config/umbriel/config.toml`（键位、布局、输入、窗口/层规则）
- `noctalia.toml` → `~/.config/noctalia/config.toml`
- `default.nix` → 安装包、portal 优先级、Wayland 环境变量

改完跑：

```bash
home-manager switch --flake ~/.config/home-manager#lorlike
umbriel config validate            # 校验合成器配置
noctalia config validate ~/.config/noctalia/config.toml
```

Umbriel 大部分设置改完保存即热重载；Noctalia 也是。但 GUI 里改的设置写到
`~/.local/state/noctalia/settings.toml`，**优先级高于**这份声明式配置 —— 想回到
声明式就 `rm` 掉那个文件。

## 现在怎么进 Umbriel

三种方式，从低风险到正式：

1. **嵌套试跑**（推荐先做，不碰会话）：
   ```bash
   umbriel          # 在 dwm/X 里以窗口形式跑，Mod 变成 Alt
   ```
2. **tty 直启**：Ctrl+Alt+F3 登录后 `start-umbriel`。
3. **正式会话**（greetd 登录器）：
   ```bash
   sudo bash ~/.config/home-manager/scripts/setup-greetd-umbriel.sh
   ```
   脚本会：装 greetd + noctalia-greeter、写 `/usr/local/bin/umbriel-session`、
   注册 `/usr/local/share/wayland-sessions/umbriel.desktop`、写 `/etc/greetd/config.toml`、
   保留 tty2 作 dwm 回退、启用 greetd。

## 回退

```bash
sudo systemctl disable --now greetd
sudo systemctl enable --now getty@tty1   # tty1 重新变成 dwm（session.nix 里 exec startx）
```
架构层面：`git revert` 本仓库这次提交即可（niri/dwm 都在）。

## 已知缺口（首批）

- `Mod+Ctrl+N`（dwm 的多 tag 叠加）在 Wayland 无等价物，已放弃；用 overview(`Mod+O`) 代替。
- dwm `rules[]` 里 Firefox→tag9 / chrome→tag1 的**自动落位**没配（Umbriel 的
  window-rule 字段名待确认），需要时手动加 `[[window_rule]]`。
- 锁屏用 Noctalia 自己的（`Mod+Shift+X`）；`umbriel lock` 需要 `pollen-greeter`，
  Arch 上没有打包，故未启用。
- 若 GPU 渲染异常，运行 home-manager 提示的
  `sudo /nix/store/*-non-nixos-gpu/bin/non-nixos-gpu-setup`（脚本里也带了一遍）。
