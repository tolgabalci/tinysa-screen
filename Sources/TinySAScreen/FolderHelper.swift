import AppKit
import TinySAKit

/// The GIF editor's folder panel, made here and nowhere else.
@MainActor
enum FolderPanel {
  /// Whether this program may show it. In the store edition's sandbox the copy with macOS 26's look isn't signed to, and
  /// AppKit then opens nothing: the app's main program shows it for that copy (`FolderHelper`).
  static var opensHere: Bool { !(SaveFolder.scoped && LookChoice.runsGlassCopy) }

  static func make(at start: URL) -> NSOpenPanel {
    assert(opensHere, "this copy can't show a panel: ask FolderHelper")
    let panel = NSOpenPanel()
    panel.title = "Choose a Folder"
    panel.message = "Choose a folder for the GIF. It's also used for later GIFs and screenshots."
    panel.prompt = "Choose"
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    panel.directoryURL = start
    return panel
  }
}

#if STORE_EDITION
  /// What the store edition's copy in Liquid Glass can't do about folders, done by the app's main program: that copy is
  /// signed to go on in the main program's sandbox and for nothing of its own, so it can use a folder kept and can't ask
  /// for one or keep one. It leaves a request in the app's container (`FolderDesk`) and starts the app once more. That
  /// one starts as the main program, finds the request before it would hand over to the other look, answers it and
  /// quits: it has no window but the panel, no session, and never opens the tinySA's port.
  @MainActor
  final class FolderHelper {
    enum Outcome {
      case folder(SaveFolder)
      case cancelled
      /// The main program didn't start, or couldn't keep the folder.
      case failed
    }

    static var desk: FolderDesk {
      FolderDesk(
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
          .appendingPathComponent("Folder Requests", isDirectory: true))
    }

    /// How long the main program has to start, on however busy a Mac.
    static let startsWithin: TimeInterval = 30

    // MARK: Asking, in Liquid Glass

    private let request: FolderRequest
    private var then: ((Outcome) -> Void)?
    private var hold: FolderDesk.Hold?
    private var began = Date()
    private var couldntStart = false
    private var timer: Timer?

    /// The one asked now and the ones after it, one at a time.
    private static var asked: [FolderHelper] = []
    static var isPicking: Bool { asked.contains { $0.request.kind == .pick && $0.then != nil } }

    private init(_ request: FolderRequest, then: @escaping (Outcome) -> Void) {
      self.request = request
      self.then = then
    }

    /// Asks, and calls `then` once with what came of it.
    @discardableResult
    static func ask(_ request: FolderRequest, then: @escaping (Outcome) -> Void) -> FolderHelper {
      let helper = FolderHelper(request, then: then)
      asked.append(helper)
      if asked.count == 1 { helper.begin() }
      return helper
    }

    private func begin() {
      guard then != nil else { return finish(.cancelled) }
      guard LookChoice.programsFolder != nil else { return finish(.failed) }  // no app to start, as in a test
      began = Date()
      do { hold = try Self.desk.post(request) } catch {
        AppDelegate.log.error("couldn't ask for a folder: \(error.localizedDescription, privacy: .public)")
        return finish(.failed)
      }
      let configuration = NSWorkspace.OpenConfiguration()
      configuration.createsNewApplicationInstance = true
      configuration.activates = request.kind == .pick
      configuration.addsToRecentItems = false
      configuration.promptsUserIfNeeded = false
      NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
        // One that has answered and quit already may be told as an error too: only a request not taken has failed.
        guard error != nil else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.couldntStart = true } }
      }
      let timer = Timer(timeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { self.look() } }
      RunLoop.main.add(timer, forMode: .common)
      self.timer = timer
    }

    private func look() {
      let desk = Self.desk
      if desk.isWaiting {
        guard couldntStart || Date().timeIntervalSince(began) > Self.startsWithin else { return }
        // Not taken. One that starts after all takes a request for nothing, and quits: it mustn't open as the app.
        if then != nil, let withdrawn = try? desk.post(FolderRequest(.nothing)) { Self.late = withdrawn }
        return finish(.failed)
      }
      if let answer = desk.answer(to: request.id) {
        return finish(answer.folder.map { .folder($0) } ?? (request.kind == .pick ? .cancelled : .failed))
      }
      guard !desk.helperIsThere else { return }
      // Gone. Its answer may have come between the two looks.
      if let folder = desk.answer(to: request.id)?.folder { return finish(.folder(folder)) }
      finish(request.kind == .pick ? .cancelled : .failed)
    }

    /// The lock on the last request withdrawn.
    private static var late: FolderDesk.Hold?

    private func finish(_ outcome: Outcome) {
      timer?.invalidate()
      timer = nil
      hold = nil
      let then = then
      self.then = nil
      Self.asked.removeAll { $0 === self }
      then?(outcome)
      Self.asked.first.map { if $0.timer == nil { $0.begin() } }
    }

    /// No answer is wanted any more, as when the editor closes: the panel goes. Before the main program has the request,
    /// it's one for nothing instead.
    func cancel() {
      guard then != nil else { return }
      then = nil
      guard timer != nil else { return }  // still behind another: `begin` drops it
      if Self.desk.isWaiting, let withdrawn = try? Self.desk.post(FolderRequest(.nothing)) {
        hold = withdrawn  // until it's taken
      } else {
        hold = nil
      }
    }

    // MARK: Answering, in the main program

    /// As the app starts, before it would hand over to its other look: a request answered, if a running program left
    /// one. False when there's none, and the app starts as usual.
    static func runIfAsked() -> Bool {
      guard !LookChoice.runsGlassCopy, LookChoice.programsFolder != nil else { return false }
      let desk = desk
      guard let taken = desk.take() else { return false }
      switch taken.request.kind {
      case .nothing: break
      case .keep: try? desk.answer(taken, with: taken.request.folder.flatMap(kept))
      case .pick: pick(taken, desk)
      }
      return true
    }

    /// A folder the other program passed on, with a bookmark that lasts.
    static func kept(_ passed: Data) -> SaveFolder? {
      var stale = false
      guard
        let url = try? URL(
          resolvingBookmarkData: passed, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &stale)
      else { return nil }
      let access = FolderAccess.dropped(url)
      defer { access.close() }
      return try? SaveFolder.chosen(url)
    }

    /// The panel, over the editor's window: the app's one window here, with no icon in the Dock.
    private static func pick(_ taken: FolderDesk.Taken, _ desk: FolderDesk) {
      let app = NSApplication.shared
      app.setActivationPolicy(.accessory)
      app.appearance = NSAppearance(named: .darkAqua)  // as Liquid Glass's windows, which it's shown for
      let panel = FolderPanel.make(at: URL(fileURLWithPath: taken.request.start ?? "/", isDirectory: true))
      panel.level = .modalPanel
      panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
      let watch = Timer(timeInterval: 0.3, repeats: true) { _ in
        if !taken.isWanted { exit(0) }  // the editor closed, or the app quit
      }
      RunLoop.main.add(watch, forMode: .common)
      DispatchQueue.main.async {
        app.activate(ignoringOtherApps: true)
        panel.begin { response in
          try? desk.answer(taken, with: response == .OK ? panel.url.flatMap { try? SaveFolder.chosen($0) } : nil)
          exit(0)
        }
        if let over = taken.request.over {
          panel.setFrameOrigin(
            NSPoint(x: over.midX - panel.frame.width / 2, y: over.midY - panel.frame.height / 2))
        }
      }
      app.run()
    }
  }
#endif
