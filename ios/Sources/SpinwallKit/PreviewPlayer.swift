#if canImport(AVFoundation)
import AVFoundation
import Combine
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

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    public var track: Track? {
        guard let album, album.tracks.indices.contains(index) else { return nil }
        return album.tracks[index]
    }

    public init() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in self?.tick(time) }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let ended = (note.object as AnyObject?).map(ObjectIdentifier.init)
            Task { @MainActor [weak self] in
                guard let self, let current = self.player.currentItem, ended == ObjectIdentifier(current) else { return }
                if !self.next() { self.stop() }
            }
        }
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
        player.replaceCurrentItem(with: AVPlayerItem(url: url))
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
        player.pause()
        player.replaceCurrentItem(with: nil)
        album = nil
        index = -1
        isPlaying = false
        progress = 0
        #if canImport(MediaPlayer)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #endif
    }

    // MARK: Private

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
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: album.artist,
            MPMediaItemPropertyAlbumTitle: "\(album.title) · preview",
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        #endif
    }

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
