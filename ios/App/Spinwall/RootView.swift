import SwiftUI
import SpinwallKit

struct RootView: View {
    enum Sheet: String, Identifiable {
        case add, share, settings
        var id: String { rawValue }
    }

    @ObservedObject var model: AppModel
    @ObservedObject var player: PreviewPlayer
    @State private var sheet: Sheet?

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 0) {
                    bar
                    if let visit = model.visit { VisitHeader(model: model, visit: visit) } else { switcher }
                    if model.order.isEmpty {
                        if model.visit == nil { EmptyWall(model: model) { sheet = .add } }
                    } else {
                        wall(geo.size)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .top)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { Backdrop(album: model.current) }
        .overlay(alignment: .bottom) { toast }
        .foregroundStyle(.white)
        .tint(.white)
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .add: AddAlbumSheet(model: model) { self.sheet = .settings }
                case .share: ShareSheet(model: model, albums: model.albums, centre: model.centre)
                case .settings: SettingsSheet(model: model)
                }
            }
            .preferredColorScheme(.dark)
        }
    }

    private var bar: some View {
        HStack(spacing: 10) {
            Text("Spinwall").font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
                .lineLimit(1).minimumScaleFactor(0.6)
            Spacer()
            if model.visit == nil, !model.order.isEmpty { button("Share", "square.and.arrow.up") { sheet = .share } }
            button("Settings", "gearshape") { sheet = .settings }
            if model.visit == nil { button("Add album", "plus") { sheet = .add } }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    private func button(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(width: 44, height: 44).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .liquidGlass(in: Circle(), interactive: true)
        .accessibilityLabel(name)
        .accessibilityShowsLargeContentViewer { Label(name, systemImage: symbol) }
    }

    private var switcher: some View {
        ShelfSwitcher(
            shelf: Binding(get: { model.shelf }, set: { model.show($0) }),
            counts: [.wall: model.store.count(on: .wall), .queue: model.store.count(on: .queue)])
            .padding(.horizontal, 16)
            .padding(.top, 6)
    }

    @ViewBuilder private func wall(_ size: CGSize) -> some View {
        let cover = max(170, min(size.width * 0.64, 380, size.height * 0.42))
        CoverFlow(model: model, player: player, cover: cover, width: size.width)
            .padding(.top, 10)
        VStack(spacing: 8) {
            NowPlayingPill(player: player)
            if !model.hintSeen {
                Text("Swipe to browse · Tap the cover to see the songs").font(.subheadline).foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center).padding(.horizontal, 20)
            }
            Text("\(model.centre + 1) of \(model.order.count)")
                .font(.footnote).monospacedDigit().foregroundStyle(.white.opacity(0.75)).accessibilityHidden(true)
        }
        .animation(.snappy, value: player.album?.id)
        if let album = model.current {
            InfoPanel(model: model, album: album) { sheet = .settings }
                .id(album.id)
                .frame(maxWidth: 760)
                .padding(16)
        }
    }

    @ViewBuilder private var toast: some View {
        if let text = model.toast {
            Text(text)
                .font(.callout.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20).padding(.vertical, 12)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.horizontal, 16).padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
                .accessibilityHidden(true) // already announced
        }
    }
}

/// Before the first album: what this is, and two ways to start.
private struct EmptyWall: View {
    @ObservedObject var model: AppModel
    let add: () -> Void
    @State private var adding: Int?

    var body: some View {
        let queue = model.shelf == .queue
        VStack(spacing: 12) {
            art.padding(.vertical, 24)
            Text(queue ? "Nothing to listen to yet" : "Your wall is empty").font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text(queue
                ? "Keep here the albums you want to discover. When you’ve heard one, it moves to your wall with one tap."
                : "Add the albums you’ve listened to, then flip through them like a shelf of records.")
                .foregroundStyle(.white.opacity(0.85))
                .padding(.bottom, 12)
            Button(queue ? "Find an album to discover" : "Add your first album", action: add).buttonStyle(WhiteCapsule())
            if !queue {
                Button(adding.map { "Adding \($0) of \(AppModel.classics.count)…" } ?? "Try it with a few classics") {
                    Task {
                        adding = 1
                        await model.addClassics { adding = $0 }
                        adding = nil
                    }
                }
                .fontWeight(.semibold)
                .frame(minHeight: 44)
                .disabled(adding != nil)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
        .padding(.horizontal, 24)
        .padding(.top, 30)
    }

    private var art: some View {
        ZStack {
            tile([.indigo, .purple]).modifier(Placed(distance: -1, extraAngle: 0, cover: 110))
            tile([.orange, .pink]).modifier(Placed(distance: 1, extraAngle: 0, cover: 110))
            tile([.green, .cyan])
        }
        .accessibilityHidden(true)
    }

    private func tile(_ colors: [Color]) -> some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 110, height: 110)
            .shadow(color: .black.opacity(0.4), radius: 14, y: 10)
    }
}

/// Whose wall this is, and the way back to yours.
private struct VisitHeader: View {
    @ObservedObject var model: AppModel
    let visit: Visit

    var body: some View {
        VStack(spacing: 6) {
            Text(visit.title).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text(note).font(.subheadline).foregroundStyle(.white.opacity(0.85))
            HStack {
                if visit.state == .failed { capsule("Try again") { model.open(visit.link) } }
                capsule("Go to my wall") { model.leaveVisit() }
            }
            .padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private func capsule(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(name).font(.subheadline.weight(.semibold)).padding(.horizontal, 18).frame(minHeight: 44) }
            .buttonStyle(.plain)
            .liquidGlassCapsule()
    }

    private var note: String {
        switch visit.state {
        case .opening: return "Opening…"
        case .damaged: return "It may have been cut when it was copied. Ask for it again."
        case .failed: return "Couldn’t load the albums. Check your internet connection, or try again in a minute."
        case .open:
            let mine = visit.albums.filter { a in a.itunesId.map { model.store.album(itunesId: $0) != nil } ?? false }.count
            let lost = visit.link.ids.count - visit.albums.count
            return [plural(visit.albums.count, "album"), mine > 0 ? "\(mine) you also have" : "", lost > 0 ? "\(lost) not in Apple’s catalogue here" : ""]
                .filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }
}
