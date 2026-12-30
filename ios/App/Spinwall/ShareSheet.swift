import SwiftUI
import SpinwallKit

/// A wall as a link that opens it anywhere, or as a picture for a post or a story.
struct ShareSheet: View {
    @ObservedObject var model: AppModel
    let albums: [Album]
    let centre: Int

    @Environment(\.dismiss) private var dismiss
    @AppStorage("shareName") private var name = ""
    @AppStorage("shareStars") private var stars = false
    @State private var format = WallPicture.Format.post
    @State private var picture: (image: UIImage, file: URL)?
    @State private var failed = false
    @State private var copied: String?

    private var queue: Bool { model.shelf == .queue }
    private var clean: String { SharedWall.cleanName(name) }
    private var canShowStars: Bool { !queue && albums.contains { $0.rating > 0 } }

    var body: some View {
        let link = SharedWall.link(albums: albums, name: clean, stars: canShowStars && stars, queue: queue, country: model.catalogue.country)
        let words = SharedWall.describe(name: clean, queue: queue, albums: albums, centre: centre)
        NavigationStack {
            Form {
                Section {
                    TextField("Your name (optional)", text: $name).textContentType(.givenName).autocorrectionDisabled()
                    if canShowStars { Toggle("Show my stars", isOn: $stars).tint(.green) }
                }
                Section {
                    if link.shared > 0 {
                        ShareLink("Send link", item: link.url, subject: Text(SharedWall.title(name: clean, queue: queue)))
                        copy("Copy link", link.url.absoluteString)
                    }
                } header: {
                    Text("Link")
                } footer: {
                    Text(link.shared > 0
                        ? "Opens \(plural(link.shared, "album")) on any phone or computer, with nothing to install.\(link.left > 0 ? " \(link.left) left out: a link holds up to 200 albums from Apple’s catalogue." : "")"
                        : "None of these albums is in Apple’s catalogue, so a link can’t hold them.")
                }
                Section {
                    preview(words)
                    Picker("Shape of the picture", selection: $format) {
                        ForEach(WallPicture.Format.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if let picture {
                        ShareLink("Send or save picture", item: picture.file, preview: SharePreview("Spinwall", image: Image(uiImage: picture.image)))
                    }
                    copy("Copy description", words)
                } header: {
                    Text("Picture")
                } footer: {
                    Text("The cover in the centre is the one you were looking at. Paste the description next to the picture, for people who can’t see it.")
                }
                Section {} footer: {
                    Text("Your notes, dates and play counts are never shared. Nothing is uploaded: the list of albums is written in the link itself, so it stays as it is today even if your wall changes.")
                }
            }
            .navigationTitle(queue ? "Share your To listen list" : "Share your wall")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task(id: "\(clean)|\(stars)|\(format)") {
            try? await Task.sleep(for: .milliseconds(300)) // not at every letter of the name
            guard !Task.isCancelled else { return }
            await draw()
        }
    }

    private func preview(_ words: String) -> some View {
        Group {
            if let picture {
                Image(uiImage: picture.image).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityLabel(words)
                    .accessibilityIdentifier("picture")
            } else if failed {
                Text("The picture couldn’t be drawn.")
            } else {
                ProgressView("Drawing the picture…")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 300, maxHeight: 340)
        .padding(.vertical, 6)
    }

    private func copy(_ name: String, _ text: String) -> some View {
        Button(copied == name ? "Copied" : name, systemImage: copied == name ? "checkmark" : "doc.on.doc") {
            UIPasteboard.general.string = text
            copied = name
            AccessibilityNotification.Announcement("Copied").post()
        }
    }

    private func draw() async {
        var covers: [String: UIImage] = [:]
        await withTaskGroup(of: (String, UIImage?).self) { group in
            for album in WallPicture.drawn(albums, centre: centre, format: format) {
                group.addTask { (album.id, await Covers.shared.image(album.artwork, size: 600)) }
            }
            for await (id, image) in group { covers[id] = image }
        }
        guard !Task.isCancelled, albums.indices.contains(centre) else { return }
        let renderer = ImageRenderer(content: WallPicture(
            albums: albums, centre: centre, format: format, stars: canShowStars && stars,
            title: SharedWall.title(name: clean, queue: queue), covers: covers, palette: .from(covers[albums[centre].id]) ?? .none))
        renderer.scale = 1
        renderer.isOpaque = true
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Spinwall \(format.rawValue.lowercased()) \(Album.day(.now)).png")
        guard let image = renderer.uiImage, let png = image.pngData(), (try? png.write(to: file, options: .atomic)) != nil else {
            failed = true
            return
        }
        picture = (image, file)
    }
}

/// The picture itself: the centred cover with its neighbours, its title, and the rest of the wall in rows. Mirrors picture.js.
struct WallPicture: View {
    enum Format: String, CaseIterable {
        case post = "Post", story = "Story"
        var height: CGFloat { self == .post ? 1350 : 1920 }
        var rows: Int { self == .post ? 2 : 4 }
    }

    static let columns = 8
    static let side = 2 // neighbours on each side of the centre

    let albums: [Album]
    let centre: Int
    let format: Format
    let stars: Bool
    let title: String
    let covers: [String: UIImage]
    let palette: Palette

    /// Only these covers are needed.
    static func drawn(_ albums: [Album], centre: Int, format: Format) -> [Album] {
        let near = albums.indices.filter { abs($0 - centre) <= side }
        let far = albums.indices.filter { abs($0 - centre) > side }.prefix(format.rows * columns)
        return (near + far).map { albums[$0] }
    }

    private var story: Bool { format == .story }

    var body: some View {
        let rest = albums.indices.filter { abs($0 - centre) > Self.side }
        let room = format.rows * Self.columns
        let shown = Array(rest.prefix(rest.count > room ? room - 1 : room))
        let tile: CGFloat = (1080 - 144 - 12 * 7) / 8
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 68, weight: .bold)).lineLimit(2).minimumScaleFactor(0.7)
            Text(plural(albums.count, "album")).font(.system(size: 34, weight: .medium)).opacity(0.82).padding(.top, 8)
            Spacer(minLength: 20)
            flow(size: story ? 620 : (rest.isEmpty ? 560 : 470)).frame(maxWidth: .infinity)
            Spacer(minLength: 20)
            caption.frame(maxWidth: .infinity)
            Spacer(minLength: 20)
            VStack(spacing: 12) {
                ForEach(Array(stride(from: 0, to: shown.count, by: Self.columns)), id: \.self) { start in
                    HStack(spacing: 12) { // a short last row is centred
                        ForEach(shown[start..<min(start + Self.columns, shown.count)], id: \.self) { face(albums[$0]).frame(width: tile, height: tile) }
                        if rest.count > room, start + Self.columns >= shown.count {
                            Text("+\(rest.count - shown.count)").font(.system(size: 36, weight: .bold)).frame(width: tile, height: tile)
                                .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            HStack {
                Text("Spinwall").font(.system(size: 32, weight: .bold))
                Spacer()
                Text("d0m3n1c0x.github.io/spinwall").font(.system(size: 28, weight: .medium)).opacity(0.82)
            }
            .padding(.top, 44)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 72)
        .padding(.top, story ? 170 : 60) // a story keeps clear of the name and buttons of the app showing it
        .padding(.bottom, story ? 200 : 60)
        .frame(width: 1080, height: format.height)
        .background {
            ZStack {
                palette.base
                RadialGradient(colors: [palette.top, .clear], center: UnitPoint(x: 0.1, y: 0), startRadius: 0, endRadius: format.height * 0.75)
                RadialGradient(colors: [palette.bottom, .clear], center: .bottomTrailing, startRadius: 0, endRadius: format.height * 0.7)
                RadialGradient(colors: [palette.top, .clear], center: UnitPoint(x: 0.5, y: 0.36), startRadius: 0, endRadius: 810)
                LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
            }
        }
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    private func flow(size: CGFloat) -> some View {
        ZStack {
            ForEach(albums.indices.filter { abs($0 - centre) <= Self.side }, id: \.self) { i in
                let d = Double(i - centre)
                face(albums[i])
                    .overlay { RoundedRectangle(cornerRadius: 16).fill(.black.opacity(d == 0 ? 0 : 0.2 + abs(d) * 0.08)) }
                    .frame(width: size, height: size)
                    .shadow(color: .black.opacity(d == 0 ? 0.5 : 0), radius: 40, y: 24)
                    .modifier(Placed(distance: d, extraAngle: 0, cover: size))
                    .zIndex(-abs(d))
            }
        }
    }

    private func face(_ album: Album) -> some View {
        ZStack {
            Color(red: 0.2, green: 0.2, blue: 0.23)
            if let image = covers[album.id] { Image(uiImage: image).resizable().scaledToFill() } else { CoverTitle(title: album.title) }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.25), lineWidth: 1.5) }
    }

    private var caption: some View {
        let album = albums[centre]
        return VStack(spacing: 6) {
            Text(album.title).font(.system(size: 42, weight: .bold)).lineLimit(1)
            Text(album.artist).font(.system(size: 32, weight: .medium)).opacity(0.85).lineLimit(1)
            if stars, album.rating > 0 {
                HStack(spacing: 6) {
                    ForEach(1...5, id: \.self) { Image(systemName: "star.fill").font(.system(size: 30)).foregroundStyle($0 <= album.rating ? .yellow : .white.opacity(0.3)) }
                }
            }
        }
    }
}
