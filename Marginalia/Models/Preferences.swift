import Foundation
import Observation
import SwiftUI

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

enum CoverStyle: String, CaseIterable, Identifiable {
    case cloth, original
    var id: String { rawValue }
    var title: String { self == .cloth ? "Cloth bindings" : "Original artwork" }
}

enum ReadingTheme: String, CaseIterable, Identifiable, Codable {
    case paper, sepia, dusk, night
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var page: UInt32 { switch self { case .paper: 0xFBF9F4; case .sepia: 0xF1E4CB; case .dusk: 0x24272F; case .night: 0x000000 } }
    var text: UInt32 { switch self { case .paper: 0x1F2127; case .sepia: 0x43331F; case .dusk: 0xD9D5CB; case .night: 0xB9B5AC } }
    var isDark: Bool { self == .dusk || self == .night }
}

enum ReadingFont: String, CaseIterable, Identifiable, Codable {
    case original, iowan, georgia, palatino, charter, athelas, avenir, seravek, openDyslexic
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: "Original"
        case .openDyslexic: "OpenDyslexic"
        default: family ?? ""
        }
    }
    /// Nil keeps the typeface chosen by the publisher.
    var family: String? {
        switch self {
        case .original: nil
        case .iowan: "Iowan Old Style"
        case .georgia: "Georgia"
        case .palatino: "Palatino"
        case .charter: "Charter"
        case .athelas: "Athelas"
        case .avenir: "Avenir Next"
        case .seravek: "Seravek"
        case .openDyslexic: "OpenDyslexic"
        }
    }
    func preview(size: CGFloat) -> Font {
        guard let family, self != .openDyslexic else { return .system(size: size, design: self == .openDyslexic ? .rounded : .serif) }
        return Font(UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: family]), size: size))
    }
}

enum PageFlow: String, CaseIterable, Identifiable, Codable {
    case pages, scroll
    var id: String { rawValue }
    var title: String { self == .pages ? "Turn pages" : "Scroll" }
}

struct ReadingStyle: Codable, Equatable {
    var theme: ReadingTheme = .paper
    var font: ReadingFont = .iowan
    var size: Double = 1.0
    var lineHeight: Double = 1.5
    var margins: Double = 1.0
    var justified = false
    var bold = false
    var flow: PageFlow = .pages
    /// Hides even the footer, leaving nothing but the text.
    var focus = false
}

/// Small settings, kept in UserDefaults and mirrored to iCloud when sync is on.
@MainActor @Observable
final class Preferences {
    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored private var isLoading = true

    var hasOnboarded = false { didSet { save(hasOnboarded, "hasOnboarded") } }
    var name = "" { didSet { save(name, "name") } }
    var interests: Set<Subject> = [] { didSet { save(interests.map(\.rawValue).sorted(), "interests") } }
    var goalUnit: GoalUnit = .minutes { didSet { save(goalUnit.rawValue, "goalUnit") } }
    var goalAmount = 20 { didSet { save(goalAmount, "goalAmount") } }
    var appearance: AppearanceMode = .system { didSet { save(appearance.rawValue, "appearance") } }
    var coverStyle: CoverStyle = .cloth { didSet { save(coverStyle.rawValue, "coverStyle") } }
    var style = ReadingStyle() { didSet { save(try? JSONEncoder().encode(style), "readingStyle") } }
    var highlightColour: HighlightColour = .straw { didSet { save(highlightColour.rawValue, "highlightColour") } }
    var keepsScreenAwake = true { didSet { save(keepsScreenAwake, "keepsScreenAwake") } }
    var downloadsOnCellular = true { didSet { save(downloadsOnCellular, "downloadsOnCellular") } }
    var searchesOnline = true { didSet { save(searchesOnline, "searchesOnline") } }

    // These describe this device, so they never sync.
    var dailyReminder = false { didSet { save(dailyReminder, "dailyReminder", syncs: false) } }
    var reminderMinute = 20 * 60 + 30 { didSet { save(reminderMinute, "reminderMinute", syncs: false) } }
    var weeklyReview = false { didSet { save(weeklyReview, "weeklyReview", syncs: false) } }
    var appLock = false { didSet { save(appLock, "appLock", syncs: false) } }

    init(store: UserDefaults = .standard) {
        self.store = store
        load()
        guard CloudSupport.isEnabled else { return }
        _ = NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pullFromCloud() }
        }
        pullFromCloud()
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        hasOnboarded = store.bool(forKey: "hasOnboarded")
        name = store.string(forKey: "name") ?? ""
        interests = Set((store.stringArray(forKey: "interests") ?? []).compactMap(Subject.init(rawValue:)))
        goalUnit = value("goalUnit") ?? .minutes
        goalAmount = store.object(forKey: "goalAmount") as? Int ?? 20
        appearance = value("appearance") ?? .system
        coverStyle = value("coverStyle") ?? .cloth
        style = store.data(forKey: "readingStyle").flatMap { try? JSONDecoder().decode(ReadingStyle.self, from: $0) } ?? ReadingStyle()
        highlightColour = value("highlightColour") ?? .straw
        keepsScreenAwake = store.object(forKey: "keepsScreenAwake") as? Bool ?? true
        downloadsOnCellular = store.object(forKey: "downloadsOnCellular") as? Bool ?? true
        searchesOnline = store.object(forKey: "searchesOnline") as? Bool ?? true
        dailyReminder = store.bool(forKey: "dailyReminder")
        reminderMinute = store.object(forKey: "reminderMinute") as? Int ?? 20 * 60 + 30
        weeklyReview = store.bool(forKey: "weeklyReview")
        appLock = store.bool(forKey: "appLock")
    }

    private func value<T: RawRepresentable>(_ key: String) -> T? where T.RawValue == String {
        store.string(forKey: key).flatMap(T.init(rawValue:))
    }

    private func save(_ value: Any?, _ key: String, syncs: Bool = true) {
        guard !isLoading else { return }
        store.set(value, forKey: key)
        if syncs, CloudSupport.isEnabled { NSUbiquitousKeyValueStore.default.set(value, forKey: key) }
    }

    private static let synced = ["hasOnboarded", "name", "interests", "goalUnit", "goalAmount", "appearance", "coverStyle", "readingStyle", "highlightColour", "keepsScreenAwake", "downloadsOnCellular", "searchesOnline"]

    private func pullFromCloud() {
        let cloud = NSUbiquitousKeyValueStore.default
        cloud.synchronize()
        for key in Self.synced { if let value = cloud.object(forKey: key) { store.set(value, forKey: key) } }
        load()
    }

    // MARK: Backup

    func snapshot() -> [String: Data] {
        var out: [String: Data] = [:]
        for key in Self.synced {
            if let value = store.object(forKey: key), let data = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0) { out[key] = data }
        }
        return out
    }

    func restore(_ snapshot: [String: Data]) {
        for key in Self.synced {
            if let data = snapshot[key], let value = try? PropertyListSerialization.propertyList(from: data, format: nil) { store.set(value, forKey: key) }
        }
        load()
    }

    var goalText: String { goalUnit == .minutes ? "\(goalAmount) minutes" : "\(goalAmount) pages" }
}
