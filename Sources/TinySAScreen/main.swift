import AppKit
import TinySAKit

/// The menu bar: the app (settings), File (a screenshot, GIFs), Edit (copy the screenshot), View (sizes, control, the
/// presenter's pointer and pen, the peaks, Max Decay, the waterfall and traces, full screen), Band (the analyzer's span), Window
/// (float on top), Help. The shortcuts the window's menus and tooltips show too are `Shortcut`'s.
@MainActor
func makeMenuBar() -> NSMenu {
  let bar = NSMenu()

  func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
    let menu = NSMenu(title: title)
    items.forEach(menu.addItem)
    let holder = NSMenuItem()
    holder.submenu = menu
    bar.addItem(holder)
    return menu
  }
  func item(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command)
    -> NSMenuItem
  {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
    item.keyEquivalentModifierMask = modifiers
    return item
  }
  /// One of the shortcuts the window's menus and tooltips show too.
  func item(_ title: String, _ action: Selector, _ shortcut: Shortcut) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
    shortcut.apply(to: item)
    return item
  }
  /// Shown in place of the item before it while ⌥ is down.
  func alternate(_ title: String, _ action: Selector, _ shortcut: Shortcut) -> NSMenuItem {
    let alternate = item(title, action, shortcut)
    alternate.isAlternate = true
    return alternate
  }
  func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
    let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    let menu = NSMenu(title: title)
    items.forEach(menu.addItem)
    holder.submenu = menu
    return holder
  }

  _ = menu(
    Edition.name,
    [
      item("About \(Edition.name)", #selector(AppDelegate.showAbout(_:))),
      .separator(),
      item("Settings…", #selector(AppDelegate.showSettings(_:)), .settings),
      .separator(),
      item("Hide \(Edition.name)", #selector(NSApplication.hide(_:)), .hide),
      item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), .hideOthers),
      item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
      .separator(),
      item("Quit \(Edition.name)", #selector(NSApplication.terminate(_:)), .quit),
    ])
  _ = menu(
    "File",
    [
      // "Save Screenshot to <the folder>" when shown.
      item("Save Screenshot", #selector(AppDelegate.saveScreenshot(_:)), .saveScreenshot),
      .separator(),
      item("Record GIF", #selector(AppDelegate.toggleRecording(_:)), .record),
      alternate("Stop & Save Recording", #selector(AppDelegate.stopAndSaveRecording(_:)), .stopAndSave),
      // "Stop & Copy Recording" while one is running, else "Copy Last Recording", when shown.
      item("Copy Recording", #selector(AppDelegate.stopAndCopyRecording(_:)), .stopAndCopy),
      item("Open Last Recording", #selector(AppDelegate.openLastGIF(_:)), .openLastRecording),
      .separator(),
      item("Close", #selector(NSWindow.performClose(_:)), .close),
    ])
  _ = menu(
    "Edit",
    [
      // The text fields (a band's name) need these: AppKit's ⌘-keys reach them only through the menu.
      item("Undo", Selector(("undo:")), .undo),
      item("Redo", Selector(("redo:")), .redo),
      .separator(),
      item("Cut", #selector(NSText.cut(_:)), .cut),
      // "Copy 3 Rows" while rows of the side list are highlighted, else "Copy Screenshot", when shown.
      item("Copy Screenshot or Rows", #selector(AppDelegate.copy(_:)), .copyScreenshot),
      item("Paste", #selector(NSText.paste(_:)), .paste),
      item("Select All", #selector(NSText.selectAll(_:)), .selectAll),
    ])
  // For the programs that use the tinySA through the app, which the store edition has none of (`Edition`).
  #if STORE_EDITION
    let sharing: [NSMenuItem] = []
    let guides: [NSMenuItem] = []
  #else
    let sharing = [
      item("Take the tinySA Back…", #selector(AppDelegate.takeBack(_:)), ""),
      item("Keep the tinySA to Myself", #selector(AppDelegate.toggleKeep(_:)), ""),
    ]
    let guides = [item("Working with Other Programs", #selector(AppDelegate.openIntegrationGuide(_:)))]
  #endif
  _ = menu(
    "View",
    [
      item("Actual Size", #selector(AppDelegate.actualSize(_:)), .actualSize),
      item("Double Size", #selector(AppDelegate.doubleSize(_:)), .doubleSize),
      item("Triple Size", #selector(AppDelegate.tripleSize(_:)), .tripleSize),
      .separator(),
      item("Send Clicks to the tinySA", #selector(AppDelegate.toggleControl(_:)), .sendClicks),
      item("Back to the tinySA's Main Screen", #selector(AppDelegate.escape(_:)), .escape),
    ] + sharing + [
      item("Pointer", #selector(AppDelegate.togglePointer(_:)), .pointer),
      item("Pen", #selector(AppDelegate.togglePen(_:)), .pen),
      item("Replay", #selector(AppDelegate.toggleReplay(_:)), .replay),
      .separator(),
      item("Peak Hold", #selector(AppDelegate.togglePeakHold(_:)), .peakHold),
      // The Peaks menu's choices, its keys working from here.
      submenu("Peaks", AppDelegate.peaksItems()),
      item("Clear Peaks", #selector(AppDelegate.clearPeakHold(_:)), .clearPeaks),
      item("Larger Text", #selector(AppDelegate.largerListText(_:)), .largerText),
      {
        // ⌘= as well as ⌘+, as every Mac app takes it, unlisted.
        let equals = item("Larger Text", #selector(AppDelegate.largerListText(_:)), .largerTextEquals)
        equals.isHidden = true
        equals.allowsKeyEquivalentWhenHidden = true
        return equals
      }(),
      item("Smaller Text", #selector(AppDelegate.smallerListText(_:)), .smallerText),
      {
        let holder = submenu(
          "Hold Peaks For",
          Preferences.peakWindows.map { seconds in
            let choice = item(SettingsView.holdingTitle(seconds), #selector(AppDelegate.setPeakWindow(_:)))
            choice.tag = seconds
            choice.toolTip = SettingsView.peakHoldTimeTip
            return choice
          })
        holder.toolTip = SettingsView.peakHoldTimeTip
        return holder
      }(),
      .separator(),
      item("Max Decay", #selector(AppDelegate.toggleMaxDecay(_:)), .maxDecay),
      item("Waterfall", #selector(AppDelegate.toggleWaterfall(_:)), .waterfall),
      item("Reset tinySA Setup", #selector(AppDelegate.resetSetup(_:)), .reset),
      // Filled by the trace controller: each of the analyzer's traces, and Reset tinySA Setup.
      submenu("Traces", []),
      .separator(),
      item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), .fullScreen),
    ])
  // Filled by the band controller each time it opens.
  _ = menu("Band", [])
  let window = menu(
    "Window",
    [
      item("Minimize", #selector(NSWindow.performMiniaturize(_:)), .minimize),
      item("Zoom", #selector(NSWindow.performZoom(_:))),
      item("Float on Top", #selector(AppDelegate.toggleFloatOnTop(_:))),
      .separator(),
      item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
    ])
  let help = menu(
    "Help",
    [
      item("Keyboard Shortcuts", #selector(AppDelegate.showKeyboardShortcuts(_:))),
      .separator(),
      item("\(Edition.name) on GitHub", #selector(AppDelegate.openRepository(_:))),
    ] + guides)
  NSApp.windowsMenu = window
  NSApp.helpMenu = help
  return bar
}

// The held line as Settings › Peaks has it, for the window, GIFs and programs' pictures alike (`PeakHold.flatLine`).
PeakHold.flatLine = Preferences.lineAtPeakMinimum
// Allow label overflow as Settings › Peaks has it (`LabelRoom`).
PeakOverlay.roomAbove = Preferences.allowLabelOverflow && !PeakOverlay.roomRefused

#if !STORE_EDITION
  if CommandLineTool.isAsked(CommandLine.arguments) {
    exit(CommandLineTool.run(CommandLine.arguments))
  }
#endif

#if STORE_EDITION
  // A command, as an AI app set up with the download's path would start it with: there's no command line in here, and
  // opening the window for it would be a surprise.
  if CommandLine.arguments.dropFirst().first.map({ !$0.hasPrefix("-") }) ?? false {
    FileHandle.standardError.write(Data("\(Edition.name) from the App Store has no command line.\n".utf8))
    exit(2)
  }

  // Started by the copy in Liquid Glass to show a folder panel, or keep a folder, for it.
  if MainActor.assumeIsolated({ FolderHelper.runIfAsked() }) { exit(0) }
#endif

// The app's other copy in this one's place, if its look is the one wanted (`LookChoice`): before anything of AppKit's.
LookChoice.handOver()

#if DEBUG
  if MainActor.assumeIsolated({ EditorDemo.runIfAsked() }) { exit(0) }
#endif

MainActor.assumeIsolated {
  // The first to ask for the app, so it's a TinySAApplication: a quit settles the window's questions first.
  let app = TinySAApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  (app as? TinySAApplication)?.beforeQuitting = { [weak delegate] in
    for answered in delegate?.quitQuestions.answerBeforeQuitting(otherSheetsOn: NSApp.windows) ?? [] {
      AppDelegate.log.notice("for a quit, \(answered, privacy: .public)")
    }
  }
  // Drawing the README's pictures, the app shows nothing: no window, no icon in the Dock.
  app.setActivationPolicy(AppDelegate.neverShown ? .prohibited : .regular)
  app.mainMenu = makeMenuBar()

  // Quit as from the menu on `kill` or Control-C too, so the analyzer's live screen is turned off: left on, it would go
  // on sending to no one, and the next program to open the analyzer would find its console full of it. Asked from the
  // run loop, as the menu's Quit is, not from this main-queue block: while the quit waits for the quit question's
  // answer, AppKit would hold the main queue, and with it the news that the last program has gone.
  let quitSignals = [SIGTERM, SIGINT, SIGHUP].map { number -> DispatchSourceSignal in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler {
      NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0, inModes: [.common])
    }
    source.resume()
    return source
  }

  app.run()
  withExtendedLifetime((delegate, quitSignals)) {}
}
