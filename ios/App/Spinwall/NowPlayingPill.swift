import SwiftUI
import SpinwallKit

/// The glass capsule under the wall while a preview plays: tap to pause or resume.
struct NowPlayingPill: View {
    @ObservedObject var player: PreviewPlayer

    var body: some View {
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
    func liquidGlassCapsule(interactive: Bool = true) -> some View { liquidGlass(in: Capsule(), interactive: interactive) }

    /// Liquid Glass on iOS 26, a material on iOS 18.
    @ViewBuilder func liquidGlass(in shape: some Shape, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }
}
