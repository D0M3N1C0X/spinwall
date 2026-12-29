import SwiftUI
import SpinwallKit

/// Covers, kept in memory and on disk so that the wall opens without a connection.
actor Covers {
    static let shared = Covers()

    /// How pictures are asked for. Replaced in the UI tests.
    nonisolated(unsafe) static var fetch: CatalogClient.Fetch = CatalogClient.network

    private let memory: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 200
        return cache
    }()
    private var running: [URL: Task<UIImage?, Never>] = [:]
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Covers", isDirectory: true)

    func image(_ artwork: URL?, size: Int) async -> UIImage? {
        guard let artwork, let url = Self.sized(artwork, size) else { return nil }
        if let known = memory.object(forKey: url as NSURL) { return known }
        if let task = running[url] { return await task.value }
        let file = folder.appendingPathComponent(Self.fileName(url))
        let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
            if let data = try? Data(contentsOf: file), let image = UIImage(data: data) { return image.preparingForDisplay() ?? image }
            guard let data = try? await Self.fetch(url), let image = UIImage(data: data) else { return nil }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            return image.preparingForDisplay() ?? image
        }
        running[url] = task
        let image = await task.value
        running[url] = nil
        if let image { memory.setObject(image, forKey: url as NSURL) }
        return image
    }

    private static func sized(_ url: URL, _ size: Int) -> URL? {
        URL(string: url.absoluteString.replacingOccurrences(of: #"/\d+x\d+bb\.jpg$"#, with: "/\(size)x\(size)bb.jpg", options: .regularExpression))
    }

    // A name that is the same at every start, which hashValue is not.
    private static func fileName(_ url: URL) -> String {
        let hash = url.absoluteString.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
        return String(hash, radix: 36) + ".jpg"
    }
}

/// A square cover. Until it arrives, or if it never does, the title stands in for it.
struct CoverImage: View {
    let album: Album
    var size = 600
    @State private var image: UIImage?
    @State private var missing = false

    var body: some View {
        ZStack {
            Color(red: 0.2, green: 0.2, blue: 0.23)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if missing {
                CoverTitle(title: album.title)
            }
        }
        .task(id: album.artwork) {
            image = await Covers.shared.image(album.artwork, size: size)
            missing = image == nil
        }
    }
}

/// The title written on a plain cover.
struct CoverTitle: View {
    let title: String

    var body: some View {
        GeometryReader { geo in
            Text(title)
                .font(.system(size: geo.size.width * 0.1, weight: .bold))
                .foregroundStyle(.white)
                .padding(geo.size.width * 0.08)
        }
    }
}

/// Three colours from a cover, dark enough for white text. Same recipe as extractColors in app.js.
struct Palette: Equatable, Sendable {
    var top: Color
    var bottom: Color
    var base: Color

    static let none = Palette(
        top: Color(red: 0.27, green: 0.26, blue: 0.36), bottom: Color(red: 0.15, green: 0.13, blue: 0.2), base: Color(red: 0.08, green: 0.08, blue: 0.094))

    static func from(_ image: UIImage?) -> Palette? {
        guard let cg = image?.cgImage else { return nil }
        let n = 24
        var data = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let ctx = CGContext(
                data: buffer.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return nil }
        var halves = [[Double]](repeating: [0, 0, 0, 0], count: 2)
        for p in 0..<(n * n) {
            let rgb = (0..<3).map { Double(data[p * 4 + $0]) }
            let most = rgb.max()!
            let sat = most > 0 ? (most - rgb.min()!) / most : 0
            let w = 0.15 + sat * sat * 3 // colourful pixels count more than greys
            let half = p / n < n / 2 ? 0 : 1
            for k in 0..<3 { halves[half][k] += rgb[k] * w }
            halves[half][3] += w
        }
        let means = halves.map { h in (0..<3).map { h[$0] / h[3] / 255 } }
        return Palette(
            top: tone(means[0], 0.15), bottom: tone(means[1], 0.08),
            base: tone(zip(means[0], means[1]).map { ($0 + $1) / 2 }, 0.035))
    }

    // Darkens a colour until white text on it stays easy to read.
    private static func tone(_ rgb: [Double], _ limit: Double) -> Color {
        func luminance(_ c: [Double]) -> Double {
            let l = c.map { $0 <= 0.03928 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        var c = rgb
        for _ in 0..<40 where luminance(c) > limit { c = c.map { $0 * 0.9 } }
        return Color(.sRGB, red: c[0], green: c[1], blue: c[2])
    }
}

/// The centred cover itself, enlarged and melted into colour, behind everything.
struct Backdrop: View {
    let album: Album?
    @Environment(\.accessibilityReduceTransparency) private var plain
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown: (id: String, image: UIImage, palette: Palette)?

    var body: some View {
        let palette = shown?.palette ?? .none
        ZStack {
            palette.base
            RadialGradient(colors: [palette.top, .clear], center: UnitPoint(x: 0.12, y: 0), startRadius: 0, endRadius: 560)
            RadialGradient(colors: [palette.bottom, .clear], center: .bottomTrailing, startRadius: 0, endRadius: 560)
            if let shown, !plain {
                GeometryReader { geo in
                    Image(uiImage: shown.image)
                        .resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 60, opaque: true)
                        .saturation(1.6)
                        .scaleEffect(1.25)
                }
                .id(shown.id)
                .transition(.opacity)
                Color.black.opacity(0.42)
            }
            LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: album?.id) {
            guard let album else { shown = nil; return }
            try? await Task.sleep(for: .milliseconds(140)) // not for every cover that flies past
            guard !Task.isCancelled, let image = await Covers.shared.image(album.artwork, size: 200),
                  let palette = Palette.from(image), !Task.isCancelled else { return }
            withAnimation(still ? nil : .easeInOut(duration: 0.8)) { shown = (album.id, image, palette) }
        }
    }
}
