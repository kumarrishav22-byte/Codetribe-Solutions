#!/usr/bin/env python3
"""Checks the catalogue against its sources: every quotation word for word, and every Standard Ebooks page.

  python3 scripts/catalog/verify.py [folder for cached texts]
Text files are fetched once and cached, a few at a time, out of courtesy to the sites. Book files are not downloaded.
"""
import concurrent.futures as cf, json, pathlib, re, sys, unicodedata, urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[2]
CACHE = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".catalog-cache"); CACHE.mkdir(parents=True, exist_ok=True)

def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "catalogue-check/1.0"}), timeout=50) as r:
        return r.read().decode("utf-8", "replace")

def text(number):
    file = CACHE / f"{number}.txt"
    if not file.exists() or file.stat().st_size < 1000: file.write_text(get(f"https://www.gutenberg.org/cache/epub/{number}/pg{number}.txt"), encoding="utf-8")
    return file.read_text(encoding="utf-8")

def flat(s):
    s = unicodedata.normalize("NFKD", s).lower()
    s = re.sub(r"\[\d+\]", "", s)  # footnote marks
    return " ".join(re.findall(r"[a-z0-9]+", s.replace("\u2019", "").replace("'", "")))

def main():
    doc = json.loads((ROOT / "Marginalia/Resources/catalog.json").read_text(encoding="utf-8"))
    bad = []
    numbers = sorted({int(i["bookID"][3:]) for i in doc["insights"]})
    with cf.ThreadPoolExecutor(3) as pool:
        texts = dict(zip(numbers, (flat(t) for t in pool.map(text, numbers))))
        for i in doc["insights"]:
            if flat(i["text"]) not in texts[int(i["bookID"][3:])]: bad.append(f"passage {i['id']}: {i['text'][:70]}")
        paths = [b["standardEbooks"] for b in doc["books"] if "standardEbooks" in b]
        def page(p):
            try: return f"/ebooks/{p}/downloads/{p.replace('_', '-').replace('/', '_')}.epub" in get(f"https://standardebooks.org/ebooks/{p}")
            except Exception as e: return str(e)
        for p, ok in zip(paths, pool.map(page, paths)):
            if ok is not True: bad.append(f"standard ebooks {p}: {ok or 'no such download on the page'}")
    print("\n".join(bad) or f"All {len(doc['insights'])} passages and {len(paths)} Standard Ebooks editions check out.")
    sys.exit(bool(bad))

if __name__ == "__main__":
    main()
