#!/usr/bin/env python3
"""Builds Marginalia/Resources/catalog.json from books.py and paths.py.

Needs Project Gutenberg's own catalogue (about 6 MB), which supplies author dates and proves that each id
belongs to the book it is supposed to:
  curl -LO https://www.gutenberg.org/cache/epub/feeds/pg_catalog.csv.gz
  python3 scripts/catalog/build.py pg_catalog.csv.gz
"""
import csv, gzip, json, pathlib, re, sys, unicodedata
from books import BOOKS
from paths import PATHS, FEATURES, INSIGHTS

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "Marginalia/Resources/catalog.json"
# Texts with no single author, and names Gutenberg files differently.
ANONYMOUS = {2017, 2388, 3283}
ALIASES = {59709: "Zhuangzi", 132: "Sunzi", 1570: "Atkinson", 15877: "Marcus Aurelius", 37134: "Strunk", 2554: "Dostoyevsky", 28054: "Dostoyevsky"}
TITLES = {15877: "Thoughts of Marcus Aurelius", 216: "Tao Teh King"}
# Plutarch's translators are a committee that the catalogue does not list.
UNLISTED = {674}

def plain(text):
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode().lower()
    return re.sub(r"[^a-z0-9 ]", " ", text)

def years(entry):
    m = re.search(r"(\d+)\??( B\.?C\.?E?\.?)?-(?:ca\. )?(\d+)\??( B\.?C\.?E?\.?)?", entry)
    if not m: return None, None
    sign = lambda y, bc: -int(y) if bc else int(y)
    return sign(m[1], m[2]), sign(m[3], m[4])

def main(path):
    csv.field_size_limit(10**7)
    with gzip.open(path, "rt", encoding="utf-8") as f:
        official = {int(r["Text#"]): r for r in csv.DictReader(f)}
    problems, books = [], []
    for number, title, author, year, subject, topics, summary, why, standard, translator in BOOKS:
        row = official.get(number)
        if not row: problems.append(f"{number}: not in Gutenberg's catalogue"); continue
        found = plain(row["Title"] + " " + row["Authors"])
        words = [w for w in plain(TITLES.get(number, title)).split() if len(w) > 3]
        if words and not any(w in found for w in words): problems.append(f"{number}: {title!r} is {row['Title']!r}")
        name = ALIASES.get(number, author)
        if number not in ANONYMOUS and plain(name).split()[-1] not in found: problems.append(f"{number}: {author!r} is {row['Authors']!r}")
        for person in (translator or "").split(" and "):
            if person and number not in UNLISTED and plain(person.split(",")[0]).split()[-1] not in found: problems.append(f"{number}: translator {person!r} not in {row['Authors']!r}")
        birth, death = (None, None) if number in ANONYMOUS else years(row["Authors"].split(";")[0])
        entry = dict(id=f"pg-{number}", title=title, author=author, authorBirth=birth, authorDeath=death, translator=translator, year=year,
                     subject=subject, topics=topics, summary=summary, why=why, gutenberg=number, standardEbooks=standard, language="en")
        books.append({k: v for k, v in entry.items() if v is not None})
    known = {b[0] for b in BOOKS}
    ref = lambda n: f"pg-{n}" if n in known else problems.append(f"path or feature names unknown book {n}")
    document = dict(
        books=books,
        paths=[dict(id=i, title=t, subtitle=s, intent=intent, subject=subject, steps=[dict(bookID=ref(n), note=note) for n, note in steps]) for i, t, s, subject, intent, steps in PATHS],
        features=[dict(id=i, title=t, subtitle=s, subject=subject, bookIDs=[ref(n) for n in ns]) for i, t, s, subject, ns in FEATURES],
        insights=[dict(id=f"{n}-{k}", text=text.replace("--", "\u2014").replace("'", "\u2019"), bookID=ref(n), source=where) for k, (n, where, text) in enumerate(INSIGHTS)],
    )
    if problems: sys.exit("\n".join(problems))
    text = json.dumps(document, ensure_ascii=False, indent=1).replace("'", "\u2019")
    OUT.write_text(text + "\n", encoding="utf-8")
    print(f"{len(books)} books, {len(PATHS)} paths, {len(FEATURES)} collections, {len(INSIGHTS)} passages -> {OUT.relative_to(ROOT)}")

if __name__ == "__main__":
    main(sys.argv[1])
