#!/usr/bin/env python3
"""离线中英互译：ctranslate2 + sentencepiece 直接跑 Argos 的 OPUS-MT 模型。

不带参数启动时打开 Tk 小窗口；带文本或管道输入时走命令行：

  fy "今天天气不错"            # 中→英
  fy "It's a nice day."        # 英→中
  echo "你好" | fy
  fy -f en "hello world"       # 强制方向
  fy --html "句子"             # 供 GoldenDict Program 词典调用
"""
import html
import os
import re
import sys
import time

ZH_EN_DIR = "@ZH_EN_MODEL@"
EN_ZH_DIR = "@EN_ZH_MODEL@"

CJK_RE = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]")
SINGLE_EN_WORD_RE = re.compile(r"[A-Za-z][A-Za-z'’-]*")

_CACHE = {}


def normalize_lang(value):
    if value is None:
        return None
    v = value.strip().lower()
    if v in ("zh", "cn", "zh-cn", "chinese", "中", "中文"):
        return "zh"
    if v in ("en", "eng", "english", "英", "英文"):
        return "en"
    raise SystemExit(f"不支持的语言: {value}（可用 zh / en）")


def detect_direction(text):
    # 只要含中文就当中文输入：英文句子通常不会夹中文，中文里夹英文单词很常见。
    return "zh" if CJK_RE.search(text) else "en"


def _load(src):
    if src not in _CACHE:
        import ctranslate2
        import sentencepiece as spm

        base = ZH_EN_DIR if src == "zh" else EN_ZH_DIR
        sp = spm.SentencePieceProcessor(model_file=os.path.join(base, "sentencepiece.model"))
        tr = ctranslate2.Translator(os.path.join(base, "model"), device="cpu", compute_type="auto")
        _CACHE[src] = (sp, tr)
    return _CACHE[src]


def _chunk_long(sentence, limit=300):
    if len(sentence) <= limit:
        return [sentence]
    # 长句按逗号/分号等断开，避免一次喂给模型过长导致质量下降
    parts = re.split(r"(?<=[,，;；、：:])", sentence)
    out, buf = [], ""
    for part in parts:
        if len(buf) + len(part) <= limit:
            buf += part
        else:
            if buf:
                out.append(buf.strip())
            buf = part if len(part) <= limit else part[:limit]
    if buf.strip():
        out.append(buf.strip())
    return [p for p in out if p]


def split_sentences(paragraph):
    pieces = []
    for chunk in re.split(r"(?<=[。！？])", paragraph):
        for sub in re.split(r"(?<=[.!?])\s+(?=[A-Z0-9\"'“‘(])", chunk):
            sub = sub.strip()
            if sub:
                pieces.extend(_chunk_long(sub))
    return pieces


def normalize_zh_punctuation(text):
    # 模型输出的中文常是半角标点，前面是汉字时换成全角。
    if not CJK_RE.search(text):
        return text
    text = re.sub(r"(?<=[\u4e00-\u9fff])\s*,\s*", "，", text)
    text = re.sub(r"(?<=[\u4e00-\u9fff])\s*\?\s*", "？", text)
    text = re.sub(r"(?<=[\u4e00-\u9fff])\s*!\s*", "！", text)
    text = re.sub(r"(?<=[\u4e00-\u9fff])\s*;\s*", "；", text)
    text = re.sub(r"(?<=[\u4e00-\u9fff])\s*:\s*", "：", text)
    return text


def translate(text, src=None):
    text = text.strip()
    if not text:
        return "", src or "zh"
    if src is None:
        src = detect_direction(text)
    sp, tr = _load(src)

    dst_paragraphs = []
    for paragraph in (p.strip() for p in text.splitlines()):
        if not paragraph:
            continue
        sentences = split_sentences(paragraph)
        if not sentences:
            continue
        tokens = [sp.encode(s, out_type=str) for s in sentences]
        results = tr.translate_batch(
            tokens,
            beam_size=4,
            num_hypotheses=1,
            length_penalty=0.2,
            replace_unknowns=True,
            return_scores=False,
        )
        translated = []
        for res in results:
            dec = sp.decode_pieces(res.hypotheses[0]).replace("▁", " ").replace("_", " ")
            dec = dec.strip()
            if dec:
                translated.append(dec)
        sep = "" if src == "en" else " "
        paragraph_out = sep.join(translated)
        if src == "en":
            paragraph_out = normalize_zh_punctuation(paragraph_out)
        dst_paragraphs.append(paragraph_out)

    return "\n".join(dst_paragraphs), src


USAGE = """用法:
  fy                       打开翻译窗口
  fy <文本...>             自动判断中/英并翻译
  fy -f zh|en <文本>       指定源语言
  fy -t zh|en <文本>       指定目标语言
  fy --html <文本>         输出 HTML（GoldenDict Program 词典用）
  echo <文本> | fy         从标准输入翻译
"""


