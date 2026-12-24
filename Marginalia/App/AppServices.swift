import Observation
import SwiftData
import SwiftUI

enum AppTab: Hashable { case home, discover, library, notebook, search }

/// Anywhere the app can go.
enum Route: Hashable {
    case catalog(CatalogBook)
    case book(UUID)
    case subject(Subject)
    case path(String)
    case feature(String)
    case author(String)
    case authors
    case shelf(UUID)
    case insights
    case history
    case journal(UUID)
    case settings
}

struct ReadingRequest: Equatable {
    var bookID: UUID
    /// Opens at a particular passage instead of where reading stopped.
    var locator: String?
    /// Where the tapped cover sat on screen, so the book can open from there.
    var origin: CGRect?
}

@MainActor @Observable
final class Router {
    var tab: AppTab = .home
    var paths: [AppTab: [Route]] = [:]
    var reading: ReadingRequest?
    var message: String?
    var searchText = ""

    func path(for tab: AppTab) -> Binding<[Route]> {
        Binding { self.paths[tab] ?? [] } set: { self.paths[tab] = $0 }
    }

    func push(_ route: Route) { paths[tab, default: []].append(route) }

    func show(_ route: Route, in tab: AppTab) {
        self.tab = tab
        paths[tab] = [route]
    }

    func read(_ book: Book, at locator: String? = nil, from origin: CGRect? = nil) {
        guard book.isDownloaded else {
            message = book.source == .imported
                ? "“\(book.title)” isn’t stored on this device. Import the file again to keep reading; your notes are safe."
                : "Download “\(book.title)” first, then it will open offline."
            return
        }
        Haptics.tap()
        reading = ReadingRequest(bookID: book.id, locator: locator, origin: origin)
    }
}

/// Builds the app's long-lived objects once and hands them to the interface.
@MainActor
final class AppServices {
    let persistence: Persistence
    let preferences: Preferences
    let catalog: CatalogService
    let library: LibraryService
    let importer: BookImporter
    let downloads: DownloadService
    let covers = CoverImages()
    let router = Router()
    let lock: AppLock

    static let shared = AppServices()

    private init() {
        // UI tests start from a clean slate without touching a real library.
        let isTesting = ProcessInfo.processInfo.arguments.contains("-ui-testing")
        persistence = Persistence.open(inMemory: isTesting)
        if isTesting { UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "") }
        preferences = Preferences()
        catalog = CatalogService()
        library = LibraryService(context: persistence.container.mainContext)
        importer = BookImporter(library: library)
        downloads = DownloadService(library: library, importer: importer, catalog: catalog, preferences: preferences)
        lock = AppLock(isEnabled: preferences.appLock)
        router.message = persistence.problem
        downloads.reconnect()
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == DownloadService.sessionID else { return completionHandler() }
        AppServices.shared.downloads.backgroundCompletion = completionHandler
        AppServices.shared.downloads.reconnect()
    }
}
