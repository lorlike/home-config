# 离线整句中英互译：Argos 的 OPUS-MT 模型（zh_en / en_zh 1.9）+ ctranslate2
# 直接推理。不装 argostranslate 完整依赖（stanza/spacy/torch 要几个 GB），
# 只拉 ctranslate2 + sentencepiece + tkinter（~640MB 解包）。
#
#   fy                       打开 Tk 翻译窗口
#   fy "句子"                命令行翻译（自动判断中/英）
#   echo "句子" | fy         管道输入
#   fy --html "句子"         输出 HTML 片段，给 GoldenDict Program 词典用
{
  pkgs,
  lib,
  config,
  ...
}:
let
  zhEnSrc = pkgs.fetchurl {
    url = "https://argos-net.com/v1/translate-zh_en-1_9.argosmodel";
    hash = "sha256-YuevWjpItTDke3s+XHjC3nkHPs2BV1DSvzqzW0pn2i0=";
  };
  enZhSrc = pkgs.fetchurl {
    url = "https://argos-net.com/v1/translate-en_zh-1_9.argosmodel";
    hash = "sha256-Qz58TwNNh/viNTFh4F8YZG15mUUvgBpOHwN4UiuYUKs=";
  };

  mkModel = dirName: src: pkgs.runCommand "argos-model-${dirName}-1.9" {
    nativeBuildInputs = [ pkgs.unzip ];
  } ''
    mkdir -p $out
    unzip -q ${src} -d tmp
    mv tmp/translate-${dirName}-1_9/* $out/
    rm -rf $out/stanza $out/README.md
  '';

  zhEnModel = mkModel "zh_en" zhEnSrc;
  enZhModel = mkModel "en_zh" enZhSrc;

  pythonEnv = pkgs.python3.withPackages (ps: [
    ps.ctranslate2
    ps.sentencepiece
    ps.tkinter
  ]);

  translatePy = pkgs.runCommand "offline-translate.py" { } ''
    substitute ${./translate.py} $out \
      --replace-fail "@ZH_EN_MODEL@" "${zhEnModel}" \
      --replace-fail "@EN_ZH_MODEL@" "${enZhModel}"
    chmod +x $out
  '';
in {
  home.packages = [
    (pkgs.writeShellScriptBin "fy" ''
      exec ${pythonEnv}/bin/python3 ${translatePy} "$@"
    '')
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