def run_gui():
    import tkinter as tk
    from tkinter import ttk

    root = tk.Tk(className="offline-translate")
    root.title("离线翻译 · 中 ⇄ 英")
    root.geometry("760x560")
    root.minsize(520, 380)

    try:
        import tkinter.font as tkfont

        families = set(tkfont.families(root))
        family = "Noto Sans CJK SC" if "Noto Sans CJK SC" in families else (
            "WenQuanYi Zen Hei" if "WenQuanYi Zen Hei" in families else None
        )
        font = (family, 11) if family else ("TkDefaultFont", 11)
    except Exception:
        font = ("TkDefaultFont", 11)

    toolbar = ttk.Frame(root, padding=(10, 8, 10, 4))
    toolbar.pack(fill="x")

    ttk.Label(toolbar, text="方向:").pack(side="left")
    direction = ttk.Combobox(
        toolbar, values=("自动", "中 → 英", "英 → 中"), state="readonly", width=8
    )
    direction.set("自动")
    direction.pack(side="left", padx=(4, 12))

    status_var = tk.StringVar(value="Ctrl+Enter 翻译")
    status_label = ttk.Label(root, textvariable=status_var, padding=(12, 4))

    body = ttk.Frame(root, padding=(10, 0, 10, 0))
    body.pack(fill="both", expand=True)
    body.columnconfigure(0, weight=1)
    body.rowconfigure(1, weight=1)
    body.rowconfigure(4, weight=1)

    ttk.Label(body, text="原文").grid(row=0, column=0, sticky="w", pady=(4, 2))
    src_frame = ttk.Frame(body)
    src_frame.grid(row=1, column=0, sticky="nsew")
    src_text = tk.Text(src_frame, wrap="word", font=font, undo=True)
    src_text.pack(side="left", fill="both", expand=True)
    src_scroll = ttk.Scrollbar(src_frame, orient="vertical", command=src_text.yview)
    src_scroll.pack(side="right", fill="y")
    src_text.configure(yscrollcommand=src_scroll.set)

    ttk.Label(body, text="译文").grid(row=3, column=0, sticky="w", pady=(8, 2))
    dst_frame = ttk.Frame(body)
    dst_frame.grid(row=4, column=0, sticky="nsew")
    dst_text = tk.Text(dst_frame, wrap="word", font=font, state="disabled")
    dst_text.pack(side="left", fill="both", expand=True)
    dst_scroll = ttk.Scrollbar(dst_frame, orient="vertical", command=dst_text.yview)
    dst_scroll.pack(side="right", fill="y")
    dst_text.configure(yscrollcommand=dst_scroll.set)

    def do_translate(event=None):
        text = src_text.get("1.0", "end").strip()
        if not text:
            return "break"
        mode = direction.get()
        src = "zh" if mode == "中 → 英" else ("en" if mode == "英 → 中" else None)
        status_var.set("翻译中…")
        root.update_idletasks()
        t0 = time.perf_counter()
        try:
            out, used = translate(text, src)
        except Exception as exc:  # noqa: BLE001
            status_var.set(f"出错: {exc}")
            return "break"
        dt = (time.perf_counter() - t0) * 1000
        dst_text.configure(state="normal")
        dst_text.delete("1.0", "end")
        dst_text.insert("1.0", out)
        dst_text.configure(state="disabled")
        status_var.set(f"{'中 → 英' if used == 'zh' else '英 → 中'} · {dt:.0f} ms · Ctrl+Enter 翻译")
        return "break"

    def do_copy():
        text = dst_text.get("1.0", "end-1c")
        if text:
            root.clipboard_clear()
            root.clipboard_append(text)
            status_var.set("译文已复制到剪贴板")

    def do_clear():
        src_text.delete("1.0", "end")
        dst_text.configure(state="normal")
        dst_text.delete("1.0", "end")
        dst_text.configure(state="disabled")
        status_var.set("Ctrl+Enter 翻译")
        src_text.focus_set()

    ttk.Button(toolbar, text="翻译", command=do_translate).pack(side="right")
    ttk.Button(toolbar, text="复制译文", command=do_copy).pack(side="right", padx=(0, 6))
    ttk.Button(toolbar, text="清空", command=do_clear).pack(side="right", padx=(0, 6))

    status_label.pack(fill="x", anchor="w")
    root.bind("<Control-Return>", do_translate)
    src_text.bind("<Control-Return>", do_translate)
    src_text.focus_set()
    root.mainloop()


def main():
    args = sys.argv[1:]
    force_gui = False
    from_lang = None
    to_lang = None
    as_html = False
    text_parts = []
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("-h", "--help"):
            print(USAGE)
            return 0
        if a == "--gui":
            force_gui = True
        elif a in ("-f", "--from"):
            i += 1
            if i >= len(args):
                raise SystemExit("缺少 -f 的语言")
            from_lang = normalize_lang(args[i])
        elif a in ("-t", "--to"):
            i += 1
            if i >= len(args):
                raise SystemExit("缺少 -t 的语言")
            to_lang = normalize_lang(args[i])
        elif a == "--html":
            as_html = True
        elif a in ("-v", "--version"):
            print("offline translator (Argos zh_en/en_zh 1.9)")
            return 0
        elif a == "--":
            text_parts.extend(args[i + 1 :])
            break
        else:
            text_parts.append(a)
        i += 1

    src = from_lang
    if src is None and to_lang is not None:
        src = "en" if to_lang == "zh" else "zh"

    text = " ".join(text_parts).strip()
    if not text and not force_gui and not sys.stdin.isatty():
        text = sys.stdin.read().strip()
    if force_gui or (not text):
        run_gui()
        return 0

    # GoldenDict 的 Program 词典对单个英文单词不调用模型，交给 ECDICT 词典。
    if as_html and SINGLE_EN_WORD_RE.fullmatch(text):
        return 0

    out, used = translate(text, src)
    if as_html:
        label = "中 → 英" if used == "zh" else "英 → 中"
        escaped = html.escape(out).replace("\n", "<br>")
        print(
            "<div class=\"argos-translate\">"
            f"<span style=\"color:gray;font-size:small\">离线翻译 · {label}</span>"
            f"<div style=\"margin-top:4px;font-size:large\">{escaped}</div></div>"
        )
    else:
        print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
