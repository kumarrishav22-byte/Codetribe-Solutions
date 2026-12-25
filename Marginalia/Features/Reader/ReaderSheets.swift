import SwiftUI

struct ContentsSheet: View {
    enum Page: String, CaseIterable { case contents = "Contents", marks = "Marks", bookmarks = "Bookmarks" }

    let book: Book
    let outline: [OutlineItem]
    let progress: Double
    let openItem: (OutlineItem) -> Void
    let openMark: (Annotation) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryService.self) private var library
    @State private var page = Page.contents

    private var current: Int? { outline.last { ($0.progress ?? 2) <= progress + 0.0001 }?.id }

    private func marks(_ bookmarks: Bool) -> [Annotation] {
        (book.annotations ?? []).filter { ($0.kind == .bookmark) == bookmarks }.sorted { $0.progress < $1.progress }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Show", selection: $page) { ForEach(Page.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented)
                    .padding(Space.margin)
                switch page {
                case .contents: contents
                case .marks: list(marks(false), empty: "Select a passage and choose Highlight, Note or Save quote. It will be listed here.")
                case .bookmarks: list(marks(true), empty: "Tap the ribbon at the top of the page to mark your place.")
                }
            }
            .navigationTitle(book.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .paper()
        }
    }

    @ViewBuilder private var contents: some View {
        if outline.isEmpty {
            EmptyNote(title: "No table of contents", message: "This file doesn’t include one. Use the slider or search to move around.", symbol: "list.bullet")
            Spacer()
        } else {
            ScrollViewReader { proxy in
                List(outline) { item in
                    Button { openItem(item) } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.title).font(.literary(item.level == 0 ? .body : .subheadline, item.id == current ? .bold : .regular))
                            Spacer(minLength: Space.m)
                            if let progress = item.progress { Text(progress, format: .percent.precision(.fractionLength(0))).font(.caption).monospacedDigit().foregroundStyle(Palette.inkSoft) }
                        }
                        .foregroundStyle(item.id == current ? Palette.accent : Palette.ink)
                        .padding(.leading, CGFloat(min(item.level, 4)) * Space.m)
                        .frame(minHeight: 32)
                        .contentShape(.rect)
                    }
                    .listRowBackground(Color.clear)
                    .id(item.id)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onAppear { if let current { proxy.scrollTo(current, anchor: .center) } }
            }
        }
    }

    @ViewBuilder private func list(_ marks: [Annotation], empty: String) -> some View {
        if marks.isEmpty {
            EmptyNote(title: "Nothing marked yet", message: empty, symbol: "bookmark")
            Spacer()
        } else {
            List {
                ForEach(marks) { mark in
                    Button { openMark(mark) } label: { MarkRow(mark: mark, showsSource: false) }.listRowBackground(Color.clear)
                }
                .onDelete { offsets in offsets.map { marks[$0] }.forEach(library.delete) }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }
}

struct AppearanceSheet: View {
    var isPDF = false
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(spacing: Space.s) {
                    ForEach(ReadingTheme.allCases) { theme in ThemeSwatch(theme: theme, isOn: preferences.style.theme == theme) { preferences.style.theme = theme } }
                }
                Picker("Page flow", selection: $preferences.style.flow) { ForEach(PageFlow.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                if isPDF {
                    Text("PDF pages have a fixed layout, so fonts and spacing can’t be changed. Pinch to zoom.").font(.footnote).foregroundStyle(Palette.inkSoft)
                } else {
                    TextStyleControls()
                }
            }
            .padding(Space.margin)
            .padding(.top, Space.m)
        }
        .paper()
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.selection, trigger: preferences.style)
    }
}

