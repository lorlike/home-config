# scripts/ — 系统侧 runbook

这套配置是 **Arch + 用户态 nix**，凡是 Home Manager 管不到的系统绑定
（greetd、PAM、nix-daemon、store 回收）都落成脚本，由你自己 `sudo bash` 执行。

**它们不是一次性草稿**：重装系统 / 换机 / 上游变更时要再跑一遍，所以都留在版本库里。

| 脚本 | 作用 | 何时跑 | 可重复性 / 回退 |
| --- | --- | --- | --- |
| `setup-greetd-umbriel.sh` | 装 `greetd` + `noctalia-greeter`；写 `/usr/local/bin/umbriel-session`、会话 `.desktop`、`/etc/greetd/config.toml`、`greeter.toml`；tty1 交给 greetd，tty2 留 dwm | **新机器第一次**，或换了登录器 | 幂等；回退 `sudo systemctl disable --now greetd && sudo systemctl enable --now getty@tty1` |
| `greeter.toml` | 登录器的管理员配置（NumLock、键盘布局），由上面的脚本装到 `/var/lib/noctalia-greeter/` | 改了字体/布局/NumLock 后 | 改完注销重登（别 restart greetd，会杀掉当前会话） |
| `fix-nix-pam-on-arch.sh` | 把 `/run/wrappers/bin/unix_chkpwd` 指向 Arch 的 setuid 助手，修复「nix 版 Noctalia 锁屏拒绝所有密码」 | 新机器；Noctalia 换回自带 PAM 之前一直有效（tmpfiles 规则持久） | 幂等；回退删 `/usr/lib/tmpfiles.d/50-nix-pam-chkpwd.conf` 与 `/run/wrappers/bin/unix_chkpwd` |
| `fix-nix-daemon-proxy.sh` | 给 `nix-daemon` 写 systemd drop-in，挂 mihomo 代理并加载新的 substituters | 新机器；mihomo 端口变了以后 | 覆盖写 drop-in；回退删 `/etc/systemd/system/nix-daemon.service.d/` 下对应文件 |
| `gc-nix.sh` | `nix store gc` + `nix store optimise`，回收无用路径并硬链接去重 | **删过世代之后**反复用 | 安全，只删无引用路径；不动当前世代 |

## 世代（不属于脚本，但配套）

```bash
# 只保留最近 3 个世代，再跑 gc-nix.sh
nix-env --delete-generations +3 -p ~/.local/state/nix/profiles/home-manager
nix-env --delete-generations +3 -p ~/.local/state/nix/profiles/profile
sudo bash ~/.config/home-manager/scripts/gc-nix.sh
```

## 不在 scripts/ 里的

`flake.nix` 里的镜像（`gh-proxy.org`、USTC nixpkgs tarball）和
`config/dev/mise/default.nix` 里的 `url_replacements` 是配置项，直接改文件即可。
