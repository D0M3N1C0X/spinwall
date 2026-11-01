import SwiftUI
import SpinwallKit

/// The glass capsule under the wall while a preview plays: tap to pause or resume.
public struct NowPlayingPill: View {
    @ObservedObject var player: PreviewPlayer

    public init(player: PreviewPlayer) { self.player = player }

    public var body: some View {
        if let track = player.track {
            Button {
                player.isPlaying ? player.pause() : player.resume()
            } label: {
                HStack(spacing: 8) {
                    if player.isPlaying { Equalizer() } else { Image(systemName: "waveform").font(.caption) }
                    Text(track.title).fontWeight(.semibold).lineLimit(1)
                    Text("Preview").foregroundStyle(.secondary)
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.caption)
                }
                .font(.subheadline)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
            }
            .buttonStyle(.plain)
            .liquidGlassCapsule()
            .accessibilityLabel("\(player.isPlaying ? "Pause" : "Play") the preview of \(track.title)")
            .transition(.scale.combined(with: .opacity))
        }
    }
}

extension View {
    /// Liquid Glass on iOS 26; a material capsule on older systems and on the
    /// Swift 5.8 toolchain used to check this package on the 2017 MacBook.
    @ViewBuilder func liquidGlassCapsule() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, macOS 26, *) {
            self.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            self.background(.ultraThinMaterial, in: Capsule())
        }
        #else
        self.background(.ultraThinMaterial, in: Capsule())
        #endif
    }
}