/// Shared by the reader and Settings.
struct TextStyleControls: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        VStack(alignment: .leading, spacing: Space.l) {
            StepRow(title: "Text size", value: "\(Int((preferences.style.size * 100).rounded()))%", canLower: preferences.style.size > 0.71, canRaise: preferences.style.size < 2.49) {
                preferences.style.size = max(0.7, preferences.style.size - 0.1)
            } raise: { preferences.style.size = min(2.5, preferences.style.size + 0.1) }
            StepRow(title: "Line spacing", value: preferences.style.lineHeight.formatted(.number.precision(.fractionLength(1))), canLower: preferences.style.lineHeight > 1.11, canRaise: preferences.style.lineHeight < 2.19) {
                preferences.style.lineHeight = max(1.1, preferences.style.lineHeight - 0.1)
            } raise: { preferences.style.lineHeight = min(2.2, preferences.style.lineHeight + 0.1) }
            StepRow(title: "Margins", value: preferences.style.margins.formatted(.number.precision(.fractionLength(1))), canLower: preferences.style.margins > 0.51, canRaise: preferences.style.margins < 2.49) {
                preferences.style.margins = max(0.5, preferences.style.margins - 0.25)
            } raise: { preferences.style.margins = min(2.5, preferences.style.margins + 0.25) }
            Toggle("Justified text", isOn: $preferences.style.justified)
            Toggle("Bolder text", isOn: $preferences.style.bold)
            Text("Typeface").font(.headline)
            FlowLayout {
                ForEach(ReadingFont.allCases) { font in
                    Button { preferences.style.font = font } label: {
                        Text(font.title).font(font.preview(size: 17)).padding(.horizontal, 14).frame(minHeight: 44)
                            .foregroundStyle(preferences.style.font == font ? Palette.onAccent : Palette.ink)
                            .background(preferences.style.font == font ? Palette.accent : Palette.raised, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(preferences.style.font == font ? .isSelected : [])
                }
            }
        }
    }
}

private struct StepRow: View {
    let title: String, value: String
    let canLower: Bool, canRaise: Bool
    let lower: () -> Void, raise: () -> Void

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button(action: lower) { Image(systemName: "minus").frame(width: 48, height: 44).contentShape(.rect) }.disabled(!canLower)
            Text(value).monospacedDigit().frame(minWidth: 48)
            Button(action: raise) { Image(systemName: "plus").frame(width: 48, height: 44).contentShape(.rect) }.disabled(!canRaise)
        }
        .buttonStyle(.borderless)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { $0 == .increment ? raise() : lower() }
    }
}

struct ThemeSwatch: View {
    let theme: ReadingTheme
    let isOn: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text("Aa").font(.literary(.title2, .medium))
                Text(theme.title).font(.caption)
            }
            .foregroundStyle(Color(hex: theme.text))
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(Color(hex: theme.page), in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isOn ? Palette.accent : Palette.rule, lineWidth: isOn ? 2.5 : 1) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct BookSearchSheet: View {
    let engine: ReadingEngine?
    let open: (SearchHit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits: [SearchHit] = []
    @State private var isSearching = false
    @State private var isPresented = true

    var body: some View {
        NavigationStack {
            List {
                if !hits.isEmpty {
                    Text(hits.count >= 500 ? "First \(hits.count) matches" : "\(hits.count) \(hits.count == 1 ? "match" : "matches")\(isSearching ? " so far" : "")").font(.footnote).foregroundStyle(Palette.inkSoft).listRowBackground(Color.clear)
                }
                ForEach(hits) { hit in
                    Button { open(hit) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(excerpt(hit)).font(.literary(.body)).lineLimit(3)
                            if let chapter = hit.chapter { Text(chapter).font(.caption).foregroundStyle(Palette.inkSoft).lineLimit(1) }
                        }
                        .foregroundStyle(Palette.ink)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .overlay {
                if hits.isEmpty {
                    if isSearching { ProgressView() } else if query.trimmingCharacters(in: .whitespaces).count >= 2 { ContentUnavailableView.search(text: query) } else {
                        EmptyNote(title: "Search inside the book", message: "Type a word or phrase of at least two letters.", symbol: "text.magnifyingglass")
                    }
                }
            }
            .searchable(text: $query, isPresented: $isPresented, placement: .navigationBarDrawer(displayMode: .always), prompt: "Words in this book")
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .paper()
        }
        .task(id: query) {
            hits = []
            let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard words.count >= 2 else { isSearching = false; return }
            isSearching = true
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await engine?.search(words) { found in if words == query.trimmingCharacters(in: .whitespacesAndNewlines) { hits.append(contentsOf: found) } }
            if !Task.isCancelled { isSearching = false }
        }
    }

    private func excerpt(_ hit: SearchHit) -> AttributedString {
        var match = AttributedString(hit.match)
        match.foregroundColor = Palette.accent
        match.inlinePresentationIntent = .stronglyEmphasized
        return AttributedString("…" + hit.before) + match + AttributedString(hit.after + "…")
    }
}

/// One saved passage: its note, colour and what to do about it.
struct MarkSheet: View {
    @Bindable var mark: Annotation
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var action = ""
    @State private var addedAction = false
    @State private var confirmsDelete = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if !mark.text.isEmpty { Text(mark.text).font(.literary(.title3)).lineSpacing(5).textSelection(.enabled).marginRule(Color(hex: mark.colour.hex), width: 3) }
                    if mark.kind != .bookmark { HStack(spacing: 0) { ForEach(HighlightColour.allCases) { c in ColourDot(colour: c, isOn: mark.colour == c) { mark.colour = c } } }.padding(.leading, -Space.s) }
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("Your note").font(.headline)
                        TextField("What does this make you think?", text: $mark.note, axis: .vertical).lineLimit(3...).leaf()
                    }
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("Put it into practice").font(.headline)
                        HStack {
                            TextField("Something you’ll do because of this", text: $action, axis: .vertical)
                            Button("Add") {
                                library.addAction(action.trimmingCharacters(in: .whitespacesAndNewlines), origin: mark.text, book: mark.book)
                                action = ""
                                addedAction = true
                                Haptics.success()
                            }
                            .disabled(action.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        .leaf()
                        if addedAction { Label("Added to Actions in your notebook", systemImage: "checkmark").font(.footnote).foregroundStyle(Palette.accent) }
                    }
                }
                .padding(Space.margin)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(mark.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true } }
                ToolbarItem(placement: .primaryAction) { if !mark.text.isEmpty { ShareLink(item: "“\(mark.text)”\n\(mark.sourceLine)") } }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Delete this \(mark.kind.rawValue)?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { dismiss(); library.delete(mark) }
            }
            .paper()
        }
        .onDisappear { library.save() }
    }
}

