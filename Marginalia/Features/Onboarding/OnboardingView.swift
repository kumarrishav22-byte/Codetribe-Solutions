import SwiftUI

/// Four short pages. Every question can be skipped and changed later in Settings.
struct OnboardingView: View {
    @Environment(Preferences.self) private var preferences
    @Environment(CatalogService.self) private var catalog
    @Environment(LibraryService.self) private var library
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var chosenPath: String?
    private let last = 3

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Back", systemImage: "chevron.left") { go(page - 1) }.labelStyle(.iconOnly).frame(width: 44, height: 44).opacity(page > 0 ? 1 : 0).disabled(page == 0)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0 ... last, id: \.self) { n in
                        Capsule().fill(n == page ? Palette.accent : Palette.rule).frame(width: n == page ? 22 : 7, height: 7)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Step \(page + 1) of \(last + 1)")
                Spacer()
                Button("Skip") { finish() }.frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("skip")
            }
            .padding(.horizontal, Space.m)
            ZStack {
                switch page {
                case 0: welcome.transition(turn)
                case 1: interests.transition(turn)
                case 2: goal.transition(turn)
                default: beginning.transition(turn)
                }
            }
            .frame(maxWidth: 600, maxHeight: .infinity)
            Button(page == last ? "Open my library" : page == 0 ? "Begin" : "Continue") { page == last ? finish() : go(page + 1) }
                .buttonStyle(FilledButtonStyle(expands: true))
                .frame(maxWidth: 420)
                .padding(Space.margin)
                .accessibilityIdentifier("next")
        }
        .paper()
    }

    /// Pages turn from right to left, like the thing they introduce.
    private var turn: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity))
    }

    private func go(_ next: Int) {
        Haptics.tap()
        withAnimation(Motion.settle) { page = min(max(next, 0), last) }
    }

    private func finish() {
        if let id = chosenPath, let path = catalog.index.paths.first(where: { $0.id == id }), let first = path.steps.first, let item = catalog.book(first.bookID) {
            let book = library.add(item)
            if book.status == .none { library.setStatus(.wantToRead, for: book) }
            router.paths[.home] = [.path(id)]
        }
        Haptics.success()
        preferences.hasOnboarded = true
    }

    private var welcome: some View {
        VStack(spacing: Space.l) {
            Spacer()
            FannedBooks(items: Array(Subject.allCases.compactMap { catalog.index.books(in: $0).first }.prefix(5)))
            Spacer()
            Text("Marginalia").font(.system(size: 46, weight: .semibold, design: .serif)).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
            Text("A private library of the books that have shaped how people think, with room in the margins for you.").font(.literary(.title3)).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center).lineSpacing(4)
            Text("No account, no adverts, no subscription.").font(.subheadline).foregroundStyle(Palette.inkSoft)
            Spacer()
        }
        .padding(.horizontal, Space.margin)
    }

    private var interests: some View {
        question("What draws you in?", "Pick as many as you like. We’ll suggest books from these shelves first.") {
            FlowLayout {
                ForEach(Subject.allCases) { subject in
                    ChoiceChip(title: subject.title, symbol: subject.symbol, isOn: preferences.interests.contains(subject)) {
                        if preferences.interests.contains(subject) { preferences.interests.remove(subject) } else { preferences.interests.insert(subject) }
                    }
                    .accessibilityIdentifier("interest-\(subject.rawValue)")
                }
            }
        }
    }

    private var goal: some View {
        question("How much is enough?", "A small amount, most days, goes a long way. This is a guide, never a streak to protect.") { GoalControls() }
    }

    private var beginning: some View {
        @Bindable var preferences = preferences
        return question("Where would you like to begin?", "A path puts a few books in an order that builds. You can also just browse.") {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(suggestedPaths) { path in
                    let isOn = chosenPath == path.id
                    Button { Haptics.tap(); withAnimation(Motion.quick) { chosenPath = isOn ? nil : path.id } } label: {
                        HStack(spacing: Space.m) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(path.title).font(.literary(.headline, .semibold))
                                Text(path.subtitle).font(.subheadline).foregroundStyle(Palette.inkSoft)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(Palette.accent)
                        }
                        .foregroundStyle(Palette.ink)
                        .leaf()
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(isOn ? Palette.accent : .clear, lineWidth: 2) }
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
                Text("What should we call you?").font(.headline).padding(.top, Space.m)
                TextField("Your first name, if you like", text: $preferences.name).textContentType(.givenName).submitLabel(.done).leaf()
            }
        }
    }

    private var suggestedPaths: [ReadingPath] {
        let paths = catalog.index.paths
        let matching = paths.filter { preferences.interests.contains($0.subject) }
        return Array((matching + paths.filter { !matching.contains($0) }).prefix(4))
    }

    private func question(_ title: String, _ detail: String, @ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(title).font(.literary(.largeTitle, .semibold)).accessibilityAddTraits(.isHeader)
                    Text(detail).foregroundStyle(Palette.inkSoft)
                }
                content()
            }
            .padding(Space.margin)
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Five real covers, dealt out like a hand of cards.
private struct FannedBooks: View {
    let items: [CatalogBook]
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                let place = Double(offset) - Double(items.count - 1) / 2
                CoverView(info: item.cover, width: 118)
                    .rotationEffect(.degrees(open ? place * 9 : 0), anchor: .bottom)
                    .offset(x: open ? place * 42 : 0, y: open ? abs(place) * 9 : 0)
                    .zIndex(-abs(place))
            }
        }
        .frame(height: 230)
        .accessibilityHidden(true)
        .onAppear { withAnimation(reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.72).delay(0.25)) { open = true } }
    }
}
