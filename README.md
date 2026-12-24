# Marginalia

A private library for iPhone and iPad, built around the books that have shaped how people think, with room in the margins for you.

Marginalia downloads free, legal books, keeps them on your device, and helps you do something with what you read: mark it, question it, remember it and try it out. There is no account, no subscription, no advertising and no tracking, and there never needs to be a server of its own.

## What it does

| | |
|---|---|
| **Home** | Continue reading, today's goal, a daily passage quoted from a real book, a book of the day and your reading paths |
| **Discover** | 118 hand-picked books in twelve subjects, each with a note on why it is worth your time, nine reading paths, six collections, and search across Project Gutenberg |
| **Library** | Everything you have added, with statuses, favourites, your own shelves, sorting, and import of your own EPUB and PDF files |
| **Reader** | Four page themes, nine typefaces, size, spacing, margins, pages or scrolling, highlights in four colours, notes, bookmarks, contents, search inside the book, time left and a focus mode |
| **Notebook** | Every passage, key idea, action and journal entry in one place, a gentle spaced review, and export to Markdown, CSV or JSON |
| **Insights** | Time, pages, subjects and rhythm over the week, month or year, without streaks to lose |
| **Settings** | Appearance, goal, reminder, Face ID lock, downloads, backup and restore, optional iCloud sync |

## Run it

You need a Mac with **Xcode 16 or later** and an iPhone, iPad or simulator on **iOS 18 or later**.

1. Open `Marginalia.xcodeproj`. Xcode fetches the one direct dependency, [Readium](https://github.com/readium/swift-toolkit), by itself.
2. Choose a simulator and press Run.

To put it on your own iPhone, or on the App Store, see [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md).

## Test it

```bash
swift test
```

runs the platform-independent core in seconds. Everything, including the interface tests that keep screenshots of each screen, runs in Xcode with ⌘U.

## Find your way around

```
Marginalia/
  App/         launch, navigation and shared services
  Core/        catalogue, search, statistics, review schedule, export (plain Foundation, fully tested)
  Models/      what is stored about you and your books
  Services/    downloads, import, backup, reminders, lock
  Design/      colour, type, motion, and the drawn cloth covers
  Features/    one folder per screen
  Resources/   catalogue, handbook, icons
Config/        bundle id, version, Info.plist, iCloud entitlements
scripts/       builds and checks the catalogue, handbook, icon and licences
docs/          architecture, catalogue and deployment
```

- [Architecture and design](docs/ARCHITECTURE.md)
- [The catalogue, its sources and their rights](docs/CATALOGUE.md)
- [Installing and publishing](docs/DEPLOYMENT.md)
