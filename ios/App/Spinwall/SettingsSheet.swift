import SwiftUI
import UniformTypeIdentifiers
import SpinwallKit

struct SettingsSheet: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var importing = false
    @State private var picking = false
    @State private var opening = false
    @State private var saving = false
    @State private var file: BackupDocument?
    @State private var waiting: Backup?
    @State private var link = ""
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                history
                wall
                visit
                Section("Privacy") {
                    Text("Your wall, notes and history stay on this device: deleting the app deletes them. Album details come from Apple’s public catalogue and descriptions from Wikipedia, which receive the names you look up. A wall leaves this device only when you share it, without notes or dates.")
                        .font(.subheadline)
                    Link("Spinwall on the web", destination: URL(string: SharedWall.webApp)!)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
        }
    }

    // MARK: Listening history

    private var history: some View {
        Section {
            LabeledContent("Spotify", value: spotify)
            Button(importing ? "Importing…" : "Import files") { picking = true }
                .disabled(importing)
                .fileImporter(isPresented: $picking, allowedContentTypes: [.json], allowsMultipleSelection: true) { result in
                    guard case .success(let urls) = result, !urls.isEmpty else { return }
                    importing = true
                    Task {
                        await model.importSpotify(urls)
                        message = model.toast // the sheet covers the message at the bottom of the wall
                        importing = false
                    }
                }
            DisclosureGroup("How do I get my Spotify file?") {
                Text("1. Open [Spotify’s privacy page](https://www.spotify.com/account/privacy/) and sign in.")
                Text("2. Tick *Extended streaming history* and tap *Request data*. Spotify emails you when it’s ready, usually within a few days.")
                Text("3. Open the email and save the zip to Files. Tap the zip to open it, then pick here the files whose names start with *Streaming_History*.")
            }
            .font(.subheadline)
        } header: {
            Text("Listening history")
        } footer: {
            Text("Used to suggest albums you’ve played and to count how often you play them.")
        }
    }

    private var spotify: String {
        let s = model.store.history.spotify
        guard s.plays > 0 else { return "Not imported yet" }
        let years = [s.first, s.last].map { Calendar(identifier: .gregorian).component(.year, from: Date(timeIntervalSince1970: Double($0) / 1000)) }
        return "\(plural(s.plays, "play")) · \(years[0] == years[1] ? "\(years[0])" : "\(years[0])–\(years[1])")"
    }

    // MARK: Your wall

    private var wall: some View {
        Section {
            Picker("Order", selection: Binding(get: { model.sort }, set: { model.setSort($0) })) {
                Text("Recently added").tag(SortOrder.added)
                Text("Artist").tag(SortOrder.artist)
                Text("Release year").tag(SortOrder.year)
                Text("Your rating").tag(SortOrder.rating)
            }
            Button("Save a backup") {
                do {
                    file = BackupDocument(data: try model.store.backup().encoded())
                    saving = true
                } catch { message = "The backup couldn’t be written." }
            }
            .fileExporter(isPresented: $saving, document: file, contentType: .json, defaultFilename: "Spinwall backup \(Album.day(.now))") { result in
                if case .failure = result { message = "The backup couldn’t be saved." }
            }
            Button("Open a backup") { opening = true }
                .fileImporter(isPresented: $opening, allowedContentTypes: [.json]) { result in
                    guard case .success(let url) = result else { return }
                    guard let backup = (try? AppModel.contents(of: url)).flatMap(Backup.read) else {
                        message = "That isn’t a Spinwall backup."
                        return
                    }
                    if backup.library.isEmpty, backup.skipped > 0 { message = "No album in that backup could be read." } else { waiting = backup }
                }
                .confirmationDialog(question, isPresented: Binding(get: { waiting != nil }, set: { if !$0 { waiting = nil } }), titleVisibility: .visible, presenting: waiting) { backup in
                    Button("Replace my wall", role: .destructive) {
                        model.restore(backup)
                        dismiss()
                    }
                }
        } header: {
            Text("Your wall")
        } footer: {
            Text("A backup is a file with your albums, notes and history. It opens here and in the web app, so it also moves your wall between the two.")
        }
    }

    private var question: String {
        guard let waiting else { return "" }
        let left = waiting.skipped == 0 ? "" : waiting.skipped == 1 ? " One damaged entry will be left out." : " \(waiting.skipped) damaged entries will be left out."
        return "Replace your wall with this backup (\(plural(waiting.library.count, "album")))?\(left)"
    }

    // MARK: Someone else's wall

    private var visit: some View {
        Section {
            TextField("Paste a Spinwall link", text: $link)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.go).onSubmit(open)
                .accessibilityIdentifier("link")
            Button("Open the wall", action: open).disabled(link.isEmpty)
        } header: {
            Text("Someone else’s wall")
        } footer: {
            Text("Look through a wall that was shared with you, and keep the albums you want to hear.")
        }
    }

    private func open() {
        guard let wall = SharedWall(link: link) else {
            message = "There is no wall in that link. Copy the whole link and try again."
            return
        }
        model.open(wall)
        dismiss()
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
