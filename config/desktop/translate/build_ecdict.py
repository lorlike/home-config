import csv, os, re, sqlite3, sys

src, out = sys.argv[1], sys.argv[2]
word_re = re.compile(r"^[A-Za-z][A-Za-z'’-]*$")
if os.path.exists(out):
    os.unlink(out)
con = sqlite3.connect(out)
cur = con.cursor()
cur.execute("PRAGMA journal_mode=OFF")
cur.execute("PRAGMA synchronous=OFF")
cur.execute(
    "CREATE TABLE entries ("
    "word_lower TEXT PRIMARY KEY, word TEXT, phonetic TEXT, definition TEXT, "
    "translation TEXT, collins TEXT, oxford TEXT, tag TEXT, bnc TEXT, frq TEXT, exchange TEXT)"
)
rows = []
count = 0
with open(src, newline="", encoding="utf-8") as f:
    for r in csv.DictReader(f):
        w = (r.get("word") or "").strip()
        if not word_re.match(w):
            continue
        if not (r.get("definition") or "").strip() and not (r.get("translation") or "").strip():
            continue
        rows.append((
            w.lower(), w,
            r.get("phonetic", ""), r.get("definition", ""), r.get("translation", ""),
            r.get("collins", ""), r.get("oxford", ""), r.get("tag", ""),
            r.get("bnc", ""), r.get("frq", ""), r.get("exchange", ""),
        ))
        count += 1
        if len(rows) >= 5000:
            cur.executemany("INSERT OR REPLACE INTO entries VALUES (?,?,?,?,?,?,?,?,?,?,?)", rows)
            rows.clear()
if rows:
    cur.executemany("INSERT OR REPLACE INTO entries VALUES (?,?,?,?,?,?,?,?,?,?,?)", rows)
con.commit()
cur.execute("VACUUM")
con.commit()
con.close()
print(f"built {count} entries -> {out} ({os.path.getsize(out)} bytes)")
