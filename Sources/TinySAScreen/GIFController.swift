import AppKit
import SwiftUI
import TinySAKit

/// Record: GIFs of the analyzer's screen. A recording holds on to the seconds kept from before Record was pressed
/// (Settings › Recording), runs from ⌘R until it is stopped or has run as long as Settings lets it, and Stop opens the
/// editor with its GIF starting the lead-in set in Settings before Record, to trim it or take in more of the seconds
/// before; ⌥ Stop & Save saves that GIF as it is. GIFs go to the folder the editor's Save to has (`SaveFolder`).
@MainActor
final class GIFController {
  private let recorder: FrameRecorder
  /// Each frame taken so far stored, before a recording's clip is cut (the session stores frames off its reading).
  var drainFrames: () -> Void = {}
  private weak var window: NSWindow?
  private let view: ScreenView
  /// Where the picture comes from (the analyzer and its firmware, or the feeding program), kept in the GIF's comment.
  var source = ""
  /// Why no live picture comes (the window's note), or nil while it's live; and since when it hasn't come. A GIF never
  /// shows an old picture as if it were live: Record starts only from a live picture, and a GIF ends where it stopped.
  var notLive: (note: String, since: Date)?
  /// Whether the first picture is on its way: the app just opened, or the tinySA just found (`Status.why` nil).
  var pictureComing = true
  /// Record pressed before the first picture: waiting for it.
  private var startWait: Timer?
  /// Recording began, ticked or ended: for the toolbar and the menus.
  var onChange: (() -> Void)?
  /// A GIF written (saved, or copied as a file): its file, for the toolbar's link to it.
  var onMade: ((URL) -> Void)?
  /// A GIF began to be made to save or copy ("Saving…", "Copying…"), or none is in the making any more (nil): for the
  /// toolbar, whose link to the last GIF would open the one before it meanwhile.
  var onMaking: ((String?) -> Void)?

  /// The recording running: the recorder's, how long it may run, and how far before Record its GIF starts.
  private var recording: (id: UUID, longest: TimeInterval, leadIn: TimeInterval)?
  private var timer: Timer?
  /// The editors Stop opened, while they're open: one for each recording stopped, each in its own window.
  private var editors: [EditorWindow] = []
  /// GIFs being made and written, and what waits for them (quitting).
  private var saving = 0
  private var whenSaved: [() -> Void] = []
  private static let queue = DispatchQueue(label: "GIFs", qos: .userInitiated)

  init(recorder: FrameRecorder, window: NSWindow, view: ScreenView) {
    self.recorder = recorder
    self.window = window
    self.view = view
    Self.removeOldCopies()
  }

  var isRecording: Bool { recording != nil }
  var isEditing: Bool { !editors.isEmpty }
  /// How many stopped recordings wait in editors, not saved yet.
  var editorCount: Int { editors.count }
  /// An editor is the window in front: its ⌘S and ⌘C are its own.
  var isEditorKey: Bool { editors.contains { $0.window.isKeyWindow } }

  /// How long the recording has been running since Record was pressed.
  var elapsed: TimeInterval {
    guard let recording, let started = recorder.started(recording.id) else { return 0 }
    return Date().timeIntervalSince(started)
  }

  /// How long the recording's GIF is so far, as Stop & Save would save it: from the lead-in before Record (as far back
  /// as the seconds kept went) to now.
  var length: TimeInterval {
    guard let recording, let started = recorder.started(recording.id), let from = recorder.clipStart(recording.id)
    else { return 0 }
    return Date().timeIntervalSince(max(from, started.addingTimeInterval(-recording.leadIn)))
  }

  /// How far before Record the GIF starts, and the longest the recording runs after it: those of the recording
  /// running, or Settings' for the next.
  var leadIn: TimeInterval { recording?.leadIn ?? TimeInterval(Preferences.recordLeadIn) }
  var longest: TimeInterval { recording?.longest ?? TimeInterval(Preferences.recordLongest) }

  /// Record can start, with a picture to record or the first one on its way (editors open or not), or stop.
  var canRecord: Bool { isRecording || recorder.hasSnapshot || pictureComing }

  // MARK: Record

  /// What Stop does with the recording: opens the editor with it, or makes its GIF as it is, with the choices the
  /// last GIF was saved or copied with, and saves it (Stop & Save, ⌥) or copies it (Stop & Copy).
  enum Finish {
    case edit, save, copy
  }

  /// Record, or Stop: the editor opens, or the GIF is saved or copied as it is.
  func toggleRecording(_ finish: Finish = .edit) {
    if isRecording { stopRecording(finish) } else { startRecording() }
  }

