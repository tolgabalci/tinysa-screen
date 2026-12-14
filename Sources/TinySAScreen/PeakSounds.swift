import AppKit
import TinySAKit

/// The peaks' sounds (Settings › Peaks › Peak sounds, Volume, Peak enter sound and Peak leave sound): played as labels
/// come and go on the live picture, never in Replay or a recording, when to play decided by `PeakSoundRules`, at the
/// chosen volume (`PeakSoundVolume`) under the Mac's own.
///
/// The sounds are the ones `Resources/Sounds/sounds.json` lists (`PeakSoundList`): the Mac's own, played by name, and
/// the app's own files beside it, each offered for entering, leaving or both. `scripts/build-app.sh` copies the
/// folder into the app.
@MainActor
final class PeakSounds {
  static let shared = PeakSounds()

  /// The app's Resources/Sounds: the app's own, or in a debug build run bare the repository's.
  static var folder: URL? {
    if let own = Bundle.main.resourceURL?.appendingPathComponent("Sounds"),
      FileManager.default.fileExists(atPath: own.appendingPathComponent("sounds.json").path)
    {
      return own
    }
    #if DEBUG
      return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/Sounds")
    #else
      return nil
    #endif
  }

  /// Every sound offered, read once.
  static let list: PeakSoundList = {
    guard let folder, let list = try? PeakSoundList(contentsOf: folder.appendingPathComponent("sounds.json")) else {
      return PeakSoundList(sounds: [])
    }
    return list
  }()

  /// A sound by its name, at `volume`; nil for none, or a name the list doesn't have.
  static func sound(named name: String, volume: PeakSoundVolume = Preferences.peakSoundVolume) -> NSSound? {
    guard let found = list.sound(named: name) else { return nil }
    var sound: NSSound?
    if let file = found.file, let folder {
      sound = NSSound(contentsOf: folder.appendingPathComponent(file), byReference: true)
    } else if let system = found.system {
      sound = NSSound(named: system)?.copy() as? NSSound
    }
    sound?.volume = volume.level
    return sound
  }

  private var rules = PeakSoundRules()
  /// The sounds as chosen, loaded once a choice and volume, and the one playing.
  private var loaded: [PeakSoundRules.Sound: (name: String, volume: PeakSoundVolume, sound: NSSound?)] = [:]
  private var playing: NSSound?
  /// When labels away will be gone, to sound their leave with no new picture.
  private var leaveCheck: Timer?

  private func sound(_ kind: PeakSoundRules.Sound) -> NSSound? {
    let name = kind == .enter ? Preferences.peakEnterSound : Preferences.peakLeaveSound
    let volume = Preferences.peakSoundVolume
    if let had = loaded[kind], had.name == name, had.volume == volume { return had.sound }
    let sound = Self.sound(named: name, volume: volume)
    loaded[kind] = (name, volume, sound)
    return sound
  }

  /// A live picture's labels: `entered`, labels came; `gone`, how many went for good. Nothing with Peak sounds off.
  func picture(entered: Bool, gone: Int) {
    guard Preferences.peakSounds else { return }
    let (enter, leave) = (sound(.enter), sound(.leave))
    guard
      let kind = rules.next(
        entered: entered, left: gone > 0, enter: enter?.duration, leave: leave?.duration,
        now: ProcessInfo.processInfo.systemUptime),
      let sound = kind == .enter ? enter : leave
    else { return }
    playing?.stop()
    sound.stop()
    sound.currentTime = 0
    play(sound)
    playing = sound
  }

  /// Plays a sound (tests note it instead, and play nothing).
  var play: (NSSound) -> Void = { $0.play() }

  /// A live picture of `view`'s: sounds for what came and went on it (`changes`), then a leave sounded for labels
  /// away once they're gone, if no new picture tells it first (`ScreenView.nextLabelGone`).
  func live(_ changes: PeakOverlay.LabelChanges, in view: ScreenView) {
    picture(entered: changes.entered, gone: changes.gone)
    watch(view)
  }

  /// No live picture sounds (a replay plays): no leave to come either.
  func stopWatching() {
    leaveCheck?.invalidate()
    leaveCheck = nil
  }

  private func watch(_ view: ScreenView) {
    stopWatching()
    guard let time = view.nextLabelGone else { return }
    leaveCheck = Timer.scheduledTimer(withTimeInterval: max(0.05, time.timeIntervalSinceNow), repeats: false) {
      [weak self, weak view] _ in
      MainActor.assumeIsolated {
        guard let self, let view else { return }
        self.picture(entered: false, gone: view.labelsGone())
        self.watch(view)
      }
    }
  }

  /// A sound played in Settings, as System Settings › Sound plays its choices: one chosen, one under the pointer in
  /// an open pop-up, or a play button's. The one before stops. None stops it too.
  private var preview: NSSound?
  func preview(_ name: String) {
    preview?.stop()
    preview = Self.sound(named: name)
    preview?.play()
  }
}
