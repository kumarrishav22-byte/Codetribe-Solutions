import Foundation
import SwiftData

enum FileStore {
    /// Application Support is private to the app and included in device backups. Downloaded books are
    /// marked to be left out, because they can be fetched again.
    static let root: URL = make(URL.applicationSupportDirectory.appending(path: "Marginalia", directoryHint: .isDirectory))
    static let books: URL = make(root.appending(path: "Books", directoryHint: .isDirectory))
    static let database: URL = make(root.appending(path: "Database", directoryHint: .isDirectory))
    /// Caches may be emptied by iOS at any time; everything here can be fetched again.
    static let catalogCache: URL = make(URL.cachesDirectory.appending(path: "Catalogue", directoryHint: .isDirectory))
    static let coverCache: URL = make(URL.cachesDirectory.appending(path: "Covers", directoryHint: .isDirectory))

    private static func make(_ url: URL) -> URL {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func size(of folder: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey]
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in files {
            total += Int64((try? file.resourceValues(forKeys: Set(keys)))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }

    static func empty(_ folder: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files { try? FileManager.default.removeItem(at: file) }
    }
}

/// iCloud needs an entitlement that only paid developer accounts can sign, so the container
/// identifier arrives from Config/App.xcconfig. When it is empty the app is purely local.
enum CloudSupport {
    static let enabledKey = "cloudSyncEnabled"
    static var container: String? {
        let value = Bundle.main.object(forInfoDictionaryKey: "MarginaliaCloudContainer") as? String
        return value?.isEmpty == false ? value : nil
    }
    static var isAvailable: Bool { container != nil }
    static var isEnabled: Bool { isAvailable && UserDefaults.standard.bool(forKey: enabledKey) }
}

@MainActor
struct Persistence {
    let container: ModelContainer
    /// Set when the library could not be opened as it was.
    let problem: String?

    static let models: [any PersistentModel.Type] = [
        Book.self, Annotation.self, Takeaway.self, ActionPoint.self, JournalEntry.self, ReadingSession.self, Shelf.self,
    ]

    static func open(inMemory: Bool = false) -> Persistence {
        let schema = Schema(models)
        if inMemory {
            let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            return Persistence(container: try! ModelContainer(for: schema, configurations: [configuration]), problem: nil)
        }
        let url = FileStore.database.appending(path: "Library.store")
        func load(cloud: Bool) throws -> ModelContainer {
            let database: ModelConfiguration.CloudKitDatabase = if cloud, let id = CloudSupport.container { .private(id) } else { .none }
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: database)])
        }
        if CloudSupport.isEnabled, let container = try? load(cloud: true) { return Persistence(container: container, problem: nil) }
        do {
            let container = try load(cloud: false)
            return Persistence(container: container, problem: CloudSupport.isEnabled ? "iCloud could not be reached, so changes are being kept on this device for now." : nil)
        } catch {
            // Never delete a damaged library. Set it aside, where it can still be recovered.
            let stamp = Int(Date.now.timeIntervalSince1970)
            for suffix in ["", "-wal", "-shm"] {
                let file = URL(fileURLWithPath: url.path + suffix)
                try? FileManager.default.moveItem(at: file, to: FileStore.database.appending(path: "Damaged-\(stamp).store\(suffix)"))
            }
            let message = "Your library could not be opened, so a new one was started. The old one was set aside, not deleted. If you have a backup, restore it in Settings."
            if let fresh = try? load(cloud: false) { return Persistence(container: fresh, problem: message) }
            let temporary = open(inMemory: true)
            return Persistence(container: temporary.container, problem: "This device has no room to store your library. Free some space and reopen Marginalia; changes made now will not be kept.")
        }
    }
}
