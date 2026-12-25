import Foundation
import Observation

enum DownloadState: Equatable {
    case waiting
    case running(Double?)
    case preparing
    case paused(String)
}

/// Downloads that survive the app closing. iOS runs them in its own process and wakes the app
/// when they finish; interrupted transfers keep their partial data and resume from it.
@MainActor @Observable
final class DownloadService: NSObject {
    static let sessionID = "app.marginalia.downloads"

    private(set) var states: [String: DownloadState] = [:]
    /// Set by iOS when it relaunches the app to deliver finished downloads.
    @ObservationIgnored var backgroundCompletion: (() -> Void)?

    @ObservationIgnored private let library: LibraryService
    @ObservationIgnored private let importer: BookImporter
    @ObservationIgnored private let catalog: CatalogService
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private var pendingWork = 0
    @ObservationIgnored private var eventsDelivered = false
    @ObservationIgnored private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionID)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.timeoutIntervalForResource = 24 * 3600
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()
    /// Used when iOS cannot offer background transfers. Downloads then need the app to stay open.
    @ObservationIgnored private lazy var foreground: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()
    @ObservationIgnored private var backgroundIsBroken = false

    init(library: LibraryService, importer: BookImporter, catalog: CatalogService, preferences: Preferences) {
        self.library = library; self.importer = importer; self.catalog = catalog; self.preferences = preferences
        super.init()
    }

    /// Picks up transfers that were running when the app last closed.
    func reconnect() {
        session.getAllTasks { tasks in
            let running = tasks.compactMap { task in task.taskDescription.flatMap(Ticket.init(text:)).map { ($0.catalogID, task.state) } }
            Task { @MainActor in
                for (id, state) in running where state == .running || state == .suspended { self.states[id] = .waiting }
            }
        }
    }

    func start(_ item: CatalogBook) {
        switch states[item.id] {
        case .waiting, .running, .preparing: return
        case .paused, nil: break
        }
        let book = library.add(item)
        guard !book.isDownloaded else { return }
        states[item.id] = .waiting
        if let data = try? Data(contentsOf: resumeFile(item.id)) {
            try? FileManager.default.removeItem(at: resumeFile(item.id))
            let task = (backgroundIsBroken ? foreground : session).downloadTask(withResumeData: data)
            // An older system may drop the description, so set it again from the saved attempt.
            task.taskDescription = task.taskDescription ?? Ticket(catalogID: item.id, attempt: 0).text
            task.resume()
        } else {
            begin(Ticket(catalogID: item.id, attempt: 0))
        }
    }

    func cancel(_ catalogID: String) {
        states[catalogID] = nil
        try? FileManager.default.removeItem(at: resumeFile(catalogID))
        for session in backgroundIsBroken ? [session, foreground] : [session] {
            session.getAllTasks { tasks in
                tasks.filter { $0.taskDescription.flatMap(Ticket.init(text:))?.catalogID == catalogID }.forEach { $0.cancel() }
            }
        }
    }

    private struct Ticket {
        var catalogID: String
        var attempt: Int
        var text: String { "\(attempt)|\(catalogID)" }
        init(catalogID: String, attempt: Int) { self.catalogID = catalogID; self.attempt = attempt }
        init?(text: String) {
            let parts = text.split(separator: "|", maxSplits: 1)
            guard parts.count == 2, let n = Int(parts[0]) else { return nil }
            attempt = n; catalogID = String(parts[1])
        }
    }

    /// Every edition's addresses in order of preference.
    private func addresses(_ id: String) -> [(URL, Edition)] {
        (catalog.book(id)?.editions ?? []).flatMap { edition in edition.downloadURLs.map { ($0, edition) } }
    }

    private func begin(_ ticket: Ticket) {
        let options = addresses(ticket.catalogID)
        guard options.indices.contains(ticket.attempt) else {
            states[ticket.catalogID] = .paused("No source has this book available right now.")
            return
        }
        var request = URLRequest(url: options[ticket.attempt].0)
        request.allowsCellularAccess = preferences.downloadsOnCellular
        let task = (backgroundIsBroken ? foreground : session).downloadTask(with: request)
        task.taskDescription = ticket.text
        task.resume()
    }

    private func resumeFile(_ id: String) -> URL { FileStore.root.appending(path: "Resume-\(id)") }

    private func finish(_ ticket: Ticket, staged: URL?) async {
        pendingWork += 1
        defer { pendingWork -= 1; settleBackground() }
        guard let staged else { return begin(Ticket(catalogID: ticket.catalogID, attempt: ticket.attempt + 1)) }
        defer { try? FileManager.default.removeItem(at: staged) }
        guard states[ticket.catalogID] != nil || library.book(catalogID: ticket.catalogID) != nil else { return }
        states[ticket.catalogID] = .preparing
        guard let item = catalog.book(ticket.catalogID) else { states[ticket.catalogID] = nil; return }
        let book = library.add(item)
        do {
            try await importer.adopt(staged, for: book)
            let options = addresses(ticket.catalogID)
            if options.indices.contains(ticket.attempt) {
                let edition = options[ticket.attempt].1
                book.source = edition.source
                book.rights = edition.source.rights
                book.pageURL = edition.pageURL
                library.save()
            }
            states[ticket.catalogID] = nil
            Haptics.success()
        } catch ImportError.noSpace {
            states[ticket.catalogID] = .paused(ImportError.noSpace.localizedDescription)
        } catch {
            // An error page or a damaged file: the next address may be sound.
            begin(Ticket(catalogID: ticket.catalogID, attempt: ticket.attempt + 1))
        }
    }

    private func settleBackground() {
        guard eventsDelivered, pendingWork == 0 else { return }
        eventsDelivered = false
        backgroundCompletion?()
        backgroundCompletion = nil
    }
}

