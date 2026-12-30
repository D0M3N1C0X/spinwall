import SwiftUI
import SpinwallKit

/// "My wall | To listen" with a glass droplet that slides between the two,
/// each with how many albums it holds. Mirrors #shelf-switch in the web app.
struct ShelfSwitcher: View {
    @Binding var shelf: Shelf
    let counts: [Shelf: Int]
    @Namespace private var droplet
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Shelf.allCases, id: \.self) { option in
                Button {
                    withAnimation(still ? nil : .spring(response: 0.45, dampingFraction: 0.7)) { shelf = option }
                } label: {
                    HStack(spacing: 4) {
                        Text(option.title).fontWeight(.semibold)
                        if let n = counts[option], n > 0 { Text("\(n)").foregroundStyle(.secondary).monospacedDigit().accessibilityLabel(plural(n, "album")) }
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background {
                        if shelf == option {
                            Capsule().fill(Color.white.opacity(0.2)).matchedGeometryEffect(id: "droplet", in: droplet)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(shelf == option ? .isSelected : [])
            }
        }
        .padding(3)
        .liquidGlassCapsule(interactive: false)
        .frame(maxWidth: 340)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Which list to show")
    }
}

extension Shelf {
    var title: String {
        switch self {
        case .wall: return "My wall"
        case .queue: return "To listen"
        }
    }
}

/// Under an album on "To listen": since when it has been waiting, and the
/// button that moves it to the wall.
struct ListenedBox: View {
    let album: Album
    let onListened: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { since; Spacer(); button }
            VStack(alignment: .leading, spacing: 12) { since; button.frame(maxWidth: .infinity) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    private var since: some View {
        Text("On your list since \(shortDay(album.addedAt))")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var button: some View {
        Button(action: onListened) {
            Text("I’ve listened to it")
        }
        .buttonStyle(WhiteCapsule())
    }
}

/// The one thing to do on a screen.
struct WhiteCapsule: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .padding(.horizontal, 22).padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.75 : 0.92)))
            .foregroundStyle(.black)
            .opacity(enabled ? 1 : 0.5)
    }
}
