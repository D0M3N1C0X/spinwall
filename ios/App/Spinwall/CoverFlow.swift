import SwiftUI
import SpinwallKit

/// Covers in a row in front of you: the centred one faces you, the others turn
/// away on either side. Same distances and angles as coverflow.js.
struct CoverFlow: View {
    @ObservedObject var model: AppModel
    let player: PreviewPlayer
    let cover: CGFloat
    let width: CGFloat

    @Environment(\.accessibilityReduceMotion) private var still
    @State private var live = LivePosition()
    @State private var dragFrom: Double?

    /// How tall the wall is for covers of this size.
    static func height(cover: CGFloat) -> CGFloat { cover * 1.16 + 30 }

    /// A turned cover is bigger, so that the songs are easy to read and tap.
    private var back: CGSize {
        CGSize(width: min(cover * 1.3, width - 32), height: Self.height(cover: cover) - 12)
    }

    var body: some View {
        let albums = model.albums
        Stage(position: model.position, turn: model.turned ? 1 : 0, live: live, albums: albums, cover: cover, back: back, centre: model.centre,
              tap: tap) {
            if let album = model.current {
                CoverBackView(album: album, player: player, loading: model.loadingSongs.contains(album.id), topSong: model.stats(for: album)) { turn(false) }
            }
        }
        .frame(width: width, height: Self.height(cover: cover))
        .contentShape(Rectangle())
        .gesture(HorizontalPan(began: grab, moved: drag, ended: release))
        .sensoryFeedback(.selection, trigger: model.centre)
        .modifier(BrowseByVoiceOver(model: model, album: model.current, go: go, turn: { turn(true) }))
        .background { keys }
        .onChange(of: model.centre) {
            model.centreChanged()
            model.seenHint()
        }
    }

    // MARK: Moving

    private func go(_ i: Int) {
        turn(false)
        settle(at: Double(i), .spring(response: 0.42, dampingFraction: 0.88))
    }

    private func settle(at target: Double, _ animation: Animation) {
        let last = Double(max(model.order.count - 1, 0))
        let whole = min(max(target.rounded(), 0), last)
        withAnimation(still ? nil : animation) { model.position = whole }
    }

    private func tap(_ i: Int) {
        if i == model.centre { turn(!model.turned) } else { go(i) }
    }

