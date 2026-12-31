#!/usr/bin/env python3
"""中英互译：优先直连 MyMemory 在线翻译（3 秒内无结果就放弃），
否则 / 超时则回退本地 Argos OPUS-MT 模型（CTranslate2 推理，完全离线）。

不带参数在终端里启动时打开 curses TUI；带文本或管道输入时走命令行：

  fy                           TUI（终端界面，Tab 切方向，Ctrl+Y 复制）
  fy --gui                     打开 Tk 图形窗口
  fy "今天天气不错"            # 中→英
  fy "It's a nice day."        # 英→中
  echo "你好" | fy
  fy -f en "hello world"       # 强制方向
  fy --local "..."             只用本地模型，不试在线

单个英文单词（如 fy apple）直接查 ECDICT 词库，输出音标、多词性释义、
英文释义、词形变化、考试标签和词频，类似 Google 翻译的单词卡片。
"""
import html
import http.client
import json
import os
import re
import sys
import threading
import time
import urllib.parse
import urllib.request

ZH_EN_DIR = "@ZH_EN_MODEL@"
EN_ZH_DIR = "@EN_ZH_MODEL@"
ECDICT_DB = "@ECDICT_DB@"

SINGLE_EN_WORD_RE = re.compile(r"^[A-Za-z][A-Za-z'’-]*$")
_DICT_CONN = None
_TAG_NAMES = {
    "zk": "中考",
    "gk": "高考",
    "cet4": "四级",
    "cet6": "六级",
    "ky": "考研",
    "ielts": "雅思",
    "toefl": "托福",
    "gre": "GRE",
}
_EXCHANGE_NAMES = {
    "p": "过去式",
    "d": "过去分词",
    "i": "现在分词",
    "3": "第三人称单数",
    "s": "复数",
    "r": "比较级",
    "t": "最高级",
    "0": "原形",
}

# 在线翻译：MyMemory 免费接口（直连，不走代理），3 秒拿不到结果就回退本地。
ONLINE_TIMEOUT = 3.0
MYMEMORY_URL = "https://api.mymemory.translated.net/get"
MYMEMORY_MAX_CHARS = 450
FORCE_LOCAL = os.environ.get("FY_OFFLINE", "") in ("1", "true", "yes")

CJK_RE = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]")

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


def _dict_connection():
    global _DICT_CONN
    if _DICT_CONN is None:
        import sqlite3

        _DICT_CONN = sqlite3.connect(f"file:{ECDICT_DB}?mode=ro", uri=True)
    return _DICT_CONN


def lookup_word(word):
    """单个英文单词的 ECDICT 词条；查不到返回 None。"""
    if not SINGLE_EN_WORD_RE.fullmatch(word):
        return None
    try:
        row = _dict_connection().execute(
            "SELECT word, phonetic, definition, translation, collins, oxford, "
            "tag, bnc, frq, exchange FROM entries WHERE word_lower = ?",
            (word.lower(),),
        ).fetchone()
    except Exception:  # noqa: BLE001
        return None
    if not row:
        return None
    w, phonetic, definition, translation, collins, oxford, tag, bnc, frq, exchange = row

    lines = [w + (f"  /{phonetic.replace(chr(39), 'ˈ').replace(',', 'ˌ')}/" if phonetic else "")]
    meta = []
    if collins and collins not in ("0", ""):
        meta.append("柯林斯 " + "★" * int(collins))
    if oxford == "1":
        meta.append("牛津核心词")
    tags = [_TAG_NAMES.get(t, t) for t in (tag or "").split()]
    if tags:
        meta.append("考试: " + " ".join(tags))
    if meta:
        lines.append("  ".join(meta))

    if translation:
        lines.append("")
        for line in translation.split("\\n"):
            if line.strip():
                lines.append(line.strip())

    if definition:
        defs = [d.strip() for d in definition.split("\\n") if d.strip()]
        if defs:
            lines.append("")
            lines.append("英文释义:")
            lines.extend(f"  {d}" for d in defs)

    if exchange:
        forms = []
        for item in exchange.split("/"):
            if ":" not in item:
                continue
            key, value = item.split(":", 1)
            label = _EXCHANGE_NAMES.get(key)
            if label and value:
                forms.append(f"{label} {value}")
        if forms:
            lines.append("")
            lines.append("词形变化: " + "；".join(forms))

    freq = []
    if bnc and bnc != "0":
        freq.append(f"BNC {bnc}")
    if frq and frq != "0":
        freq.append(f"COCA {frq}")
    if freq:
        lines.append("词频: " + " · ".join(freq))

    return "\n".join(lines)


