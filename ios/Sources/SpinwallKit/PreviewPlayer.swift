#if canImport(AVFoundation)
import AVFoundation
import Combine
#if os(iOS)
import UIKit
#endif
#if canImport(MediaPlayer)
import MediaPlayer
#endif

/// 30-second previews from Apple's catalogue, one at a time. When a clip ends
/// the next song on the album follows. The lock screen, Control Centre and
/// headphone buttons control it. Mirrors preview.js in the web app.
@MainActor
public final class PreviewPlayer: ObservableObject {
    @Published public private(set) var album: Album?
    @Published public private(set) var index: Int = -1
    @Published public private(set) var isPlaying = false
    @Published public private(set) var progress: Double = 0
    /// Called when a clip can't be played, usually for want of a connection.
    public var onFailure: (() -> Void)?
    #if os(iOS)
    /// The cover shown on the lock screen.
    public var artwork: ((Album) async -> UIImage?)?
    private var cover: (album: String, item: MPMediaItemArtwork)?
    #endif

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var observers: [NSObjectProtocol] = []
    private var itemStatus: AnyCancellable?

    public var track: Track? {
        guard let album, album.tracks.indices.contains(index) else { return nil }
        return album.tracks[index]
    }

    public init() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in self?.tick(time) }
        }
        observers.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let ended = (note.object as AnyObject?).map(ObjectIdentifier.init)
            Task { @MainActor [weak self] in
                guard let self, let current = self.player.currentItem, ended == ObjectIdentifier(current) else { return }
                if !self.next() { self.stop() }
            }
        })
        #if os(iOS)
        // A call comes in, or the headphones are pulled out: stay paused until asked.
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let began = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
            if began { Task { @MainActor [weak self] in self?.pauseIfPlaying() } }
        })
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let gone = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            if gone { Task { @MainActor [weak self] in self?.pauseIfPlaying() } }
        })
        #endif
        setUpRemoteCommands()
    }

    /// Tapping the song that is playing pauses it; tapping another starts that one.
    public func toggle(_ album: Album, at index: Int) {
        if self.album?.id == album.id, self.index == index {
            isPlaying ? pause() : resume()
        } else {
            play(album, at: index)
        }
    }

    @discardableResult
    public func play(_ album: Album, at index: Int) -> Bool {
        guard album.tracks.indices.contains(index), let url = album.tracks[index].preview else { return false }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        self.album = album
        self.index = index
        progress = 0
        let item = AVPlayerItem(url: url)
        itemStatus = item.publisher(for: \.status).filter { $0 == .failed }.receive(on: DispatchQueue.main).sink { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stop()
                self?.onFailure?()
            }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        isPlaying = true
        updateNowPlaying()
        return true
    }

    public func pause() { player.pause(); isPlaying = false; updateNowPlaying() }
    public func resume() { guard album != nil else { return }; player.play(); isPlaying = true; updateNowPlaying() }

    @discardableResult public func next() -> Bool { step(1) }
    @discardableResult public func previous() -> Bool { step(-1) }

    public func stop() {
        guard album != nil else { return }
        itemStatus = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        album = nil
        index = -1
        isPlaying = false
        progress = 0
        #if canImport(MediaPlayer)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #endif
        #if os(iOS)
        // The music that was playing before may go on.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    // MARK: Private

    private func pauseIfPlaying() { if isPlaying { pause() } }

    private func step(_ dir: Int) -> Bool {
        guard let album else { return false }
        var i = index + dir
        while album.tracks.indices.contains(i) {
            if album.tracks[i].preview != nil { return play(album, at: i) }
            i += dir
        }
        return false
    }

    private func tick(_ time: CMTime) {
        guard let duration = player.currentItem?.duration.seconds, duration.isFinite, duration > 0 else { return }
        progress = min(1, time.seconds / duration)
    }

    private func updateNowPlaying() {
        #if canImport(MediaPlayer)
        guard let album, let track else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: album.artist,
            MPMediaItemPropertyAlbumTitle: "\(album.title) · preview",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0),
            MPMediaItemPropertyPlaybackDuration: 30.0,
        ]
        #if os(iOS)
        if let cover, cover.album == album.id {
            info[MPMediaItemPropertyArtwork] = cover.item
        } else if let artwork {
            Task {
                guard let image = await artwork(album), self.album?.id == album.id else { return }
                cover = (album.id, Self.item(image))
                updateNowPlaying()
            }
        }
        #endif
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #endif
    }

    #if os(iOS)
    // Outside the main actor: the system asks for the picture from a thread of its own.
    private nonisolated static func item(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
    #endif

    private func setUpRemoteCommands() {
        #if canImport(MediaPlayer)
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        center.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        center.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
        #endif
    }
}
#endif
