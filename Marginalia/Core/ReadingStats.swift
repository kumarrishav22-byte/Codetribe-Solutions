import Foundation

/// One stretch of reading, reduced to what the statistics need.
struct SessionSample: Hashable, Sendable {
    var start: Date
    var seconds: Double
    var pages: Double
    var bookID: UUID?
    var bookTitle: String
    var subject: Subject
}

enum GoalUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case minutes, pages
    var id: String { rawValue }
    var title: String { self == .minutes ? "Minutes" : "Pages" }
}

struct DayTotal: Hashable, Identifiable, Sendable {
    var day: Date
    var minutes: Double
    var pages: Double
    var id: Date { day }

    func amount(_ unit: GoalUnit) -> Double { unit == .minutes ? minutes : pages }
}

struct SubjectTotal: Hashable, Identifiable, Sendable {
    var subject: Subject
    var minutes: Double
    var id: Subject { subject }
}

struct ReadingStats: Sendable {
    let samples: [SessionSample]
    let calendar: Calendar
    private let byDay: [Date: DayTotal]

    init(_ samples: [SessionSample], calendar: Calendar = .current) {
        self.samples = samples
        self.calendar = calendar
        var days: [Date: DayTotal] = [:]
        for s in samples {
            let day = calendar.startOfDay(for: s.start)
            days[day, default: DayTotal(day: day, minutes: 0, pages: 0)].minutes += s.seconds / 60
            days[day]?.pages += s.pages
        }
        byDay = days
    }

    var totalMinutes: Double { samples.reduce(0) { $0 + $1.seconds } / 60 }
    var totalPages: Int { Int(samples.reduce(0) { $0 + $1.pages }.rounded()) }

    func total(on date: Date) -> DayTotal {
        let day = calendar.startOfDay(for: date)
        return byDay[day] ?? DayTotal(day: day, minutes: 0, pages: 0)
    }

    /// `count` consecutive days ending with `date`, including empty ones.
    func days(_ count: Int, endingOn date: Date) -> [DayTotal] {
        let end = calendar.startOfDay(for: date)
        return (0 ..< count).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: end) }.map(total(on:))
    }

    /// `count` consecutive months ending with the month of `date`. `day` is the first of each month.
    func months(_ count: Int, endingOn date: Date) -> [DayTotal] {
        guard let current = calendar.dateInterval(of: .month, for: date)?.start else { return [] }
        return (0 ..< count).reversed().compactMap { calendar.date(byAdding: .month, value: -$0, to: current) }.map { start in
            byDay.values
                .filter { calendar.isDate($0.day, equalTo: start, toGranularity: .month) }
                .reduce(into: DayTotal(day: start, minutes: 0, pages: 0)) { $0.minutes += $1.minutes; $0.pages += $1.pages }
        }
    }

    /// Share of the last `window` days with any reading. Gentler than a streak: one missed
    /// day costs one day, and nothing is ever "lost".
    func daysRead(inLast window: Int, endingOn date: Date) -> Int {
        days(window, endingOn: date).filter { $0.minutes >= 1 }.count
    }

    var subjects: [SubjectTotal] {
        var minutes: [Subject: Double] = [:]
        for sample in samples { minutes[sample.subject, default: 0] += sample.seconds / 60 }
        let totals = minutes.filter { $0.value > 0 }.map { SubjectTotal(subject: $0.key, minutes: $0.value) }
        return totals.sorted { a, b in
            a.minutes == b.minutes ? a.subject.rawValue < b.subject.rawValue : a.minutes > b.minutes
        }
    }

    /// The hour of day that has seen the most reading, once there is enough to say so.
    var favouriteHour: Int? {
        guard totalMinutes >= 60 else { return nil }
        return Dictionary(grouping: samples) { calendar.component(.hour, from: $0.start) }
            .mapValues { $0.reduce(0) { $0 + $1.seconds } }
            .max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key
    }

    /// Pages per minute, measured from real sessions when there are enough of them.
    var pagesPerMinute: Double {
        let useful = samples.filter { $0.pages > 0 && $0.seconds >= 60 }
        let minutes = useful.reduce(0) { $0 + $1.seconds } / 60
        guard minutes >= 20 else { return Pace.defaultPagesPerMinute }
        let measured = useful.reduce(0) { $0 + $1.pages } / minutes
        return min(max(measured, 0.25), 3)
    }
}

enum Pace {
    static let wordsPerPage = 275.0
    /// 238 words per minute is the average for silent reading of English prose (Brysbaert, 2019).
    static let wordsPerMinute = 238.0
    static var defaultPagesPerMinute: Double { wordsPerMinute / wordsPerPage }

    static func pages(words: Int) -> Int { max(1, Int((Double(words) / wordsPerPage).rounded(.up))) }

    static func describe(minutes: Double) -> String {
        let m = Int(minutes.rounded())
        if m < 1 { return "Less than a minute" }
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) hr" : "\(m / 60) hr \(m % 60) min"
    }
}

enum WordCounter {
    /// Counts the words of an XHTML chapter without building a document tree.
    static func count(html: String) -> Int {
        var count = 0
        var inTag = false, inWord = false
        var skipping: String?
        var tag = ""
        for scalar in html.unicodeScalars {
            if inTag {
                if scalar == ">" {
                    inTag = false
                    let name = tag.lowercased()
                    if let end = skipping {
                        if name.hasPrefix("/" + end) { skipping = nil }
                    } else if let start = ["head", "script", "style"].first(where: { name == $0 || name.hasPrefix($0 + " ") }), !name.hasSuffix("/") {
                        skipping = start
                    }
                    // Inline tags such as <em> do not split a word; block tags do.
                    if ["p", "/p", "br", "div", "/div", "li", "/li", "h", "/h", "td", "/td"].contains(where: { name.hasPrefix($0) }) { inWord = false }
                } else if tag.unicodeScalars.count < 24 { tag.unicodeScalars.append(scalar) }
            } else if scalar == "<" {
                inTag = true; tag = ""
            } else if skipping == nil {
                if CharacterSet.alphanumerics.contains(scalar) {
                    if !inWord { count += 1; inWord = true }
                } else if scalar.properties.isWhitespace || scalar == "\u{2014}" {
                    inWord = false
                }
            }
        }
        return count
    }
}
