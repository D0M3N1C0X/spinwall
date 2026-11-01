// 30-second previews from Apple's catalogue. One clip plays at a time; when
// it ends the next song on the album follows, like listening through a record.
// The lock screen and headphone buttons control it through Media Session.

export class PreviewPlayer {
  constructor(onChange) {
    this.onChange = onChange;
    this.audio = new Audio();
    this.audio.preload = 'none';
    this.album = null;
    this.index = -1;
    this.audio.addEventListener('timeupdate', () => this._emit());
    this.audio.addEventListener('play', () => this._emit());
    this.audio.addEventListener('pause', () => this._emit());
    this.audio.addEventListener('ended', () => this.next() || this.stop());
    this.audio.addEventListener('error', () => this.next() || this.stop());
    const session = navigator.mediaSession;
    if (session) {
      const handlers = {
        play: () => this.audio.play(),
        pause: () => this.audio.pause(),
        nexttrack: () => this.next(),
        previoustrack: () => this.previous(),
        stop: () => this.stop(),
      };
      for (const [action, fn] of Object.entries(handlers)) {
        try { session.setActionHandler(action, fn); } catch { /* not supported here */ }
      }
    }
  }

  get playing() { return Boolean(this.album) && !this.audio.paused; }
  get track() { return this.album?.tracks[this.index] || null; }
  get progress() {
    const { currentTime, duration } = this.audio;
    return duration ? currentTime / duration : 0;
  }

  // Tapping the song that is playing pauses it; tapping another starts that one.
  toggle(album, index) {
    if (this.album === album && this.index === index) {
      if (this.audio.paused) this.audio.play().catch(() => {});
      else this.audio.pause();
      return;
    }
    this.play(album, index);
  }

  play(album, index) {
    const track = album.tracks[index];
    if (!track?.preview) return false;
    this.album = album;
    this.index = index;
    this.audio.src = track.preview;
    this.audio.play().catch(() => this._emit());
    if (navigator.mediaSession && window.MediaMetadata) {
      navigator.mediaSession.metadata = new MediaMetadata({
        title: track.title,
        artist: album.artist,
        album: `${album.title} · preview`,
        artwork: [{ src: album.artwork, sizes: '600x600', type: 'image/jpeg' }],
      });
    }
    this._emit();
    return true;
  }

  next() { return this._step(1); }
  previous() { return this._step(-1); }

  stop() {
    this.audio.pause();
    this.audio.removeAttribute('src');
    this.audio.load();
    this.album = null;
    this.index = -1;
    if (navigator.mediaSession) navigator.mediaSession.metadata = null;
    this._emit();
  }

  _step(dir) {
    if (!this.album) return false;
    for (let i = this.index + dir; i >= 0 && i < this.album.tracks.length; i += dir) {
      if (this.album.tracks[i].preview) return this.play(this.album, i);
    }
    return false;
  }

  _emit() { this.onChange?.(this); }
}
