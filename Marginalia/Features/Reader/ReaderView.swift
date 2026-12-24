import SwiftData
import SwiftUI

private enum ReaderSheet: Identifiable {
    case contents, appearance, search, reflect, finished
    case mark(Annotation)
    var id: String {
        switch self {
        case .contents: "contents"
        case .appearance: "appearance"
        case .search: "search"
        case .reflect: "reflect"
        case .finished: "finished"
        case let .mark(a): a.id.uuidString
        }
    }
}

struct ReaderView: View {
    @Bindable var book: Book
    let startAt: String?
    let close: () -> Void

    @Environment(Preferences.self) private var preferences
    @Environment(LibraryService.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var phase
    @Query private var sessions: [ReadingSession]

    @State private var engine: ReadingEngine?
    @State private var clock: ReadingClock?
    @State private var showsControls = true
    @State private var sheet: ReaderSheet?
    @State private var scrub: Double?
    /// Where the reader was before jumping elsewhere, for the way back.
    @State private var wayBack: String?
    @State private var freshHighlight: Annotation?
    @State private var pace = Pace.defaultPagesPerMinute
    @State private var wasFinished = false

    private var style: ReadingStyle { preferences.style }
    private var ink: Color { Color(hex: style.theme.text) }
    private var page: Color { Color(hex: style.theme.page) }
    private var bookmarks: [Annotation] { (book.annotations ?? []).filter { $0.kind == .bookmark } }
    private var bookmarkHere: Annotation? {
        guard let engine else { return nil }
        return bookmarks.first { abs($0.progress - engine.position.progress) < 0.0005 && $0.chapter == engine.position.chapter }
    }

    var body: some View {
        ZStack {
            page.ignoresSafeArea()
            content
            if engine?.phase == .ready {
                if !showsControls, !style.focus { footer.transition(.opacity) }
                VStack(spacing: 0) {
                    if showsControls { topBar.transition(.move(edge: .top).combined(with: .opacity)) }
                    Spacer()
                    floating
                    if showsControls { bottomBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
            }
        }
        .animation(Motion.quick, value: showsControls)
        .animation(.easeInOut(duration: 0.4), value: style.theme)
        .environment(\.colorScheme, style.theme.isDark ? .dark : .light)
        .tint(Palette.accent)
        .statusBarHidden(!showsControls)
        .persistentSystemOverlays(showsControls ? .automatic : .hidden)
        .task { await begin() }
        .onDisappear(perform: end)
        .onChange(of: phase) { _, now in
            if now == .active { clock?.start(); keepAwake(true) } else { clock?.pause(); keepAwake(false); library.save() }
        }
        .onChange(of: preferences.style) { _, new in engine?.apply(new) }
        .onChange(of: marks) { _, new in engine?.show(new) }
        .sheet(item: $sheet, content: sheetContent)
        .accessibilityAction(.escape, close)
    }

    @ViewBuilder private var content: some View {
        switch engine?.phase {
        case .ready:
            if let controller = engine?.viewController {
                EngineHost(controller: controller).ignoresSafeArea().accessibilityIdentifier("page")
            }
        case let .failed(reason):
            VStack(spacing: Space.m) {
                EmptyNote(title: "This book won’t open", message: reason, symbol: "book.closed")
                Button("Back to library", action: close).buttonStyle(FilledButtonStyle())
            }
        case .loading, nil:
            ProgressView().tint(ink)
        }
    }

    // MARK: Controls

    private var topBar: some View {
        HStack(spacing: 0) {
            BarButton("Close book", "chevron.down", action: close)
            Spacer()
            VStack(spacing: 0) {
                Text(book.title).font(.literary(.subheadline, .semibold)).lineLimit(1)
                if let chapter = engine?.position.chapter { Text(chapter).font(.caption).foregroundStyle(ink.opacity(0.7)).lineLimit(1) }
            }
            Spacer()
            BarButton("Search this book", "magnifyingglass") { sheet = .search }
            BarButton(bookmarkHere == nil ? "Add bookmark" : "Remove bookmark", bookmarkHere == nil ? "bookmark" : "bookmark.fill", action: toggleBookmark)
                .contentTransition(.symbolEffect(.replace))
        }
        .padding(.horizontal, Space.s)
        .foregroundStyle(ink)
        .background(page.opacity(0.97).shadow(.drop(color: .black.opacity(0.12), radius: 8)), ignoresSafeAreaEdges: .top)
    }

    private var bottomBar: some View {
        VStack(spacing: Space.xs) {
            HStack {
                Text(positionText)
                Spacer()
                Text(timeText)
            }
            .font(.caption).monospacedDigit().foregroundStyle(ink.opacity(0.75))

            Slider(value: Binding { scrub ?? engine?.position.progress ?? 0 } set: { scrub = $0 }, in: 0 ... 1) { editing in
                guard !editing, let target = scrub else { return }
                jump { $0.go(toProgress: target) }
                scrub = nil
            }
            .accessibilityLabel("Position in book")
            .accessibilityValue(Text(engine?.position.progress ?? 0, format: .percent.precision(.fractionLength(0))))

            HStack {
                BarButton("Contents and marks", "list.bullet") { sheet = .contents }
                Spacer()
                BarButton("Page appearance", "textformat.size") { sheet = .appearance }
                Spacer()
                BarButton("Write a reflection", "square.and.pencil") { sheet = .reflect }
                Spacer()
                BarButton(style.focus ? "Leave focus mode" : "Focus mode", style.focus ? "eye.slash" : "eye") {
                    preferences.style.focus.toggle()
                    if preferences.style.focus { showsControls = false }
                }
            }
        }
        .padding(.horizontal, Space.margin)
        .padding(.top, Space.m)
        .foregroundStyle(ink)
        .background(page.opacity(0.97).shadow(.drop(color: .black.opacity(0.12), radius: 8)), ignoresSafeAreaEdges: .bottom)
    }

    /// All that remains on the page while reading.
    private var footer: some View {
        VStack {
            Spacer()
            HStack {
                Text(timeText)
                Spacer()
                Text(positionText)
            }
            .font(.caption2).monospacedDigit().foregroundStyle(ink.opacity(0.55))
            .padding(.horizontal, Space.l)
            .padding(.bottom, 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var floating: some View {
        if let mark = freshHighlight {
            HighlightPalette(mark: mark) { colour in
                mark.colour = colour
                preferences.highlightColour = colour
                library.save()
            } note: {
                freshHighlight = nil
                sheet = .mark(mark)
            }
            .padding(.bottom, Space.l)
            .transition(.scale(scale: 0.9).combined(with: .opacity))
            .task(id: mark.id) {
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { withAnimation(Motion.quick) { freshHighlight = nil } }
            }
        } else if let wayBack {
            Button {
                engine?.go(toLocator: wayBack)
                withAnimation(Motion.quick) { self.wayBack = nil }
            } label: { Label("Back to where you were", systemImage: "arrow.uturn.backward") }
                .buttonStyle(FilledButtonStyle())
                .padding(.bottom, Space.l)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var positionText: String {
        engine?.position.pageLabel ?? "\(Int(((scrub ?? engine?.position.progress ?? 0) * 100).rounded()))%"
    }

    private var timeText: String {
        if let minutes = engine?.chapterMinutesLeft(pagesPerMinute: pace) { return "\(Pace.describe(minutes: minutes)) left in chapter" }
        if let minutes = book.minutesLeft(pagesPerMinute: pace) { return "\(Pace.describe(minutes: minutes)) left in book" }
        return ""
    }

    // MARK: Sheets

    @ViewBuilder private func sheetContent(_ sheet: ReaderSheet) -> some View {
        Group {
            switch sheet {
            case .contents:
                ContentsSheet(book: book, outline: engine?.outline ?? [], progress: engine?.position.progress ?? 0) { item in
                    jump { $0.go(to: item) }
                } openMark: { mark in
                    if let locator = mark.locator { jump { $0.go(toLocator: locator) } }
                }
            case .appearance: AppearanceSheet(isPDF: book.format == .pdf).presentationDetents([.medium, .large])
            case .search: BookSearchSheet(engine: engine) { hit in jump { $0.go(toLocator: hit.locator) } }
            case .reflect: ReflectionSheet(book: book)
            case .finished: FinishedSheet(book: book, close: close)
            case let .mark(mark): MarkSheet(mark: mark).presentationDetents([.medium, .large])
            }
        }
        .presentationBackground(Palette.paper)
        .environment(\.colorScheme, style.theme.isDark ? .dark : .light)
    }

    // MARK: Life cycle

    private var marks: [PageMark] {
        (book.annotations ?? []).filter { $0.kind != .bookmark }.compactMap { a in
            a.locator.map { PageMark(id: a.id.uuidString, locator: $0, hex: a.colour.hex, hasNote: !a.note.isEmpty) }
        }
    }

    private func begin() async {
        guard engine == nil else { return }
        guard let url = book.fileURL else { close(); return }
        pace = ReadingStats(sessions.map(\.sample)).pagesPerMinute
        wasFinished = book.status == .finished
        let clock = ReadingClock(book: book, library: library)
        self.clock = clock
        let new = ReadingEngine.make(for: book, at: url)
        new.onTapPage = {
            withAnimation(Motion.quick) { showsControls.toggle(); freshHighlight = nil }
        }
        new.onMove = { position, locator, continuous in
            book.progress = position.progress
            book.locator = locator
            book.chapter = position.chapter
            clock.moved(to: position.progress, continuous: continuous)
            library.save()
            if continuous, showsControls { withAnimation(Motion.quick) { showsControls = false } }
            if continuous, wayBack != nil { withAnimation(Motion.quick) { wayBack = nil } }
            if continuous, position.progress >= 0.995, !wasFinished { finish() }
        }
        new.onTapMark = { id in
            if let mark = (book.annotations ?? []).first(where: { $0.id.uuidString == id }) { sheet = .mark(mark) }
        }
        new.onSelect = keep
        engine = new
        book.lastOpenedAt = .now
        if book.status != .finished { library.setStatus(.reading, for: book) } else { library.save() }
        new.show(marks)
        await new.open(at: startAt ?? book.locator, style: preferences.style)
        if case .ready = new.phase {
            clock.start()
            keepAwake(true)
            if startAt != nil, let previous = book.locator { wayBack = previous }
        }
    }

    private func end() {
        clock?.pause()
        engine?.close()
        keepAwake(false)
        library.save()
    }

    private func keepAwake(_ on: Bool) { UIApplication.shared.isIdleTimerDisabled = on && preferences.keepsScreenAwake }

    private func jump(_ move: (ReadingEngine) -> Void) {
        guard let engine else { return }
        let origin = engine.currentLocator()
        sheet = nil
        move(engine)
        withAnimation(Motion.quick) { wayBack = origin; showsControls = false }
    }

    private func toggleBookmark() {
        guard let engine else { return }
        Haptics.mark()
        if let existing = bookmarkHere { library.delete(existing); return }
        library.annotate(.bookmark, text: "", in: book, locator: engine.currentLocator(), chapter: engine.position.chapter ?? engine.position.pageLabel, progress: engine.position.progress)
    }

    private func keep(_ action: SelectionAction, _ selection: Selection) {
        Haptics.mark()
        let mark = library.annotate(action == .quote ? .quote : .highlight, text: selection.text, in: book, locator: selection.locator, chapter: selection.chapter, progress: selection.progress, colour: preferences.highlightColour)
        if action == .note { sheet = .mark(mark) } else { withAnimation(Motion.quick) { freshHighlight = mark } }
    }

    private func finish() {
        wasFinished = true
        library.setStatus(.finished, for: book)
        Haptics.success()
        sheet = .finished
    }
}

private struct BarButton: View {
    let label: String, symbol: String, action: () -> Void
    init(_ label: String, _ symbol: String, action: @escaping () -> Void) { self.label = label; self.symbol = symbol; self.action = action }
    var body: some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 46, height: 48).contentShape(.rect) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
    }
}

private struct HighlightPalette: View {
    let mark: Annotation
    let pick: (HighlightColour) -> Void
    let note: () -> Void

    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(HighlightColour.allCases) { colour in
                ColourDot(colour: colour, isOn: mark.colour == colour) { pick(colour) }
            }
            Divider().frame(height: 26)
            Button("Add note", action: note).font(.subheadline.weight(.semibold)).padding(.horizontal, Space.s).frame(minHeight: 44)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.xs)
        .background(Palette.raised, in: .capsule)
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
    }
}

struct ColourDot: View {
    let colour: HighlightColour
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle().fill(Color(hex: colour.hex)).frame(width: 26, height: 26)
                .overlay { if isOn { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.black.opacity(0.75)) } }
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(colour.title) highlight")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