struct ReflectionSheet: View {
    let book: Book?
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(book.map { "What is \($0.title) doing to your thinking?" } ?? "What’s on your mind?").font(.literary(.title3, .semibold))
                TextEditor(text: $text).font(.literary(.body)).scrollContentBackground(.hidden).focused($focused).leaf().accessibilityLabel("Reflection")
            }
            .padding(Space.margin)
            .navigationTitle("Reflection")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        library.context.insert(JournalEntry(body: text.trimmingCharacters(in: .whitespacesAndNewlines), book: book))
                        library.save()
                        Haptics.success()
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .paper()
        }
        .onAppear { focused = true }
        .interactiveDismissDisabled(!text.isEmpty)
    }
}

/// The last page: a pause to keep something before moving on.
struct FinishedSheet: View {
    let book: Book
    let close: () -> Void
    @Environment(LibraryService.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var takeaway = ""
    @State private var action = ""

    var body: some View {
        ScrollView {
            VStack(spacing: Space.l) {
                CoverView(info: book.cover, width: 130).padding(.top, Space.xl)
                Text("You finished \(book.title)").font(.literary(.title, .semibold)).multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("What will you keep from it?").font(.headline)
                    TextField("The one idea worth remembering", text: $takeaway, axis: .vertical).lineLimit(2...).leaf()
                    Text("What will you do differently?").font(.headline).padding(.top, Space.s)
                    TextField("A small, concrete action", text: $action, axis: .vertical).lineLimit(2...).leaf()
                }
                Button("Save and close the book") {
                    let kept = takeaway.trimmingCharacters(in: .whitespacesAndNewlines), planned = action.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !kept.isEmpty { library.addTakeaway(kept, to: book) }
                    if !planned.isEmpty { library.addAction(planned, book: book) }
                    dismiss()
                    close()
                }
                .buttonStyle(FilledButtonStyle(expands: true))
                Button("Stay in the book") { dismiss() }.frame(minHeight: 44)
            }
            .padding(Space.margin)
        }
        .scrollDismissesKeyboard(.interactively)
        .paper()
    }
}
