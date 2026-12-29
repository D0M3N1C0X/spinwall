import SwiftUI
import SpinwallKit

/// The back of a turned-over cover: the songs, each playable as a 30-second
/// preview, and buttons to open the album in Apple Music or Spotify.
/// Mirrors renderBack() in the web app.
struct CoverBackView: View {
    let album: Album
    @ObservedObject var player: PreviewPlayer
    var loading = false
    var topSong: AlbumStats?
    var onTurnBack: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onTurnBack) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text([album.trackCount > 0 ? plural(album.trackCount, "song") : "", album.lengthText].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.counterclockwise").foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Turn back to the cover of \(album.title)")

            Divider().opacity(0.4)

            if album.tracks.isEmpty {
                Text(loading ? "Loading the songs…" : "No song list available. Turn the cover back and try again.")
                    .foregroundStyle(.secondary)
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(album.tracks.enumerated()), id: \.offset) { i, track in
                            if startsDisc(i) {
                                Text("Disc \(track.disc)")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 14).padding(.top, 8)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            TrackRow(track: track, state: rowState(i), mostPlayed: isTop(track)) { player.toggle(album, at: i) }
                        }
                    }
                    .padding(.vertical, 4)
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
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.5), radius: 24, y: 16)
    }

    private var spotifySearchURL: URL? {
        let q = "\(album.artist) \(album.title)".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        return URL(string: "https://open.spotify.com/search/\(q)")
    }

    private func startsDisc(_ i: Int) -> Bool {
        let discs = album.tracks.map(\.disc)
        return Set(discs).count > 1 && (i == 0 || discs[i - 1] != discs[i])
    }

    private func isTop(_ track: Track) -> Bool {
        guard let topSong, topSong.topCount > 1 else { return false }
        return topSong.topKey == trackKey(artist: album.artist, track: track.title)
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
    var mostPlayed = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                indicator.frame(width: 20, alignment: .trailing)
                Text(track.title).fontWeight(isActive ? .semibold : .regular).lineLimit(1)
                if mostPlayed { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow) }
                Spacer(minLength: 6)
                Text(track.clock).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(alignment: .leading) { progressFill }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(track.preview == nil)
        .opacity(track.preview == nil ? 0.6 : 1)
        .accessibilityLabel((track.preview == nil ? track.title : "Play a 30-second preview of \(track.title)") + (mostPlayed ? " (your most played)" : ""))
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
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.2 : 0.1)))
    }
}
