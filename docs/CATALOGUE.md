# The catalogue

## Sources and rights

| Source | Terms |
|---|---|
| [Project Gutenberg](https://www.gutenberg.org) | Texts in the public domain in the United States, distributed under the Project Gutenberg License |
| [Standard Ebooks](https://standardebooks.org) | Public-domain texts with careful typesetting, whose editorial work is dedicated to the public domain (CC0) |
| The Reader's Handbook | Written for this app, CC0 |

Every book page in the app names its source, links to it and states the rights. Nothing is taken from paid services, and files with copy protection are refused.

**Outside the United States.** Public-domain status here follows US law. Many countries count from the author's death instead: 60 years in India, 70 in the EU and UK. The app shows a caution on books whose author died within the last 70 years. It cannot know about translators, whose dates may be later, so check before publishing the app in other countries.

## Changing it

The books, notes, paths and daily passages are in `scripts/catalog/books.py` and `scripts/catalog/paths.py`. After editing:

```bash
curl -LO https://www.gutenberg.org/cache/epub/feeds/pg_catalog.csv.gz
```

```bash
python3 scripts/catalog/build.py pg_catalog.csv.gz
```

```bash
python3 scripts/catalog/verify.py
```

The first script refuses any book whose id, title, author or translator disagrees with Gutenberg's own catalogue. The second checks each daily passage word for word against its book, and confirms that every Standard Ebooks edition offers the file the app will ask for.

`scripts/build_handbook.py` rebuilds the handbook.
