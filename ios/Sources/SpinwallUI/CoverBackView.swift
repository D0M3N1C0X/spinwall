import SwiftUI
import SpinwallKit

/// The back of a turned-over cover: the songs, each playable as a 30-second
/// preview, and buttons to open the album in Apple Music or Spotify.
/// Mirrors renderBack() in the web app.
public struct CoverBackView: View {
    let album: Album
    @ObservedObject var player: PreviewPlayer
    var onTurnBack: () -> Void

    public init(album: Album, player: PreviewPlayer, onTurnBack: @escaping () -> Void) {
        self.album = album
        self.player = player
        self.onTurnBack = onTurnBack
    }

    public var body: some View {
        VStack(spacing: 0) {
            Button(action: onTurnBack) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(["\(album.trackCount) songs", album.lengthText].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.counterclockwise").foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Turn back to the cover")

            Divider().opacity(0.4)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(album.tracks.enumerated()), id: \.element.id) { i, track in
                        TrackRow(track: track, state: rowState(i)) { player.toggle(album, at: i) }
                    }
                }
            }

            Divider().opacity(0.4)

            HStack(spacing: 8) {
                if let url = album.appleMusicUrl { Link("Apple Music", destination: url).buttonStyle(CapsuleLinkStyle()) }
                if let url = spotifySearchURL { Link("Spotify", destination: url).buttonStyle(CapsuleLinkStyle()) }
            }
            .padding(10)
        }
        .font(.footnote)
        .background(
            LinearGradient(colors: [Color(white: 0.24), Color(white: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var spotifySearchURL: URL? {
        let q = "\(album.artist) \(album.title)".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        return URL(string: "https://open.spotify.com/search/\(q)")
    }

    private func rowState(_ i: Int) -> TrackRow.State {
        guard player.album?.id == album.id, player.index == i else { return .idle }
        return player.isPlaying ? .playing(player.progress) : .paused(player.progress)
    }
}

struct TrackRow: View {
    enum State: Equatable { case idle, playing(Double), paused(Double) }

    let track: Track
    let state: State
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                indicator.frame(width: 20, alignment: .trailing)
                Text(track.title).fontWeight(isActive ? .semibold : .regular).lineLimit(1)
                Spacer(minLength: 6)
                Text(duration).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .background(alignment: .leading) { progressFill }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(track.preview == nil)
        .opacity(track.preview == nil ? 0.6 : 1)
        .accessibilityLabel(track.preview == nil ? track.title : "Play a 30-second preview of \(track.title)")
        .accessibilityAddTraits(state == .idle ? [] : .isSelected)
    }

    private var isActive: Bool { state != .idle }

    @ViewBuilder private var indicator: some View {
        switch state {
        case .idle:
            Text("\(track.n)").foregroundStyle(.secondary).monospacedDigit()
        case .playing:
            Equalizer()
        case .paused:
            Image(systemName: "play.fill").font(.caption2)
        }
    }

    @ViewBuilder private var progressFill: some View {
        switch state {
        case .idle:
            Color.clear
        case .playing(let p), .paused(let p):
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Color.white.opacity(0.08)
                    Color.white.opacity(0.14).frame(width: geo.size.width * p)
                }
            }
        }
    }

    private var duration: String {
        let s = Int((Double(track.ms) / 1000).rounded())
        return track.ms > 0 ? String(format: "%d:%02d", s / 60, s % 60) : ""
    }
}

/// Three bouncing bars while a preview plays (still for Reduce Motion).
struct Equalizer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3) { i in
                RoundedRectangle(cornerRadius: 1)
                    .frame(width: 3, height: reduceMotion ? 8 : (up ? [11, 6, 9][i] : [4, 10, 5][i]))
            }
        }
        .frame(height: 12, alignment: .bottom)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.45).repeatForever()) { up = true }
        }
        .accessibilityHidden(true)
    }
}

struct CapsuleLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.2 : 0.1)))
    }
}
