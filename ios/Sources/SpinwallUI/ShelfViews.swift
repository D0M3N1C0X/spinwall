import SwiftUI
import SpinwallKit

/// "My wall | To listen" with a glass droplet that slides between the two,
/// each with how many albums it holds. Mirrors #shelf-switch in the web app.
public struct ShelfSwitcher: View {
    @Binding var shelf: Shelf
    let counts: [Shelf: Int]
    @Namespace private var droplet

    public init(shelf: Binding<Shelf>, counts: [Shelf: Int]) {
        self._shelf = shelf
        self.counts = counts
    }

    public var body: some View {
        HStack(spacing: 0) {
            ForEach(Shelf.allCases, id: \.self) { option in
                Button {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { shelf = option }
                } label: {
                    HStack(spacing: 4) {
                        Text(option.title).fontWeight(.semibold)
                        if let n = counts[option], n > 0 { Text("\(n)").foregroundStyle(.secondary).monospacedDigit() }
                    }
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, minHeight: 36)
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
        .liquidGlassCapsule()
        .frame(maxWidth: 340)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Which list to show")
    }
}

extension Shelf {
    public var title: String {
        switch self {
        case .wall: return "My wall"
        case .queue: return "To listen"
        }
    }
}

/// Under an album on "To listen": since when it has been waiting, and the
/// button that moves it to the wall.
public struct ListenedBox: View {
    let album: Album
    let onListened: () -> Void

    public init(album: Album, onListened: @escaping () -> Void) {
        self.album = album
        self.onListened = onListened
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { since; Spacer(); button }
            VStack(alignment: .leading, spacing: 12) { since; button.frame(maxWidth: .infinity) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    private var since: some View {
        Text("On your list since \(album.addedAt.formatted(date: .abbreviated, time: .omitted))")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var button: some View {
        Button(action: onListened) {
            Text("I’ve listened to it")
                .fontWeight(.semibold)
                .padding(.horizontal, 22)
                .frame(minHeight: 48)
                .background(Capsule().fill(Color.white.opacity(0.9)))
                .foregroundStyle(.black)
        }
        .buttonStyle(.plain)
    }
}
