import SwiftUI

/// The moment a book opens. The cover travels from the shelf, swings on its hinge, and the page
/// is already there behind it.
struct ReaderStage: View {
    let book: Book
    let request: ReadingRequest
    @Environment(Router.self) private var router
    @Environment(Preferences.self) private var preferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lifted = false
    @State private var opened = false
    @State private var coverGone = false
    @State private var closing = false

    var body: some View {
        GeometryReader { geo in
            let screen = geo.size
            let width = min(screen.width * 0.62, 300)
            let resting = CGRect(x: (screen.width - width) / 2, y: (screen.height - width * 1.5) / 2, width: width, height: width * 1.5)
            let start = request.origin ?? resting.insetBy(dx: width * 0.1, dy: width * 0.15)
            let place = lifted ? resting : start
            let page = Color(hex: preferences.style.theme.page)

            ZStack {
                Color.black.opacity(lifted && !closing ? 0.35 : 0).ignoresSafeArea()

                // The page block, which grows to fill the screen.
                page
                    .clipShape(.rect(cornerRadius: opened ? 0 : 6))
                    .frame(width: opened ? screen.width : place.width, height: opened ? screen.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom : place.height)
                    .position(x: opened ? screen.width / 2 : place.midX, y: opened ? screen.height / 2 : place.midY)
                    .ignoresSafeArea()
                    .opacity(closing ? 0 : 1)

                if opened {
                    ReaderView(book: book, startAt: request.locator, close: close)
                        .transition(.opacity)
                        .opacity(closing ? 0 : 1)
                }

                if !coverGone {
                    CoverView(info: book.cover, width: place.width)
                        .rotation3DEffect(.degrees(opened ? -105 : 0), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.45)
                        .scaleEffect(opened ? 1.5 : 1)
                        .opacity(opened ? 0 : 1)
                        .position(x: place.midX, y: place.midY)
                        .allowsHitTesting(false)
                }
            }
        }
        .task { await play() }
    }

    private func play() async {
        guard !reduceMotion else {
            coverGone = true
            withAnimation(.easeInOut(duration: 0.25)) { lifted = true; opened = true }
            return
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { lifted = true }
        try? await Task.sleep(for: .milliseconds(380))
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.65)) { opened = true }
        try? await Task.sleep(for: .milliseconds(700))
        coverGone = true
    }

    private func close() {
        withAnimation(.easeInOut(duration: 0.3)) { closing = true } completion: { router.reading = nil }
    }
}

struct EngineHost: UIViewControllerRepresentable {
    let controller: UIViewController
    func makeUIViewController(context _: Context) -> UIViewController { controller }
    func updateUIViewController(_: UIViewController, context _: Context) {}
}
