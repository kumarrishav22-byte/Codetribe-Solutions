import Foundation

/// The shelves of the library. Raw values are persisted, so they must never change.
enum Subject: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case psychology, business, growth, finance, communication, philosophy
    case wisdom, science, history, biography, strategy, literature

    var id: String { rawValue }

    var title: String {
        switch self {
        case .psychology: "Psychology"
        case .business: "Business"
        case .growth: "Self-mastery"
        case .finance: "Money"
        case .communication: "Communication"
        case .philosophy: "Philosophy"
        case .wisdom: "Eastern wisdom"
        case .science: "Science"
        case .history: "History"
        case .biography: "Lives"
        case .strategy: "Strategy"
        case .literature: "Literature"
        }
    }

    var blurb: String {
        switch self {
        case .psychology: "How minds work, alone and in crowds"
        case .business: "Building, selling and leading"
        case .growth: "Discipline, habit, focus and resilience"
        case .finance: "Wealth, markets and economic life"
        case .communication: "Speaking, writing and persuading well"
        case .philosophy: "Reason, ethics and how to live"
        case .wisdom: "Taoist, Buddhist, Hindu and Confucian classics"
        case .science: "Method, mathematics, evolution and the cosmos"
        case .history: "How the world came to be this way"
        case .biography: "Extraordinary people in their own words"
        case .strategy: "Power, conflict and decisions under pressure"
        case .literature: "Novels and plays that explain people"
        }
    }

    var symbol: String {
        switch self {
        case .psychology: "brain.head.profile"
        case .business: "building.columns"
        case .growth: "mountain.2"
        case .finance: "chart.line.uptrend.xyaxis"
        case .communication: "quote.bubble"
        case .philosophy: "lightbulb"
        case .wisdom: "leaf"
        case .science: "atom"
        case .history: "globe.europe.africa"
        case .biography: "person.crop.rectangle"
        case .strategy: "flag.checkered"
        case .literature: "theatermasks"
        }
    }

    /// Finer topics, used for search and for filtering within a shelf.
    var topics: [String] {
        switch self {
        case .psychology: ["Human nature", "Cognitive bias", "Emotion", "Crowds", "Decision-making", "Habit"]
        case .business: ["Entrepreneurship", "Management", "Leadership", "Marketing", "Sales"]
        case .growth: ["Discipline", "Habit", "Confidence", "Resilience", "Focus", "Time"]
        case .finance: ["Personal finance", "Investing", "Economics", "Markets", "Independence"]
        case .communication: ["Public speaking", "Persuasion", "Storytelling", "Writing", "Relationships"]
        case .philosophy: ["Stoicism", "Ethics", "Logic", "Critical thinking", "First principles"]
        case .wisdom: ["Taoism", "Buddhism", "Hinduism", "Confucianism"]
        case .science: ["Scientific thinking", "Evolution", "Astronomy", "Mathematics", "Computing"]
        case .history: ["Ancient world", "World history"]
        case .biography: ["Founders", "Scientists", "Inventors", "Leaders", "Thinkers"]
        case .strategy: ["Negotiation", "Power", "War", "Statecraft"]
        case .literature: ["Human nature", "Relationships", "Morality"]
        }
    }

    /// Best guess for a title that arrives with library-catalogue subject headings only.
    static func infer(from headings: [String]) -> Subject {
        let text = headings.joined(separator: " ").lowercased()
        // Ordered: more specific headings win over broad ones such as "history" or "fiction".
        let rules: [(Subject, [String])] = [
            (.wisdom, ["buddh", "tao", "confuc", "hindu", "vedant", "upanishad", "bhagavad"]),
            (.psychology, ["psycholog", "psychoanaly", "emotion", "dream"]),
            (.finance, ["economic", "finance", "money", "wealth", "banks", "stock", "investment"]),
            (.business, ["business", "management", "advertis", "sales", "industr", "commerce"]),
            (.communication, ["public speaking", "oratory", "rhetoric", "english language", "authorship", "conversation", "elocution"]),
            (.growth, ["conduct of life", "success", "self-culture", "self-control", "habit", "character"]),
            (.strategy, ["military", "strategy", "political science", "war"]),
            (.literature, ["fiction", "drama", "poetry", "novel", "short stor"]),
            (.biography, ["biograph", "autobiograph", "diaries", "correspondence"]),
            (.philosophy, ["philosoph", "ethics", "logic", "stoic", "metaphysic"]),
            (.science, ["science", "physic", "mathemat", "astronom", "evolution", "biology", "chemistry", "geometry", "technology"]),
            (.history, ["history", "civilization", "travel"]),
        ]
        return rules.first { rule in rule.1.contains { text.contains($0) } }?.0 ?? .literature
    }
}