def _load(src):
    if src not in _CACHE:
        import ctranslate2
        import sentencepiece as spm

        base = ZH_EN_DIR if src == "zh" else EN_ZH_DIR
        src_sp = spm.SentencePieceProcessor(model_file=os.path.join(base, "src.spm.model"))
        tgt_sp = spm.SentencePieceProcessor(model_file=os.path.join(base, "tgt.spm.model"))
        tr = ctranslate2.Translator(base, device="cpu", compute_type="auto")
        _CACHE[src] = (src_sp, tgt_sp, tr)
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


_MM_CONN = None
_MM_LOCK = threading.Lock()


def _mymemory_parse(data):
    status = data.get("responseStatus")
    result = data.get("responseData") or {}
    translated = result.get("translatedText")
    if str(status) != "200" or not isinstance(translated, str) or not translated.strip():
        return None
    if "MYMEMORY WARNING" in translated.upper() or "QUERY LENGTH LIMIT" in translated.upper():
        return None
    return html.unescape(translated).strip()


def _mymemory_request(chunk, pair):
    global _MM_CONN
    query = urllib.parse.urlencode({"q": chunk, "langpair": pair})
    path = f"/get?{query}"
    headers = {"User-Agent": "Mozilla/5.0", "Connection": "keep-alive"}

    def do_request(conn):
        conn.request("GET", path, headers=headers)
        resp = conn.getresponse()
        body = resp.read()
        if resp.status != 200:
            raise RuntimeError(f"http {resp.status}")
        return json.loads(body.decode("utf-8"))

    # 复用同一条 HTTPS 连接，省掉每次请求的 DNS/TLS 握手（直连，不走代理）。
    if _MM_LOCK.acquire(timeout=0.2):
        try:
            conn = _MM_CONN or http.client.HTTPSConnection(
                "api.mymemory.translated.net", timeout=ONLINE_TIMEOUT
            )
            try:
                data = do_request(conn)
                _MM_CONN = conn
            except Exception:
                try:
                    conn.close()
                except Exception:
                    pass
                _MM_CONN = None
                raise
        finally:
            _MM_LOCK.release()
    else:
        conn = http.client.HTTPSConnection("api.mymemory.translated.net", timeout=ONLINE_TIMEOUT)
        try:
            data = do_request(conn)
        finally:
            try:
                conn.close()
            except Exception:
                pass
    return _mymemory_parse(data)


def _mymemory_chunks(text):
    """MyMemory 单次请求上限 500 字符；按段落/句子拆到 <=450 字符。"""
    if len(text) <= MYMEMORY_MAX_CHARS:
        return [text]
    chunks = []
    for paragraph in text.splitlines():
        paragraph = paragraph.strip()
        if not paragraph:
            continue
        pieces = []
        for sentence in re.split(r"(?<=[。！？.!?])\s*", paragraph):
            sentence = sentence.strip()
            if not sentence:
                continue
            while len(sentence) > MYMEMORY_MAX_CHARS:
                pieces.append(sentence[:MYMEMORY_MAX_CHARS])
                sentence = sentence[MYMEMORY_MAX_CHARS:]
            if sentence:
                pieces.append(sentence)
        buf = ""
        for piece in pieces:
            sep = "" if CJK_RE.search(buf or piece) else " "
            if not buf:
                buf = piece
            elif len(buf) + len(sep) + len(piece) <= MYMEMORY_MAX_CHARS:
                buf += sep + piece
            else:
                chunks.append(buf)
                buf = piece
        if buf:
            chunks.append(buf)
    return chunks


def _translate_online(text, src):
    """直连 MyMemory；整体 3 秒超时/出错/无结果返回 None。"""
    pair = "zh-CN|en" if src == "zh" else "en|zh-CN"
    result = {}

    def worker():
        try:
            parts = []
            for chunk in _mymemory_chunks(text):
                translated = _mymemory_request(chunk, pair)
                if translated is None:
                    result["text"] = None
                    return
                parts.append(translated)
            if len(parts) == 1:
                joined = parts[0]
            elif src == "zh":
                joined = " ".join(parts)
            else:
                joined = "".join(parts)
            if src == "en":
                joined = normalize_zh_punctuation(joined)
            result["text"] = joined
        except Exception:  # noqa: BLE001
            result["text"] = None

    thread = threading.Thread(target=worker, daemon=True)
    thread.start()
    thread.join(ONLINE_TIMEOUT)
    if thread.is_alive():
        return None
    return result.get("text")