  func startRecording() {
    guard recording == nil else { return }
    if !recorder.hasSnapshot, pictureComing { return startWithFirstPicture() }
    if let notLive {
      view.flash("Nothing to record. \(notLive.note)")
      return
    }
    guard recorder.hasSnapshot else {
      view.flash("Nothing to record yet. No picture from the tinySA.")
      return
    }
    let longest = TimeInterval(Preferences.recordLongest)
    let id = recorder.begin(before: TimeInterval(Preferences.keptSeconds), longest: longest)
    recording = (id, longest, TimeInterval(Preferences.recordLeadIn))
    let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    RunLoop.main.add(timer, forMode: .common)  // the time and the stop at the longest go on while a menu is open
    self.timer = timer
    onChange?()
  }

  /// Record pressed before the first picture, which comes a second or two after the window opens: the recording starts
  /// with it. The press did nothing (up to 1.9.0).
  private func startWithFirstPicture() {
    guard startWait == nil else { return }
    let until = Date().addingTimeInterval(10)
    let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
      MainActor.assumeIsolated {
        guard let self else { return timer.invalidate() }
        let over = Date() >= until
        guard over || self.recorder.hasSnapshot || !self.pictureComing else { return }
        timer.invalidate()
        self.startWait = nil
        if over { return self.view.flash("Nothing to record yet. No picture from the tinySA.") }
        self.startRecording()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    startWait = timer
  }

  private func tick() {
    if let recording, elapsed >= recording.longest {
      stopRecording(reachedLimit: true)
    } else {
      onChange?()
    }
  }

  /// Stops the recording and opens the editor with its GIF, or saves or copies that GIF as it is.
  func stopRecording(_ finish: Finish = .edit, reachedLimit: Bool = false) {
    guard let (id, longest, leadIn) = recording else { return }
    recording = nil
    timer?.invalidate()
    timer = nil
    let began = recorder.started(id) ?? Date()
    onChange?()
    drainFrames()
    guard let clip = recorder.end(id, at: notLive?.since ?? Date()) else {
      view.flash("Nothing was recorded. No picture came from the tinySA.")
      return
    }
    let trim = Trim(clip, began: began, leadIn: leadIn)
    let note =
      clip.ending.map { $0 + "." }
      ?? (reachedLimit
        ? "Recording stopped at \(TimeText.duration(longest)), the limit set in Settings › Recording." : nil)
    if finish != .edit || window == nil {
      // As the editor would start it: the choices the last GIF saved or copied from it kept.
      let choices = GIFChoices.kept()
      let options = choices.options(hasPeaks: clip.hasPeaks)
      let lead = note.map { $0 + " " } ?? ""
      if finish == .copy {
        copy(clip, trim: trim, options: options, hold: choices.hold, note: lead)
      } else {
        save(clip, trim: trim, options: options, hold: choices.hold, note: lead)
      }
    } else {
      edit(clip, began: began, trim: trim, note: note)
    }
  }

  // MARK: The editor

  private func edit(_ clip: Clip, began: Date, trim: Trim, note: String?) {
    let model = TrimModel(clip: clip, began: began, trim: trim)
    let editor = EditorWindow(model: model, note: note) { [weak self, weak model] action in
      guard let self, let model else { return }
      self.finishEditing(model, action)
    }
    editors.append(editor)
    onChange?()
    editor.show(over: window, nth: editors.count - 1)
    // Stopped by itself while another app is in front: the Dock icon bounces once.
    if !NSApp.isActive { NSApp.requestUserAttention(.informationalRequest) }
  }

  private func finishEditing(_ model: TrimModel, _ action: RecordingEditor.Action?) {
    guard let index = editors.firstIndex(where: { $0.model === model }) else { return }
    let editor = editors.remove(at: index)
    model.pause()
    #if STORE_EDITION
      model.stopChoosing()
    #endif
    editor.close()
    window?.makeKeyAndOrderFront(nil)
    onChange?()
    guard let action else { return }  // Cancel, or Delete: the choices made here aren't kept
    model.choices.keep()  // for the next GIF, the part it keeps aside
    let options = model.choices.options(hasPeaks: model.clip.hasPeaks)
    let hold = model.hold
    switch action {
    case .save: save(model.clip, trim: model.trim, options: options, hold: hold, note: keepFolder(model))
    case .copy: copy(model.clip, trim: model.trim, options: options, hold: hold)
    }
  }

  /// The folder Save to shows, kept for this GIF and the next (Stop & Save and screenshots too), made first when it's
  /// new; a note when it can't be made (the GIF then goes where the GIFs went before).
  private func keepFolder(_ model: TrimModel) -> String {
    guard model.folder != model.keptFolder else { return "" }  // as it was: the folder kept, followed when moved
    let access = Preferences.saveFolder.open()  // a folder typed in the one before
    defer { access.close() }
    let typed = SaveFolder.typed(model.folder)
    guard let url = typed.url, typed.canSave else { return "" }
    do {
      if typed.status == .new { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
      #if STORE_EDITION
        guard FolderPanel.opensHere else {
          keepInMain(url, model)
          return ""
        }
      #endif
      Preferences.saveFolder = try SaveFolder.chosen(url)
      return ""
    } catch {
      return "Couldn't create the folder \(url.lastPathComponent). \(error.localizedDescription) "
    }
  }

  #if STORE_EDITION
    /// In Liquid Glass, where only the app's main program can make a bookmark that lasts (`FolderHelper`): the folder is
    /// used at once, by its path and held open, and has its bookmark a moment later. A quit waits for it.
    private func keepInMain(_ url: URL, _ model: TrimModel) {
      if let picked = model.pickedFolder, picked.isAt(url) {
        Preferences.saveFolder = picked
        return
      }
      let held = [Preferences.saveFolder.open(), model.heldFolder]  // a folder typed may be in either
      let folder = SaveFolder.unkept(url)
      let passed = folder.isUsual ? nil : try? url.bookmarkData()
      Preferences.saveFolder = folder
      heldFolders = held
      guard let passed else { return }
      keeping += 1
      FolderHelper.ask(FolderRequest(.keep, folder: passed)) { [weak self] outcome in
        guard let self else { return }
        if case .folder(let kept) = outcome {
          if Preferences.saveFolder == folder { Preferences.saveFolder = kept }
        } else {
          AppDelegate.log.error("the folder chosen has no bookmark: it's known until the app quits")
        }
        self.keeping -= 1
        self.settled()
      }
    }

    /// The last folder's leave to be used, for GIFs and screenshots until it has its bookmark.
    private var heldFolders: [FolderAccess?] = []
  #endif

  #if DEBUG
    /// The editors' windows and models, for the demo's script.
    var editorWindows: [NSWindow] { editors.map(\.window) }
    var editorModels: [TrimModel] { editors.map(\.model) }
  #endif

  // MARK: Making GIFs

  /// The GIF's comment: where the picture came from, and when.
  private func comment(_ clip: Clip) -> String {
    let format = ISO8601DateFormatter()
    format.formatOptions = [.withInternetDateTime]
    format.timeZone = .current
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    return [
      source.isEmpty ? nil : source,
      "\(format.string(from: clip.start)) to \(format.string(from: clip.end))",
      Edition.name + (version.map { " \($0)" } ?? ""),
    ].compactMap { $0 }.joined(separator: " · ")
  }

  /// The GIF of the part of `clip` that `trim` keeps, its peak hold made again as `hold` says, on the queue (under a
  /// millisecond a frame).
  private func make(
    _ clip: Clip, trim: Trim, options: GIFOptions, hold: GIFHold,
    then finish: @escaping @MainActor (GIFResult?) -> Void
  ) {
    var options = options
    options.comment = comment(clip.part(trim))
    saving += 1
    Self.queue.async {
      let part = options.peaks == nil || !clip.hasPeaks ? clip.part(trim) : hold.apply(to: clip, trim: trim)
      let result = GIF.make(part, options: options)
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          finish(result)
          self.saved()
        }
      }
    }
  }

