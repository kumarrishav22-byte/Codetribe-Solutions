#!/usr/bin/env python3
"""Builds Marginalia/Resources/handbook.epub, the short guide that ships with the app.

The text is original and dedicated to the public domain (CC0 1.0).
Run from anywhere: python3 scripts/build_handbook.py
"""
import html
import pathlib
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "Marginalia/Resources/handbook.epub"
STAMP = (2025, 1, 1, 0, 0, 0)  # Fixed, so that rebuilding gives the same file.

CHAPTERS = [
    ("Why read with a pencil", """
A book you have only passed your eyes over is a book you have met once at a party. You remember that it was pleasant. You could not say what it told you.

Readers have always known the cure. They wrote in the margins. For centuries people argued with authors in the white space beside the text, put a hand with a pointing finger next to a line worth finding again, and copied the best passages into a book of their own. The Latin word for these scribbles is marginalia, and it gave this app its name.

Writing something down does two things. It slows you to the speed of thought, and it leaves a trail back. The trail matters more than people expect. In a year you will not reread most of the books you finish, but you might well reread the forty sentences you chose from them.

# What this library is

The shelves here hold books that have lasted: philosophy, psychology, history, economics, lives, and a few novels that understand people better than most textbooks do. They are old enough to belong to everyone, which is why they are free. Some have been overtaken in their facts. A physics lecture from 1861 will not tell you about atoms. It will show you, better than almost anything since, how to look at a candle.

You can also bring your own books. Any EPUB or PDF without copy protection can be added from the Library tab and marked in the same way.

# What it is not

It is not a race. There are no points here, and nobody is watching. If you miss a week, your place is kept.
"""),
    ("Choosing what to read", """
There are more good books than you have evenings, so the question is never whether a book is worth reading. It is whether it is worth reading now.

# Follow a question

The best reason to open a book is that you want to know something. Why do I put things off? How do markets go mad? What did people do with their anger before they had a word for stress? A question gives you something to hold as you read, and it tells you what to underline.

If you have no question at the moment, borrow one. The reading paths are built around them. Each is a handful of books in an order that makes sense, so that the second is easier because of the first.

# Give a book fifty pages, then decide

You owe an author a fair hearing, not your whole month. If a book has not begun to speak to you after fifty pages, put it down without guilt. It may be the wrong book, or only the wrong year. Set it back to Want to read and move on.

# Mix the difficult with the easy

Keep two books going if you like: one that asks for a clear head and one that asks for nothing. Read the hard one when you are fresh. Ten attentive minutes with Aristotle are worth more than an hour of him at midnight.
"""),
    ("Marking the page", """
Press and hold on any word, then drag to choose a passage. A small menu appears. Highlight keeps the passage. Note keeps it and gives you room to write beside it. Save quote sets it apart as something you might want to repeat to someone.

You can try it here. The sentence below is as good a place to begin as any.

> The margin is the only part of the book that is still being written.

# Mark less than you want to

A page with everything underlined is a page with nothing underlined. Read the whole section first, then go back and choose the one sentence that carried it. If you could keep only a single line from this chapter, which would it be?

# Argue

The most useful note is often a disagreement. Write no, or since when, or not in my experience. A few words are enough. Later you will be able to see not only what the author thought but what you thought, and whether you still do.

# Leave yourself a ribbon

The ribbon at the top of the page marks a place without marking a passage. Use it for a chart you will want again, or for the point where you fell asleep. If you follow a link or jump ahead through the contents, a button takes you back to where you were.
"""),
    ("Remembering", """
Most of what we read is gone within days. This is not a failing of yours; it is how memory works. What is met once is judged unimportant and quietly let go. What is met again, after a gap, is kept a little longer. Each return makes the next forgetting slower.

So the passages you mark come back. A day after you save one it will be waiting in your Notebook, under Revisit what you marked. If it still speaks to you and you know it well, say so, and it will wait longer before it returns: a few days, then weeks, then months. If it has faded, ask to see it soon.

# Try before you look

There is a trick that makes this work far better. Before you read the passage again, try to recall it. Say what the author argued, in your own words, however clumsily. The effort of reaching for a thing is what strengthens it, even when you miss.

# Close the book and explain it

When you finish a chapter, look up and tell an imaginary friend what it said. If you cannot, you have found the exact part you did not understand, which is a very good thing to have found.

# Write down one idea

At the end of each book you will be asked what you want to keep. One sentence is plenty. A shelf of finished books, each with a single honest sentence beside it, is a better education than a shelf of unmarked ones.
"""),
    ("Putting it to use", """
It is possible to read about courage for years without doing anything brave. Books make this easy, because agreeing with a sentence feels so much like living by it.

The remedy is small and slightly embarrassing. Each time a book moves you, write down one thing you will do about it, and make it so modest that you have no excuse. Not become a better listener, but in tomorrow's meeting, ask one question before giving my opinion.

These live in your Notebook under Actions. When you have tried one, tick it off and write a line about what happened. Sometimes the author was right. Sometimes the idea did not survive a Tuesday. Both are worth knowing, and only you can find out.

# Keep a journal, if it suits you

The journal is for thinking that does not belong to a particular page. It is private. It lives on your device with the rest of your library and is included in your backups. Nobody marks it.

# A word about time

Twenty minutes a day comes to more than a hundred and twenty hours a year. At an ordinary pace that is somewhere between fifteen and twenty-five books, depending on their length. You do not need to find the time all at once. You need a book that is easy to reach and a place you usually sit.

That is all there is to it. Choose a question, find a book that has thought about it longer than you have, and take a pencil.
"""),
]