def _translate_local(text, src):
    sp_src, sp_tgt, tr = _load(src)

    dst_paragraphs = []
    for paragraph in (p.strip() for p in text.splitlines()):
        if not paragraph:
            continue
        sentences = split_sentences(paragraph)
        if not sentences:
            continue
        tokens = [sp_src.encode(s, out_type=str) for s in sentences]
        results = tr.translate_batch(
            tokens,
            beam_size=5,
            num_hypotheses=1,
            replace_unknowns=True,
            return_scores=False,
        )
        translated = []
        for res in results:
            dec = sp_tgt.decode_pieces(res.hypotheses[0]).strip()
            if dec:
                translated.append(dec)
        sep = "" if src == "en" else " "
        paragraph_out = sep.join(translated)
        if src == "en":
            paragraph_out = normalize_zh_punctuation(paragraph_out)
        dst_paragraphs.append(paragraph_out)

    return "\n".join(dst_paragraphs)


def translate(text, src=None, force_local=None):
    """返回 (译文, 源语言, 引擎)；引擎为 dict / online / local。"""
    text = text.strip()
    if not text:
        return "", src or "zh", "local"
    if src is None:
        src = detect_direction(text)

    # 单个英文单词直接查本地 ECDICT 词条（音标/多词性释义/词形/词频），
    # 效果类似 Google 翻译的单词卡片；查不到再走整句翻译。
    if src == "en" and SINGLE_EN_WORD_RE.fullmatch(text):
        entry = lookup_word(text)
        if entry is not None:
            return entry, "en", "dict"

    if force_local is None:
        force_local = FORCE_LOCAL
    if not force_local:
        online = _translate_online(text, src)
        if online is not None:
            return online, src, "online"
    return _translate_local(text, src), src, "local"


