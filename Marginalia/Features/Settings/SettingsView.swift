import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Section("You") {
                TextField("First name", text: $preferences.name).textContentType(.givenName)
                NavigationLink("Interests") { InterestsPage() }
                NavigationLink { GoalPage() } label: { LabeledContent("Daily goal", value: preferences.goalText) }
            }
            .listRowBackground(Palette.raised)
            Section("Appearance") {
                Picker("Theme", selection: $preferences.appearance.animation(Motion.settle)) { ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) } }.accessibilityIdentifier("theme")
                Picker("Covers", selection: $preferences.coverStyle) { ForEach(CoverStyle.allCases) { Text($0.title).tag($0) } }
                NavigationLink("Text and page") { ReadingPage() }
            }
            .listRowBackground(Palette.raised)
            ReminderSection()
            Section("Your data") {
                NavigationLink("Backup and restore") { BackupPage() }
                NavigationLink("iCloud sync") { CloudPage() }
                NavigationLink("Storage and downloads") { StoragePage() }
                NavigationLink("Privacy") { PrivacyPage() }
            }
            .listRowBackground(Palette.raised)
            Section {
                NavigationLink("About Marginalia") { AboutPage() }
            }
            .listRowBackground(Palette.raised)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Settings")
        .paper()
    }
}

/// A settings page with the app's background.
private struct Page<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        Form { content.listRowBackground(Palette.raised) }
            .scrollContentBackground(.hidden)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .paper()
    }
}

private struct InterestsPage: View {
    @Environment(Preferences.self) private var preferences
    var body: some View {
        Page(title: "Interests") {
            Section {
                ForEach(Subject.allCases) { subject in
                    Toggle(isOn: Binding { preferences.interests.contains(subject) } set: { on in
                        if on { preferences.interests.insert(subject) } else { preferences.interests.remove(subject) }
                    }) { Label(subject.title, systemImage: subject.symbol) }
                }
            } footer: { Text("Used only on this device, to choose what to recommend.") }
        }
    }
}

private struct GoalPage: View {
    var body: some View { Page(title: "Daily goal") { GoalControls().padding(.vertical, Space.s) } }
}

private struct ReadingPage: View {
    @Environment(Preferences.self) private var preferences
    var body: some View {
        @Bindable var preferences = preferences
        Page(title: "Text and page") {
            Section("Preview") {
                Text("Of making many books there is no end; and much study is a weariness of the flesh.")
                    .font(preferences.style.font.preview(size: 18 * preferences.style.size))
                    .fontWeight(preferences.style.bold ? .semibold : nil)
                    .lineSpacing((preferences.style.lineHeight - 1) * 14)
                    .foregroundStyle(Color(hex: preferences.style.theme.text))
                    .padding(Space.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(hex: preferences.style.theme.page), in: .rect(cornerRadius: 12))
            }
            Section("Page colour") {
                HStack(spacing: Space.s) {
                    ForEach(ReadingTheme.allCases) { theme in ThemeSwatch(theme: theme, isOn: preferences.style.theme == theme) { preferences.style.theme = theme } }
                }
            }
            Section("Text") { TextStyleControls().padding(.vertical, Space.s) }
            Section("Behaviour") {
                Picker("Page flow", selection: $preferences.style.flow) { ForEach(PageFlow.allCases) { Text($0.title).tag($0) } }
                Toggle("Distraction-free page", isOn: $preferences.style.focus)
                Toggle("Keep the screen awake while reading", isOn: $preferences.keepsScreenAwake)
            }
        }
    }
}

private struct ReminderSection: View {
    @Environment(Preferences.self) private var preferences
    @Environment(Router.self) private var router
    @Environment(\.openURL) private var openURL
    @State private var denied = false