CSS = """body { font-family: serif; line-height: 1.5; margin: 0 5%; }
h1 { font-size: 1.8em; font-weight: 600; margin: 2em 0 1.2em; line-height: 1.2; }
h2 { font-size: 1.15em; font-weight: 600; margin: 1.8em 0 0.4em; }
p { margin: 0; text-indent: 1.3em; }
h1 + p, h2 + p, blockquote + p { text-indent: 0; }
blockquote { margin: 1.4em 1.3em; font-style: italic; }
blockquote p { text-indent: 0; }
.title { text-align: center; margin-top: 30%; }
.title p { text-indent: 0; margin-top: 1em; }
"""


def page(title, body):
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" lang="en" xml:lang="en">
<head><meta charset="utf-8"/><title>{html.escape(title)}</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
<body>{body}</body>
</html>
"""


def chapter(title, text):
    parts = [f"<h1>{html.escape(title)}</h1>"]
    for block in text.strip().split("\n\n"):
        block = html.escape(block.strip(), quote=False).replace("'", "\u2019")
        if block.startswith("# "):
            parts.append(f"<h2>{block[2:]}</h2>")
        elif block.startswith("&gt; "):
            parts.append(f"<blockquote><p>{block[5:]}</p></blockquote>")
        else:
            parts.append(f"<p>{block}</p>")
    return page(title, "\n".join(parts))


def build():
    files = {"style.css": CSS}
    files["title.xhtml"] = page("The Reader’s Handbook", '<section class="title"><h1>The Reader’s Handbook</h1><p>A short guide to reading<br/>with a pencil in hand</p></section>')
    for n, (title, text) in enumerate(CHAPTERS, 1):
        files[f"chapter-{n}.xhtml"] = chapter(title, text)
    toc = "".join(f'<li><a href="chapter-{n}.xhtml">{html.escape(t)}</a></li>' for n, (t, _) in enumerate(CHAPTERS, 1))
    files["nav.xhtml"] = page("Contents", f'<nav epub:type="toc"><h1>Contents</h1><ol>{toc}</ol></nav>')
    names = ["title"] + [f"chapter-{n}" for n in range(1, len(CHAPTERS) + 1)]
    items = "".join(f'<item id="{n}" href="{n}.xhtml" media-type="application/xhtml+xml"/>' for n in names)
    spine = "".join(f'<itemref idref="{n}"/>' for n in names)
    files["book.opf"] = f"""<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id" xml:lang="en">
<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
<dc:identifier id="id">urn:marginalia:handbook</dc:identifier>
<dc:title>The Reader’s Handbook</dc:title><dc:creator>Marginalia</dc:creator><dc:language>en</dc:language>
<dc:subject>Conduct of life</dc:subject><dc:rights>CC0 1.0 Universal</dc:rights>
<meta property="dcterms:modified">2025-01-01T00:00:00Z</meta>
</metadata>
<manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="css" href="style.css" media-type="text/css"/>{items}</manifest>
<spine>{spine}</spine>
</package>
"""
    container = """<?xml version="1.0" encoding="utf-8"?>
<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles><rootfile full-path="OEBPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
"""
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(OUT, "w") as z:
        # The type must come first and uncompressed.
        z.writestr(zipfile.ZipInfo("mimetype", STAMP), "application/epub+zip")
        entries = {"META-INF/container.xml": container, **{f"OEBPS/{k}": v for k, v in files.items()}}
        for name, text in entries.items():
            info = zipfile.ZipInfo(name, STAMP)
            info.compress_type = zipfile.ZIP_DEFLATED
            z.writestr(info, text)
    print(f"{OUT.relative_to(ROOT)}: {OUT.stat().st_size} bytes, {len(CHAPTERS)} chapters")


if __name__ == "__main__":
    build()