  private func saved() {
    saving -= 1
    if saving == 0 { onMaking?(nil) }
    settled()
  }

  /// Folders being kept by the app's main program (`keepInMain`).
  private var keeping = 0

  /// Once nothing is being saved, what waited for it.
  private func settled() {
    guard saving == 0, keeping == 0 else { return }
    let waiting = whenSaved
    whenSaved.removeAll()
    for done in waiting { done() }
  }

  /// Stops a recording and saves it, and saves the GIF each editor shows, then calls `done` once every GIF in the
  /// making is written: for quitting, so that no recording is lost to it.
  func finish(then done: @escaping () -> Void) {
    if isRecording { stopRecording(.save) }
    for editor in editors { finishEditing(editor.model, .save) }
    if saving == 0, keeping == 0 {
      done()
    } else {
      whenSaved.append(done)
    }
  }

  var isBusy: Bool { isRecording || !editors.isEmpty || saving > 0 || keeping > 0 }

  private func save(_ clip: Clip, trim: Trim, options: GIFOptions, hold: GIFHold, note: String = "") {
    view.flash(note + "Making the GIF…")
    onMaking?("Saving…")
    let start = clip.part(trim).start
    make(clip, trim: trim, options: options, hold: hold) { [weak self] result in
      guard let self else { return }
      do {
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        // Named now: another GIF may have been saved meanwhile.
        let saved = try Preferences.saveFolder.save(for: start, extension: "gif") {
          try result.data.write(to: $0, options: .atomic)
        }
        if let moved = saved.moved { Preferences.saveFolder = moved }
        self.view.flash(note + saved.note(size: Self.size(result.data.count)))
        self.onMade?(saved.url)
      } catch {
        self.view.flash("Couldn't save the GIF. \(error.localizedDescription)")
      }
    }
  }