    private func turn(_ on: Bool) {
        guard on != model.turned else { return }
        if on {
            model.seenHint()
            if let album = model.current { model.loadSongs(album) }
        }
        withAnimation(still ? .easeInOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.82)) { model.turned = on }
    }

    private func grab() {
        turn(false)
        dragFrom = live.position // where it is, even in the middle of a glide
        jump(to: live.position)
    }

    private func drag(_ x: CGFloat) {
        guard let dragFrom else { return }
        let last = Double(model.order.count - 1)
        jump(to: min(max(dragFrom - x / (cover * 0.42), -0.45), last + 0.45))
    }

    private func release(_ velocity: CGFloat) {
        guard dragFrom != nil else { return }
        dragFrom = nil
        let throwing = min(max(-velocity / (cover * 0.42) * 0.24, -12), 12)
        settle(at: model.position + throwing, .spring(response: 0.5, dampingFraction: 0.9))
    }

    private func jump(to position: Double) {
        var now = Transaction()
        now.disablesAnimations = true
        withTransaction(now) { model.position = position }
    }

    // MARK: Keyboard

    // Arrows and Return, with a keyboard attached to an iPad or iPhone.
    private var keys: some View {
        Group {
            Button("Previous album") { go(model.centre - 1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next album") { go(model.centre + 1) }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("Turn the cover") { turn(!model.turned) }.keyboardShortcut(.return, modifiers: [])
            Button("Turn back to the cover") { turn(false) }.keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}

/// To VoiceOver the wall is one control, like a picker: swipe up or down to
/// change album, double-tap to turn it. Once turned, its songs are read one by one.
private struct BrowseByVoiceOver: ViewModifier {
    @ObservedObject var model: AppModel
    let album: Album?
    let go: (Int) -> Void
    let turn: () -> Void

    func body(content: Content) -> some View {
        if model.turned {
            content.accessibilityElement(children: .contain)
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("wall")
                .accessibilityLabel(album.map { "\($0.title) by \($0.artist)" } ?? "")
                .accessibilityValue("\(model.centre + 1) of \(model.order.count)")
                .accessibilityHint("Swipe up or down to browse. Double-tap to see the songs.")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { turn() }
                .accessibilityAdjustableAction { direction in go(model.centre + (direction == .increment ? 1 : -1)) }
        }
    }
}

/// Where the wall is at this moment of an animation, which SwiftUI doesn't say otherwise.
private final class LivePosition { var position = 0.0 }

/// The drawing, called again at every step of an animation.
private struct Stage<Back: View>: View, Animatable {
    var position: Double
    var turn: Double
    let live: LivePosition
    let albums: [Album]
    let cover: CGFloat
    let back: CGSize
    let centre: Int
    let tap: (Int) -> Void
    @ViewBuilder let songs: () -> Back

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { MainActor.assumeIsolated { AnimatablePair(position, turn) } }
        set { MainActor.assumeIsolated { position = newValue.first; turn = newValue.second } }
    }

    private static var visible: Double { 7 } // covers drawn on each side of the centre

    var body: some View {
        live.position = position
        let first = max(0, Int((position - Self.visible).rounded(.up)))
        let last = min(albums.count - 1, Int((position + Self.visible).rounded(.down)))
        return ZStack {
            if first <= last {
                ForEach(Array(first...last).map { Slot(index: $0, album: albums[$0]) }) { slot in
                    self.slot(slot.album, slot.index)
                        .zIndex(100 - abs(Double(slot.index) - position))
                        .transition(.identity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private struct Slot: Identifiable {
        let index: Int
        let album: Album
        var id: String { album.id }
    }

    private func slot(_ album: Album, _ i: Int) -> some View {
        let d = Double(i) - position
        let away = abs(d)
        let side = min(away, 1)
        let turning = i == centre ? turn : 0
        let grown = 1 + (back.width / cover - 1) * turning
        return ZStack {
            CoverFace(album: album, shade: min(0.2 + away * 0.08, 0.6) * side, size: cover)
                .scaleEffect(grown)
                .modifier(Placed(distance: d, extraAngle: turning * 180, cover: cover))
                .opacity(turning < 0.5 ? min(1, Self.visible - away) : 0)
                .onTapGesture { tap(i) }
                .allowsHitTesting(turning < 0.5)
            if turning > 0 {
                songs()
                    .frame(width: back.width, height: back.height)
                    .scaleEffect(grown * cover / back.width)
                    .modifier(Placed(distance: d, extraAngle: turning * 180 - 180, cover: cover))
                    .opacity(turning < 0.5 ? 0 : 1)
                    .allowsHitTesting(turning > 0.9)
            }
        }
    }
}

private struct CoverFace: View {
    let album: Album
    let shade: Double
    let size: CGFloat

    var body: some View {
        CoverImage(album: album)
            .frame(width: size, height: size)
            .overlay { LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .topLeading, endPoint: UnitPoint(x: 0.5, y: 0.45)) }
            .overlay { Color.black.opacity(shade) }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.5) }
            .shadow(color: .black.opacity(shade > 0 ? 0 : 0.45), radius: 22, y: 16)
    }
}

/// A cover at its distance from the centre, seen in perspective from one point
/// in front of the whole wall.
struct Placed: GeometryEffect {
    var distance: Double
    var extraAngle: Double
    var cover: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let t = min(abs(distance), 1)
        let s: Double = distance < 0 ? -1 : 1
        let x = s * (t * cover * 0.7 + max(abs(distance) - 1, 0) * cover * 0.24)
        let z = -t * cover * 0.62
        let angle = (-s * t * 64 + extraAngle) * .pi / 180
        var m = CATransform3DMakeTranslation(-size.width / 2, -size.height / 2, 0)
        m = CATransform3DConcat(m, CATransform3DMakeRotation(angle, 0, 1, 0))
        m = CATransform3DConcat(m, CATransform3DMakeTranslation(x, 0, z))
        var eye = CATransform3DIdentity
        eye.m34 = -1 / (cover * 3.3)
        m = CATransform3DConcat(m, eye)
        m = CATransform3DConcat(m, CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0))
        return ProjectionTransform(m)
    }
}

/// A sideways drag. Up and down stay with the page, which SwiftUI's own drag would take over.
private struct HorizontalPan: UIGestureRecognizerRepresentable {
    let began: () -> Void
    let moved: (CGFloat) -> Void
    let ended: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.allowedScrollTypesMask = .all // trackpad and mouse wheel on iPad
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began:
            began()
            moved(pan.translation(in: pan.view).x)
        case .changed: moved(pan.translation(in: pan.view).x)
        case .ended: ended(pan.velocity(in: pan.view).x)
        case .cancelled, .failed: ended(0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }

        // The page waits to know whether this is a sideways drag.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}
