import AppKit
import TinySAKit

/// The peaks' sounds (Settings › Peaks › Peak enter sound and Peak leave sound): played as labels come and go on the
/// live picture, never in Replay or a recording, at the Mac's volume, when to play decided by `PeakSoundRules`.
///
/// The sounds are the Mac's own, played by name, and any short WAV, AIFF or CAF file put in the app's
/// Resources/Sounds, named by its file name, which `scripts/build-app.sh` copies from the repository's
/// Resources/Sounds.
@MainActor
final class PeakSounds {
  static let shared = PeakSounds()

  /// The Mac's own sounds, as System Settings › Sound lists them.
  static let system = [
    "Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine",
    "Tink",
  ]
  /// The extensions of the sound files the app takes.
  static let fileTypes: Set<String> = ["wav", "aif", "aiff", "caf"]

  /// The app's own sounds: the files in its Resources/Sounds, by name, sorted.
  static var bundled: [(name: String, url: URL)] {
    guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Sounds"),
      let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    else { return [] }
    return files.filter { fileTypes.contains($0.pathExtension.lowercased()) }
      .map { ($0.deletingPathExtension().lastPathComponent, $0) }
      .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  /// A sound by its name, the app's own before the Mac's; nil for none or a name not found.
  static func sound(named name: String) -> NSSound? {
    guard !name.isEmpty else { return nil }
    if let file = bundled.first(where: { $0.name == name }) { return NSSound(contentsOf: file.url, byReference: true) }
    return (NSSound(named: name)?.copy() as? NSSound)
  }

  private var rules = PeakSoundRules()
  /// The sounds as chosen, loaded once a choice, and the one playing.
  private var loaded: [PeakSoundRules.Sound: (name: String, sound: NSSound?)] = [:]
  private var playing: NSSound?
  /// When labels away will be gone, to sound their leave with no new picture.
  private var leaveCheck: Timer?

  private func sound(_ kind: PeakSoundRules.Sound) -> NSSound? {
    let name = kind == .enter ? Preferences.peakEnterSound : Preferences.peakLeaveSound
    if let had = loaded[kind], had.name == name { return had.sound }
    let sound = Self.sound(named: name)
    loaded[kind] = (name, sound)
    return sound
  }

  /// A live picture's labels: `entered`, labels came; `gone`, how many went for good.
  func picture(entered: Bool, gone: Int) {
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
    sound.play()
    playing = sound
  }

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

  /// A choice in Settings, played as System Settings › Sound plays its choices.
  private var preview: NSSound?
  func preview(_ name: String) {
    preview?.stop()
    preview = Self.sound(named: name)
    preview?.play()
  }
}
