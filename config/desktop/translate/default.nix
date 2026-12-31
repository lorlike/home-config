# 中英互译：优先直连 MyMemory 在线翻译（3 秒内无结果就放弃），
# 超时/失败则回退本地 QuickMT 200M 模型（CTranslate2 int8，CC-BY-4.0，
# FLORES zh-en BLEU 30.0 vs OPUS-MT 22.99；en-zh chrF2 35.22 vs 29.20）。
# 单个英文单词直接查本地 ECDICT 词库，输出音标/多词性释义/英文释义/词形/词频，
# 类似 Google 翻译的单词卡片。只用 ctranslate2 + sentencepiece + tkinter。
#
#   fy                       终端 TUI（Enter 翻译，Tab 切方向，Ctrl+Y 复制）
#   fy "句子"                命令行翻译（自动判断中/英）
#   echo "句子" | fy         管道输入
#   fy --local "句子"        只用本地模型，不试在线
#   fy --gui                 Tk 图形窗口
#   trans-popup              单例弹窗 toggle：未开则 spawn-floating kitty + fy，已开则关掉
{
  pkgs,
  lib,
  config,
  ...
}:
let
  # QuickMT 200M（value-productions 的 int8 CTranslate2 转换版）：
  #   https://huggingface.co/value-productions/quickmt-zh-en-int8
  #   https://huggingface.co/value-productions/quickmt-en-zh-int8
  quickmtConfig = pkgs.fetchurl {
    url = "https://hf-mirror.com/value-productions/quickmt-zh-en-int8/resolve/main/config.json";
    hash = "sha256-Zu3F1YzrgSpBtLeESXAB+BXDVACIT0CYSxneKeG8PWk=";
  };

  zhEnModel = pkgs.runCommand "quickmt-zh-en-int8" { } ''
    mkdir -p $out
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-zh-en-int8/resolve/main/model.bin";
      hash = "sha256-DS/r13BzihS/rQZOvMw4ppBhXr7Cmt+HcTKk5hNx2+A=";
    }} $out/model.bin
    cp ${quickmtConfig} $out/config.json
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-zh-en-int8/resolve/main/src.spm.model";
      hash = "sha256-VhWdw6hgeAXw4/LPTJHzfuIh6R+4JOuzYmItIhhYcss=";
    }} $out/src.spm.model
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-zh-en-int8/resolve/main/tgt.spm.model";
      hash = "sha256-wj3Bqma3uYJj2oZxN6frQdXkVzmE+xAMCylfMBA4GCM=";
    }} $out/tgt.spm.model
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-zh-en-int8/resolve/main/source_vocabulary.json";
      hash = "sha256-9TX1e72zBgJ+nrvo2KQan507lGUnnJA7Qt5+UBhq1SI=";
    }} $out/source_vocabulary.json
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-zh-en-int8/resolve/main/target_vocabulary.json";
      hash = "sha256-V4z8a0T44iqFVqGUh628Wzk17PqtMQvC3XmtK5PFufM=";
    }} $out/target_vocabulary.json
  '';

  enZhModel = pkgs.runCommand "quickmt-en-zh-int8" { } ''
    mkdir -p $out
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-en-zh-int8/resolve/main/model.bin";
      hash = "sha256-3lXtZ3Eq7W/+P/I8Pn0QFWY73mE+xFNumh1tV+R9/p4=";
    }} $out/model.bin
    cp ${quickmtConfig} $out/config.json
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-en-zh-int8/resolve/main/src.spm.model";
      hash = "sha256-w3Px14dTMTsNvDNwWL+EUOH91v5mKknglBr/zkTsFMU=";
    }} $out/src.spm.model
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-en-zh-int8/resolve/main/tgt.spm.model";
      hash = "sha256-I9A9Vi/D+P5X5JfawOzkgnwlRnWoDBA/xLtAQGOM62c=";
    }} $out/tgt.spm.model
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-en-zh-int8/resolve/main/source_vocabulary.json";
      hash = "sha256-PAs2hjnvZ6N0845XL+WgywAfwOyZ8WeHBlJYvlkXmhA=";
    }} $out/source_vocabulary.json
    cp ${pkgs.fetchurl {
      url = "https://hf-mirror.com/value-productions/quickmt-en-zh-int8/resolve/main/target_vocabulary.json";
      hash = "sha256-o+8EAm5DQrfMyI3s7Nzd28oINbCHrC56mlSwjAH/bZ8=";
    }} $out/target_vocabulary.json
  '';

  # ECDICT 英汉词库（MIT，仅保留单个英文单词，~40 万词条），构建成 SQLite：
  # 音标、多词性中文释义、英文释义、词形变化、考试标签、BNC/COCA 词频。
  ecdictDb = pkgs.runCommand "ecdict-dict.db" {
    nativeBuildInputs = [ pkgs.python3 ];
  } ''
    python3 ${./build_ecdict.py} ${pkgs.fetchurl {
      url = "https://raw.githubusercontent.com/skywind3000/ECDICT/master/ecdict.csv";
      hash = "sha256-0ey9+e4rkgr7b0MMpra7n1WViM8N/4bgS9JV+TkIQ8w=";
    }} $out
  '';

  pythonEnv = pkgs.python3.withPackages (ps: [
    ps.ctranslate2
    ps.sentencepiece
    ps.tkinter
  ]);

  translatePy = pkgs.runCommand "offline-translate.py" { } ''
    substitute ${./translate.py} $out \
      --replace-fail "@ZH_EN_MODEL@" "${zhEnModel}" \
      --replace-fail "@EN_ZH_MODEL@" "${enZhModel}" \
      --replace-fail "@ECDICT_DB@" "${ecdictDb}"
    chmod +x $out
  '';
  # 单例弹窗：已有 offline-translate 窗口就关掉它（toggle），没有才起一个新的。
  # flock 串行化 + 启动后等窗口出现，避免连按两次时重复开窗。
  popup = pkgs.writeShellScriptBin "trans-popup" ''
    set -euo pipefail
    export XDG_RUNTIME_DIR="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
    umbriel="${config.home.homeDirectory}/.nix-profile/bin/umbriel"
    lock="$XDG_RUNTIME_DIR/trans-popup.lock"
    exec 9>"$lock"
    ${pkgs.util-linux}/bin/flock 9

    find_win() {
      "$umbriel" windows --json 2>/dev/null \
        | ${pkgs.jq}/bin/jq -r '.[] | select(.app_id == "offline-translate") | .id' \
        | head -n 1 || true
    }

    win="$(find_win)"
    if [ -n "$win" ]; then
      "$umbriel" msg window-close "$win" >/dev/null 2>&1 || true
      exit 0
    fi

    "$umbriel" msg spawn-floating "kitty --app-id offline-translate --title 离线翻译 fy" >/dev/null 2>&1 || true

    # 等窗口映射后再释放锁，否则连按两次时第二次会抢在窗口出现前又开一个。
    for ((i = 0; i < 50; i++)); do
      ${pkgs.coreutils}/bin/sleep 0.1
      win="$(find_win)"
      if [ -n "$win" ]; then
        break
      fi
    done

    # 只给这个弹窗把 fcitx5 切到激活态（rime），不影响其他窗口。
    # 全局 ActiveByDefault 保持 False（新窗口默认 us），这里针对弹窗当前焦点上下文
    # 调用 fcitx5-remote -o，让 Shift 中英切换和中文输入直接可用。
    if [ -n "$win" ] && [ -x /usr/sbin/fcitx5-remote ]; then
      for ((i = 0; i < 20; i++)); do
        focused=$("$umbriel" windows --json 2>/dev/null \
          | ${pkgs.jq}/bin/jq -r '.[] | select(.app_id == "offline-translate") | .focused' \
          | head -n 1 || true)
        if [ "$focused" = "true" ]; then
          break
        fi
        ${pkgs.coreutils}/bin/sleep 0.1
      done
      /usr/sbin/fcitx5-remote -o >/dev/null 2>&1 || true
    fi
  '';
in {
  home.packages = [
    (pkgs.writeShellScriptBin "fy" ''
      exec ${pythonEnv}/bin/python3 ${translatePy} "$@"
    '')
    popup
  ];

  xdg.dataFile."applications/offline-translate.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=离线翻译
    Name[en]=Offline Translate
    Comment=中英互译（离线 Argos 模型）
    Exec=${config.home.homeDirectory}/.nix-profile/bin/fy --gui
    Terminal=false
    Categories=Utility;Office;
    Keywords=translate;translation;翻译;中英;
    Icon=accessories-dictionary
  '';
}