    var body: some View {
        Section {
            Toggle("Daily reading reminder", isOn: toggle(\.dailyReminder))
            if preferences.dailyReminder { DatePicker("Time", selection: time, displayedComponents: .hourAndMinute) }
            Toggle("Sunday review", isOn: toggle(\.weeklyReview))
            if denied { Button("Allow notifications in Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } } }
        } header: { Text("Notifications") } footer: { Text("Off unless you turn them on. Reminders are scheduled on this device.") }
            .listRowBackground(Palette.raised)
    }

    /// Permission is asked for only at the moment a reminder is wanted.
    private func toggle(_ key: ReferenceWritableKeyPath<Preferences, Bool>) -> Binding<Bool> {
        Binding { preferences[keyPath: key] } set: { on in
            preferences[keyPath: key] = on
            Task {
                if on, await !Reminders.requestPermission() {
                    preferences[keyPath: key] = false
                    denied = true
                }
                Reminders.schedule(preferences)
            }
        }
    }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: preferences.reminderMinute / 60, minute: preferences.reminderMinute % 60, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            preferences.reminderMinute = (parts.hour ?? 20) * 60 + (parts.minute ?? 0)
            Reminders.schedule(preferences)
        }
    }
}

private struct BackupPage: View {
    @Environment(Preferences.self) private var preferences
    @Environment(LibraryService.self) private var library
    @Environment(Router.self) private var router
    @State private var includesFiles = true
    @State private var file: ExportFile?
    @State private var restoring = false
    @State private var working = false

    private var service: BackupService { BackupService(library: library, preferences: preferences) }

    var body: some View {
        Page(title: "Backup and restore") {
            Section {
                Toggle("Include imported books", isOn: $includesFiles)
                Button("Save a backup…", action: make).disabled(working)
            } footer: { Text("One file with your library, progress, notes, journal, collections, history and settings. Books from public sources are listed but not included, because they can be downloaded again. The file is not encrypted, so keep it somewhere private.") }
            Section {
                Button("Restore from a backup…") { restoring = true }.disabled(working)
            } footer: { Text("Restoring adds what’s missing. It never deletes or duplicates anything already here. Settings are replaced by those in the backup.") }
        }
        .overlay { if working { ProgressView().controlSize(.large) } }
        .fileExporter(isPresented: Binding { file != nil } set: { if !$0 { file = nil } }, document: file, contentType: .marginaliaBackup, defaultFilename: "Marginalia \(Date.now.formatted(.iso8601.year().month().day()))") { result in
            switch result {
            case .success: Haptics.success(); router.message = "Backup saved."
            case let .failure(error): router.message = error.localizedDescription
            }
            file = nil
        }
        .fileImporter(isPresented: $restoring, allowedContentTypes: [.marginaliaBackup, .data]) { result in
            Task { await restore(result) }
        }
    }

    private func make() {
        working = true
        Task {
            defer { working = false }
            await Task.yield()
            do { file = ExportFile(data: try service.make(includeFiles: includesFiles)) } catch { router.message = error.localizedDescription }
        }
    }

    private func restore(_ result: Result<URL, Error>) async {
        working = true
        defer { working = false }
        await Task.yield()
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let added = try service.restore(Data(contentsOf: url))
            Reminders.schedule(preferences)
            Haptics.success()
            router.message = added == 0 ? "Everything in that backup is already here." : "Restored \(added) \(added == 1 ? "item" : "items")."
        } catch { router.message = error.localizedDescription }
    }
}

private struct CloudPage: View {
    @AppStorage(CloudSupport.enabledKey) private var isOn = false
    @State private var changed = false

    var body: some View {
        Page(title: "iCloud sync") {
            if CloudSupport.isAvailable {
                Section {
                    Toggle("Sync with iCloud", isOn: $isOn).onChange(of: isOn) { changed = true }
                    if changed { Label("Close and reopen Marginalia for this to take effect.", systemImage: "arrow.clockwise") }
                } footer: { Text("Your library, progress, notes and settings go to your own private iCloud storage, which nobody else can read, including the maker of this app. Book files are not synced: download or import them again on each device.") }
            } else {
                Section {
                    Label("Not available in this build", systemImage: "icloud.slash")
                } footer: { Text("iCloud needs an app signed with a paid Apple Developer account. Until then your library lives on this device and in its device backups, and you can move it by hand with Backup and restore. The setup guide explains how to switch sync on.") }
            }
        }
    }
}

