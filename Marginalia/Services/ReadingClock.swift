import Foundation

/// Times one sitting. Counts only while the book is open, the app is in front and pages are
/// turning, and saves every few seconds so a crash costs almost nothing.
@MainActor
final class ReadingClock {
    static let idleLimit: TimeInterval = 5 * 60

    private let book: Book
    private let library: LibraryService
    private var session: ReadingSession?
    private var lastTick: Date?
    private var lastActivity = Date.now
    private var lastProgress: Double
    private var timer: Timer?
    private(set) var secondsThisSitting: Double = 0

    init(book: Book, library: LibraryService) {
        self.book = book
        self.library = library
        lastProgress = book.progress
    }

    func start() {
        guard timer == nil else { return }
        lastTick = .now
        lastActivity = .now
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func pause() {
        guard timer != nil else { return }
        tick()
        timer?.invalidate()
        timer = nil
        lastTick = nil
    }

    /// The reader moved. Jumps through the contents are not pages read.
    func moved(to progress: Double, continuous: Bool) {
        lastActivity = .now
        let delta = progress - lastProgress
        lastProgress = progress
        guard continuous, delta > 0, delta < 0.1, book.pageCount > 0, let session = ensureSession() else { return }
        session.pages += delta * Double(book.pageCount)
    }

    private func tick() {
        let now = Date.now
        defer { lastTick = now }
        guard let lastTick, now.timeIntervalSince(lastActivity) < Self.idleLimit else { return }
        let elapsed = min(now.timeIntervalSince(lastTick), 30) // A suspended app must not count.
        guard elapsed > 0, let session = ensureSession() else { return }
        session.seconds += elapsed
        secondsThisSitting += elapsed
        library.save()
    }

    /// A glance is not a session, so nothing is stored until reading has begun.
    private func ensureSession() -> ReadingSession? {
        if let session { return session }
        guard book.modelContext != nil else { return nil }
        let new = ReadingSession(book: book, startedAt: .now)
        library.context.insert(new)
        session = new
        return new
    }
}