USAGE = """用法:
  fy                       TUI 翻译界面（终端里）
  fy --gui                 打开 Tk 图形窗口
  fy <文本...>             自动判断中/英并翻译
  fy -f zh|en <文本>       指定源语言
  fy -t zh|en <文本>       指定目标语言
  fy --local <文本>        只用本地模型（不试在线）
  单个英文单词会查 ECDICT 词库，输出完整词条信息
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
            out, used, engine = translate(text, src)
        except Exception as exc:  # noqa: BLE001
            status_var.set(f"出错: {exc}")
            return "break"
        dt = (time.perf_counter() - t0) * 1000
        dst_text.configure(state="normal")
        dst_text.delete("1.0", "end")
        dst_text.insert("1.0", out)
        dst_text.configure(state="disabled")
        engine_label = {"online": "在线", "local": "本地", "dict": "词典"}.get(engine, engine)
        status_var.set(
            f"{engine_label} · {'中 → 英' if used == 'zh' else '英 → 中'} · {dt:.0f} ms · Ctrl+Enter 翻译"
        )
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


def run_tui():
    import curses
    import locale
    import subprocess
    import unicodedata

    try:
        locale.setlocale(locale.LC_ALL, "")
    except locale.Error:
        pass
    os.environ.setdefault("ESCDELAY", "25")

    modes = ["自动", "中 → 英", "英 → 中"]

    def char_width(ch):
        if unicodedata.combining(ch):
            return 0
        return 2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1

    def disp_width(text):
        return sum(char_width(ch) for ch in text)

    def fit(text, maxw):
        out, w = [], 0
        for ch in text:
            cw = char_width(ch)
            if w + cw > maxw:
                break
            out.append(ch)
            w += cw
        return "".join(out)

    def wrap(text, maxw):
        lines = []
        for raw_line in text.splitlines() or [""]:
            line, w = "", 0
            for ch in raw_line:
                cw = char_width(ch)
                if w + cw > maxw and line:
                    lines.append(line)
                    line, w = "", 0
                line += ch
                w += cw
            lines.append(line)
        return lines

    def main(stdscr):
        curses.curs_set(1)
        stdscr.keypad(True)
        try:
            curses.use_default_colors()
        except curses.error:
            pass
        curses.init_pair(1, curses.COLOR_CYAN, -1)
        curses.init_pair(2, curses.COLOR_GREEN, -1)
        curses.init_pair(3, curses.COLOR_BLACK, curses.COLOR_WHITE)
        curses.init_pair(4, curses.COLOR_YELLOW, -1)

        base_hint = "Enter 翻译 · Tab 切方向 · Ctrl+Y 复制译文 · PgUp/PgDn 翻历史 · Esc 退出"
        state = {
            "mode": 0,
            "history": [],
            "input": "",
            "status": base_hint,
            "scroll": 0,
            "last": "",
        }

        def draw():
            stdscr.erase()
            h, w = stdscr.getmaxyx()
            if h < 5 or w < 20:
                return
            title = f" 离线翻译 · Argos   方向: {modes[state['mode']]} "
            stdscr.addstr(0, 0, fit(title.ljust(w - 1), w - 1), curses.color_pair(3) | curses.A_BOLD)

            hist_lines = []
            for src_text, translated, _used in state["history"]:
                for line in wrap("你  " + src_text, w - 2):
                    hist_lines.append((line, curses.color_pair(2)))
                for line in wrap("译  " + translated, w - 2):
                    hist_lines.append((line, 0))
                hist_lines.append(("", 0))

            view_h = h - 3
            max_scroll = max(0, len(hist_lines) - view_h)
            if state["scroll"] > max_scroll:
                state["scroll"] = max_scroll
            end = len(hist_lines) - state["scroll"]
            start = max(0, end - view_h)
            for idx, (line, attr) in enumerate(hist_lines[start:end]):
                stdscr.addstr(1 + idx, 0, line, attr)

            prompt = "> "
            stdscr.addstr(h - 2, 0, fit(prompt + state["input"], w - 1), curses.color_pair(1) | curses.A_BOLD)
            cursor_x = min(w - 2, disp_width(prompt + state["input"]))
            stdscr.addstr(h - 1, 0, fit(state["status"], w - 1), curses.color_pair(4))
            stdscr.move(h - 2, cursor_x)
            stdscr.refresh()

        while True:
            draw()
            try:
                ch = stdscr.get_wch()
            except curses.error:
                continue
            except KeyboardInterrupt:
                break

            if ch == curses.KEY_RESIZE:
                continue
            if ch in (curses.KEY_ENTER, "\n", "\r", 10, 13):
                text = state["input"].strip()
                if not text:
                    continue
                src = None if state["mode"] == 0 else ("zh" if state["mode"] == 1 else "en")
                state["status"] = "翻译中…"
                draw()
                t0 = time.perf_counter()
                try:
                    out, used, engine = translate(text, src)
                except Exception as exc:  # noqa: BLE001
                    state["status"] = f"出错: {exc}"
                    continue
                dt = (time.perf_counter() - t0) * 1000
                state["history"].append((text, out, used))
                state["last"] = out
                state["input"] = ""
                state["scroll"] = 0
                label = "中 → 英" if used == "zh" else "英 → 中"
                engine_label = {"online": "在线", "local": "本地", "dict": "词典"}.get(engine, engine)
                state["status"] = f"{engine_label} · {label} · {dt:.0f} ms · {base_hint}"
            elif ch == "\t":
                state["mode"] = (state["mode"] + 1) % len(modes)
                state["status"] = f"方向: {modes[state['mode']]} · {base_hint}"
            elif ch in ("\x1b", 27):
                break
            elif ch == "\x03":
                break
            elif ch == "\x15":  # Ctrl+U
                state["input"] = ""
            elif ch == "\x19":  # Ctrl+Y
                if state["last"]:
                    try:
                        subprocess.run(["wl-copy"], input=state["last"].encode(), check=False)
                        state["status"] = "已复制最近一条译文到剪贴板"
                    except Exception as exc:  # noqa: BLE001
                        state["status"] = f"复制失败: {exc}"
            elif ch in (curses.KEY_BACKSPACE, "\b", 127, 8):
                state["input"] = state["input"][:-1]
            elif ch == curses.KEY_PPAGE:
                state["scroll"] += max(1, (h - 4) // 2)
            elif ch == curses.KEY_NPAGE:
                state["scroll"] = max(0, state["scroll"] - max(1, (h - 4) // 2))
            elif isinstance(ch, str) and ch.isprintable():
                state["input"] += ch
        return state["last"]

    last = curses.wrapper(main)
    if last:
        print(last)


def main():
    global FORCE_LOCAL
    args = sys.argv[1:]
    force_gui = False
    force_tui = False
    from_lang = None
    to_lang = None
    text_parts = []
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("-h", "--help"):
            print(USAGE)
            return 0
        if a == "--gui":
            force_gui = True
        elif a == "--tui":
            force_tui = True
        elif a == "--local":
            FORCE_LOCAL = True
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
        elif a in ("-v", "--version"):
            print("translator (google-via-proxy + local Argos zh_en/en_zh 1.9)")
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
    if not text and not force_gui and not force_tui and not sys.stdin.isatty():
        text = sys.stdin.read().strip()
    if force_gui:
        run_gui()
        return 0
    if force_tui or (not text):
        run_tui()
        return 0

    out, _used, _engine = translate(text, src)
    print(out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
