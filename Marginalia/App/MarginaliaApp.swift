import SwiftData
import SwiftUI

@main
struct MarginaliaApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let services = AppServices.shared

    init() {
        // Large titles in the same serif as every other heading.
        let base = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .largeTitle)
        let bold = base.withDesign(.serif)?.withSymbolicTraits(.traitBold) ?? base
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFont(descriptor: bold, size: 0), .foregroundColor: UIColor(Palette.ink)]
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(services.preferences)
                .environment(services.catalog)
                .environment(services.library)
                .environment(services.importer)
                .environment(services.downloads)
                .environment(services.covers)
                .environment(services.router)
                .environment(services.lock)
                .modelContainer(services.persistence.container)
        }
    }
}

struct RootView: View {
    @Environment(Preferences.self) private var preferences
    @Environment(Router.self) private var router
    @Environment(AppLock.self) private var lock
    @Environment(BookImporter.self) private var importer
    @Environment(LibraryService.self) private var library
    @Environment(\.scenePhase) private var phase

    var body: some View {
        @Bindable var router = router
        ZStack {
            Palette.paper.ignoresSafeArea()
            if preferences.hasOnboarded {
                MainTabs().transition(.opacity)
            } else {
                OnboardingView().transition(.opacity)
            }
            if let request = router.reading, let book = library.book(id: request.bookID) {
                ReaderStage(book: book, request: request).id(request.bookID).zIndex(5)
            }
            if preferences.appLock, lock.isLocked || phase != .active { LockedView().zIndex(10).transition(.opacity) }
        }
        .animation(Motion.settle, value: preferences.hasOnboarded)
        .preferredColorScheme(preferences.appearance.scheme)
        .task { await importer.installHandbook() }
        .onOpenURL { url in Task { await open(url) } }
        .onChange(of: phase) { _, now in if now == .background, preferences.appLock { lock.lock() } }
        .alert("Marginalia", isPresented: Binding { router.message != nil } set: { if !$0 { router.message = nil } }) {
            Button("OK") { router.message = nil }
        } message: { Text(router.message ?? "") }
    }

    /// A book shared from Files, Mail or another app.
    private func open(_ url: URL) async {
        do {
            let book = try await importer.importFile(at: url)
            preferences.hasOnboarded = true
            router.show(.book(book.id), in: .library)
        } catch { router.message = error.localizedDescription }
    }
}

struct LockedView: View {
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: Space.l) {
            Image(systemName: "book.closed").font(.system(size: 44, weight: .light)).foregroundStyle(Palette.accent)
            Text("Marginalia is locked").font(.literary(.title2, .semibold))
            Button("Unlock") { Task { await lock.unlock() } }.buttonStyle(FilledButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .paper()
        .task(id: phase) { if phase == .active { await lock.unlock() } }
    }
}

struct MainTabs: View {
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Home", systemImage: "books.vertical", value: AppTab.home) { Stack(tab: .home) { HomeView() } }
            Tab("Discover", systemImage: "safari", value: AppTab.discover) { Stack(tab: .discover) { DiscoverView() } }
            Tab("Library", systemImage: "square.stack", value: AppTab.library) { Stack(tab: .library) { LibraryView() } }
            Tab("Notebook", systemImage: "pencil.and.scribble", value: AppTab.notebook) { Stack(tab: .notebook) { NotebookView() } }
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) { Stack(tab: .search) { SearchView() } }
        }
        .tint(Palette.accent)
        .sensoryFeedback(.selection, trigger: router.tab)
    }
}

/// One navigation stack per tab, sharing a namespace so covers can grow into their detail pages.
private struct Stack<Root: View>: View {
    let tab: AppTab
    @ViewBuilder let root: Root
    @Environment(Router.self) private var router
    @Namespace private var covers

    var body: some View {
        NavigationStack(path: router.path(for: tab)) {
            root.navigationDestination(for: Route.self) { Destination(route: $0) }
        }
        .environment(\.coverSpace, covers)
    }
}

private struct Destination: View {
    let route: Route
    @Environment(\.coverSpace) private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch route {
        case let .catalog(item): zoom(item.id) { BookDetailView(catalog: item) }
        case let .book(id): zoom(id.uuidString) { BookDetailView(bookID: id) }
        case let .subject(subject): SubjectView(subject: subject)
        case let .path(id): PathView(id: id)
        case let .feature(id): FeatureView(id: id)
        case let .author(name): AuthorView(name: name)
        case .authors: AuthorsView()
        case let .shelf(id): ShelfView(id: id)
        case .insights: InsightsView()
        case .history: HistoryView()
        case let .journal(id): JournalEditor(id: id)
        case .settings: SettingsView()
        }
    }

    @ViewBuilder private func zoom(_ id: String, @ViewBuilder _ content: () -> some View) -> some View {
        if let space, !reduceMotion { content().navigationTransition(.zoom(sourceID: id, in: space)) } else { content() }
    }
}

extension EnvironmentValues {
    @Entry var coverSpace: Namespace.ID?
}

extension View {
    /// Marks a cover as the place its detail page grows from.
    func coverSource(_ id: String) -> some View { modifier(CoverSource(id: id)) }
}

private struct CoverSource: ViewModifier {
    let id: String
    @Environment(\.coverSpace) private var space
    func body(content: Content) -> some View {
        if let space { content.matchedTransitionSource(id: id, in: space) } else { content }
    }
}