  /// Copies the GIF as a file, as Finder does, which chats and mail take as an animated GIF; and as GIF data for apps
  /// that take images.
  private func copy(_ clip: Clip, trim: Trim, options: GIFOptions, hold: GIFHold, note: String = "") {
    view.flash(note + "Making the GIF…")
    onMaking?("Copying…")
    let start = clip.part(trim).start
    make(clip, trim: trim, options: options, hold: hold) { [weak self] result in
      guard let self else { return }
      do {
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        let folder = Self.copiesFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(SaveFolder.fileName(for: start))
        try result.data.write(to: url, options: .atomic)
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setData(result.data, forType: NSPasteboard.PasteboardType("com.compuserve.gif"))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
        self.view.flash(note + Self.copiedNote(bytes: result.data.count))
        self.onMade?(url)
      } catch {
        self.view.flash("Couldn't copy the GIF. \(error.localizedDescription)")
      }
    }
  }

  // MARK: Files

  /// What the picture says once a recording's GIF is copied, with its size (what a chat or an email will take).
  static func copiedNote(bytes: Int) -> String { "Recording copied (\(size(bytes)))." }

  static func size(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
  }

  /// Where copied GIFs are kept for the apps they're pasted into: a day.
  static var copiesFolder: URL { Integration.folder.appendingPathComponent("Copied GIFs", isDirectory: true) }

  private static func removeOldCopies() {
    let manager = FileManager.default
    guard
      let files = try? manager.contentsOfDirectory(
        at: copiesFolder, includingPropertiesForKeys: [.contentModificationDateKey])
    else { return }
    for file in files {
      let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
      if let modified, Date().timeIntervalSince(modified) > 86_400 { try? manager.removeItem(at: file) }
    }
  }
}

extension SaveFolder.Saved {
  /// What the window says once the file is written: where it went, and why not to the chosen folder when it didn't.
  func note(size: String? = nil) -> String {
    let usual =
      url.deletingLastPathComponent().resolvingSymlinksInPath().path
      == SaveFolder.usualURL.resolvingSymlinksInPath().path
    let file = url.lastPathComponent + (size.map { " (\($0))" } ?? "")
    if let instead { return "\(instead). Saved to \(SaveFolder.usualName): \(file)" }
    return "Saved to \(usual ? SaveFolder.usualName : folder): \(file)"
  }
}

/// How a GIF holds the peaks: each level for `seconds` (0: until cleared) all through it, however the window's hold
/// changed while it recorded; from the GIF's start with nothing held before (New peak capture) when `fresh`; its
/// `count` highest peaks, by `rule`.
struct GIFHold: Hashable, Sendable {
  var seconds: Int
  var fresh: Bool
  var count: Int
  var rule = PeakRule.standard

  var window: TimeInterval? { seconds > 0 ? TimeInterval(seconds) : nil }

  /// The part of `clip` that `trim` keeps, its hold made again so (from the whole recording, so that what was held
  /// before the GIF's start is there when the hold carries on).
  func apply(to clip: Clip, trim: Trim) -> Clip {
    clip.peaksReplayed(
      window: window, from: trim.start, fresh: fresh, count: count, rule: rule, passingOverMarkers: true)
      .part(trim)
  }

  /// The periods a GIF's hold can have, the longest last: a minute to five, a minute apart, and the entire recording
  /// (0, held as until cleared: Clear Peaks pressed while recording starts it over there still). Not the window's
  /// shorter ones, which flash past in a GIF played faster.
  static let choices = [60, 120, 180, 240, 300, 0]

  /// "1 min", "5 min", "Entire recording".
  static func name(_ seconds: Int) -> String {
    switch seconds {
    case 0: return "Entire recording"
    case ..<60: return "\(seconds) s"
    default: return "\(seconds / 60) min"
    }
  }

  /// As VoiceOver says it: "1 minute", "5 minutes", "Entire recording".
  static func spoken(_ seconds: Int) -> String {
    switch seconds {
    case 0: return "Entire recording"
    case 60: return "1 minute"
    default: return seconds < 60 ? "\(seconds) seconds" : "\(seconds / 60) minutes"
    }
  }
}

