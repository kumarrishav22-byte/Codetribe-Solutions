import Foundation

/// Plain values for export, detached from the database.
struct ExportedBook: Codable, Hashable, Sendable {
    struct Passage: Codable, Hashable, Sendable {
        var kind: String
        var text: String
        var note: String
        var chapter: String?
        var created: Date
    }

    struct Action: Codable, Hashable, Sendable {
        var text: String
        var done: Bool
    }

    var title: String
    var author: String
    var subject: String
    var passages: [Passage] = []
    var takeaways: [String] = []
    var actions: [Action] = []
    var reflections: [Reflection] = []

    struct Reflection: Codable, Hashable, Sendable {
        var title: String
        var body: String
        var created: Date
    }

    var isEmpty: Bool { passages.isEmpty && takeaways.isEmpty && actions.isEmpty && reflections.isEmpty }
}

enum NotesExport {
    enum Format: String, CaseIterable, Identifiable, Sendable {
        case markdown, csv, json
        var id: String { rawValue }
        var title: String { switch self { case .markdown: "Markdown"; case .csv: "Spreadsheet (CSV)"; case .json: "JSON" } }
        var fileExtension: String { switch self { case .markdown: "md"; case .csv: "csv"; case .json: "json" } }
    }

    static func render(_ books: [ExportedBook], as format: Format, exportedOn date: Date) throws -> Data {
        switch format {
        case .markdown: return Data(markdown(books, exportedOn: date).utf8)
        case .csv: return Data(csv(books).utf8)
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            encoder.dateEncodingStrategy = .iso8601
            return try encoder.encode(books)
        }
    }

    static func markdown(_ books: [ExportedBook], exportedOn date: Date) -> String {
        var out = "# Marginalia\n\nExported \(day(date))\n"
        for book in books where !book.isEmpty {
            out += "\n## \(book.title)\n\n\(book.author) · \(book.subject)\n"
            if !book.takeaways.isEmpty {
                out += "\n### Key takeaways\n\n" + book.takeaways.map { "- \($0)\n" }.joined()
            }
            if !book.actions.isEmpty {
                out += "\n### Putting it into practice\n\n" + book.actions.map { "- [\($0.done ? "x" : " ")] \($0.text)\n" }.joined()
            }
            if !book.passages.isEmpty {
                out += "\n### Passages\n"
                for p in book.passages {
                    if !p.text.isEmpty {
                        out += "\n" + p.text.split(separator: "\n", omittingEmptySubsequences: false).map { "> \($0)" }.joined(separator: "\n") + "\n"
                    }
                    if !p.note.isEmpty { out += "\n\(p.note)\n" }
                    out += "\n*\([p.kind, p.chapter, day(p.created)].compactMap { $0 }.joined(separator: " · "))*\n"
                }
            }
            if !book.reflections.isEmpty {
                out += "\n### Reflections\n"
                for r in book.reflections { out += "\n#### \(r.title.isEmpty ? day(r.created) : r.title)\n\n\(r.body)\n" }
            }
        }
        return out
    }

    static func csv(_ books: [ExportedBook]) -> String {
        var rows = [["Book", "Author", "Subject", "Kind", "Text", "Note", "Chapter", "Date"]]
        for b in books {
            for p in b.passages { rows.append([b.title, b.author, b.subject, p.kind, p.text, p.note, p.chapter ?? "", day(p.created)]) }
            for t in b.takeaways { rows.append([b.title, b.author, b.subject, "Takeaway", t, "", "", ""]) }
            for a in b.actions { rows.append([b.title, b.author, b.subject, "Action", a.text, a.done ? "Done" : "Open", "", ""]) }
            for r in b.reflections { rows.append([b.title, b.author, b.subject, "Reflection", r.body, r.title, "", day(r.created)]) }
        }
        return rows.map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    private static func field(_ raw: String) -> String {
        // A leading formula character would be executed by spreadsheet apps.
        var value = raw
        if let first = value.first, "=+-@\t".contains(first) { value = "'" + value }
        guard value.contains(where: { ",\"\n\r".contains($0) || $0 == "\r\n" }) else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "d MMMM yyyy"
        return f.string(from: date)
    }
}