private struct StoragePage: View {
    @Environment(Preferences.self) private var preferences
    @Environment(CatalogService.self) private var catalog
    @Environment(CoverImages.self) private var covers
    @State private var books: Int64 = 0
    @State private var cache: Int64 = 0

    var body: some View {
        @Bindable var preferences = preferences
        Page(title: "Storage and downloads") {
            Section {
                LabeledContent("Books", value: books.formatted(.byteCount(style: .file)))
                LabeledContent("Covers and catalogue cache", value: cache.formatted(.byteCount(style: .file)))
                Button("Clear cache") {
                    catalog.clearCache()
                    covers.clear()
                    measure()
                    Haptics.success()
                }
                .disabled(cache == 0)
            } footer: { Text("Clearing the cache never touches your books or notes. To free more space, remove a book’s download from its page.") }
            Section { Toggle("Download over mobile data", isOn: $preferences.downloadsOnCellular) }
        }
        .onAppear(perform: measure)
    }

    private func measure() {
        books = FileStore.size(of: FileStore.books)
        cache = FileStore.size(of: FileStore.catalogCache) + FileStore.size(of: FileStore.coverCache)
    }
}

private struct PrivacyPage: View {
    @Environment(Preferences.self) private var preferences
    @Environment(AppLock.self) private var lock

    var body: some View {
        @Bindable var preferences = preferences
        Page(title: "Privacy") {
            Section {
                Toggle("Lock with Face ID or passcode", isOn: Binding { preferences.appLock } set: { on in
                    Task {
                        // Confirm it works before relying on it, and before switching it off.
                        if await AppLock.authenticate(reason: on ? "Turn on the lock" : "Turn off the lock") {
                            preferences.appLock = on
                        }
                    }
                })
                .disabled(!AppLock.isSupported)
            } footer: { Text(AppLock.isSupported ? "Asks each time you return to the app." : "Set a passcode on this device to use the lock.") }
            Section {
                Toggle("Search public catalogues", isOn: $preferences.searchesOnline)
            } footer: { Text("When this is on, the words you search for go to Gutendex or Project Gutenberg so they can answer. When it is off, search stays on this device.") }
            Section("What leaves this device") {
                Text("Nothing personal. There is no account, no analytics and no advertising. The app contacts Project Gutenberg, Standard Ebooks and Gutendex to search, fetch covers and download books, and your own iCloud if you turn sync on. Like any website, those services can see your IP address.")
            }
        }
    }
}

private struct AboutPage: View {
    var body: some View {
        Page(title: "About") {
            Section {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Marginalia").font(.literary(.title, .semibold))
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")").foregroundStyle(Palette.inkSoft)
                    Text("Notes in the margin: the oldest way to talk back to a book.").font(.literary(.body))
                }
                .padding(.vertical, Space.s)
            }
            Section {
                Link("Project Gutenberg", destination: URL(string: "https://www.gutenberg.org")!)
                Link("Standard Ebooks", destination: URL(string: "https://standardebooks.org")!)
                Link("Gutendex", destination: URL(string: "https://gutendex.com")!)
            } header: { Text("Where the books come from") } footer: { Text("These books are in the public domain in the United States. If you live elsewhere, check the law where you are before downloading. Marginalia is not affiliated with these projects; if they are useful to you, consider supporting them.") }
            Section("Open-source software") {
                NavigationLink("Licences") { LicencesPage() }
            }
        }
    }
}

private struct LicencesPage: View {
    private var text: String {
        Bundle.main.url(forResource: "Licences", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }
    var body: some View {
        ScrollView { Text(text).font(.footnote.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(Space.margin) }
            .navigationTitle("Licences")
            .navigationBarTitleDisplayMode(.inline)
            .paper()
    }
}