// The session's delegate queue is the main queue, so these arrive on the main actor.
extension DownloadService: URLSessionDownloadDelegate {
    nonisolated func urlSession(_: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten written: Int64, totalBytesExpectedToWrite expected: Int64) {
        let text = downloadTask.taskDescription
        MainActor.assumeIsolated {
            guard let ticket = text.flatMap(Ticket.init(text:)), states[ticket.catalogID] != nil else { return }
            states[ticket.catalogID] = .running(expected > 0 ? Double(written) / Double(expected) : nil)
        }
    }

    nonisolated func urlSession(_: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The file vanishes when this method returns, so move it first.
        let staged = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let moved = (200 ..< 300).contains(status) && (try? FileManager.default.moveItem(at: location, to: staged)) != nil
        let text = downloadTask.taskDescription
        MainActor.assumeIsolated {
            guard let ticket = text.flatMap(Ticket.init(text:)) else { return }
            Task { await self.finish(ticket, staged: moved ? staged : nil) }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error as? URLError else { return }
        let inBackground = session.configuration.identifier != nil
        let text = task.taskDescription
        let resume = error.downloadTaskResumeData
        // Cancelled with data to resume means iOS ended it, for example when the app was swiped away.
        if error.code == .cancelled, resume == nil { return }
        MainActor.assumeIsolated {
            guard let ticket = text.flatMap(Ticket.init(text:)) else { return }
            let serviceFailures: [URLError.Code] = [.backgroundSessionWasDisconnected, .backgroundSessionInUseByAnotherProcess, .backgroundSessionRequiresSharedContainer, .unknown]
            if inBackground, resume == nil, serviceFailures.contains(error.code) {
                // The transfer service failed, not the network, so fetch the book from inside the app.
                backgroundIsBroken = true
                if states[ticket.catalogID] != nil { begin(ticket) }
                return
            }
            if let resume { try? resume.write(to: resumeFile(ticket.catalogID), options: .atomic) }
            let offline = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cancelled].contains(error.code)
            states[ticket.catalogID] = .paused(offline ? "The connection dropped. Your progress is saved." : "The download stopped. Try again.")
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession _: URLSession) {
        MainActor.assumeIsolated {
            eventsDelivered = true
            settleBackground()
        }
    }
}
