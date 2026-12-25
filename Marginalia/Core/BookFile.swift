import Foundation

enum BookFormat: String, Codable, Sendable {
    case epub, pdf
    var title: String { rawValue.uppercased() }

    /// Identifies a file by its first bytes; extensions and server headers are not trusted.
    static func detect(header: Data) -> BookFormat? {
        let bytes = [UInt8](header.prefix(1024))
        if bytes.starts(with: [0x50, 0x4B, 0x03, 0x04]) { return .epub }
        // The PDF specification lets the marker appear anywhere in the first kilobyte.
        if Data(bytes).range(of: Data("%PDF-".utf8)) != nil { return .pdf }
        return nil
    }

    static func detect(fileAt url: URL) -> BookFormat? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 1024)).flatMap(detect(header:))
    }
}

enum FileNaming {
    /// A safe, readable name for a file offered to the user.
    static func safe(_ title: String, fallback: String = "Marginalia") -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_'"))
        let cleaned = String(title.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })
            .split(separator: " ").joined(separator: " ")
        return cleaned.isEmpty ? fallback : String(cleaned.prefix(80))
    }
}
