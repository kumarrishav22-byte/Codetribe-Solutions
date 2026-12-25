# Architecture

## Principles

- **The device is the source of truth.** Every feature except finding and downloading new books works offline.
- **Personal data and catalogue data never mix.** The catalogue is a read-only file. A book becomes personal only when you add it, and then keeps its own copy of the details, so a changed catalogue cannot damage your library.
- **No provider is essential.** Books come from interchangeable sources, files are ordinary EPUB and PDF, and backups are self-contained.

## Layers

| Concern | Where | Notes |
|---|---|---|
| Your data | `Models/LibraryModels.swift` | SwiftData. Every attribute has a default and every relationship is optional, as CloudKit requires, so one schema serves both modes |
| Catalogue | `Core/CatalogBook.swift`, `Resources/catalog.json` | Read-only and versioned with the app |
| Sources | `Services/CatalogService.swift` | Each online catalogue implements `RemoteCatalog`. Gutendex is asked first and Gutenberg's own OPDS feed is the fallback |
| Files | `FileStore` in `Models/Persistence.swift` | Books live in Application Support and are excluded from device backup when they can be downloaded again |
| Sync | `CloudSupport` | Off unless a container is configured *and* the reader turns it on |

`Core` imports only Foundation. It compiles on its own through `Package.swift`, so its tests run on any machine with Swift.

## Reading

`ReadingEngine` is what the reader interface talks to. `EPUBEngine` wraps Readium and `PDFEngine` wraps PDFKit, so the interface never knows the format. Positions are stored in the engine's own format, together with a plain fraction used for progress.

Reading time counts only while a book is open, the app is in front and pages have moved in the last five minutes. It is saved every ten seconds, so a crash costs almost nothing.

## Reliability

- Downloads use a background session. They continue when the app is suspended, resume after interruption, and try each address of each edition in turn.
- A downloaded or imported file is identified by its bytes, not its name, and is opened and measured before it joins the library. Protected files are refused with an explanation.
- If the database cannot be opened, it is set aside, never deleted, and the reader is told.
- Restoring a backup merges. It never removes or overwrites what is already there.

## Privacy

Nothing is collected. The app contacts only the book sources, and only when you search or download. The privacy manifest declares no tracking and no collected data. There are no credentials in the app, because nothing it uses needs any. Backups are not encrypted, which the app says before it makes one.

## Design

The signature is the **margin rule**, the vertical line a reader draws beside a passage. It marks quotations, notes and the current place throughout the app, and it is the icon.

- Paper `#F6F1E6` and midnight `#14161C`, with verdigris as the one accent
- New York for anything written by an author or by you, San Francisco for controls
- Covers are drawn, not downloaded: cloth and foil in the colours of their subject, with a stamped figure that differs for every title. Original artwork is optional
- Motion explains where things came from: covers grow into their pages, and a book opens from where you touched it. All of it gives way to Reduce Motion
- Charts use one hue, because each shows a single quantity. A table of sessions sits behind them

## Known limits

- Imported files do not sync through iCloud, only what you wrote about them. Use a backup that includes files to move them.
- Notes on a PDF passage that crosses a page break are attached to the first page.
- Scanned PDFs can be read and bookmarked, but text without a text layer cannot be highlighted or searched.
