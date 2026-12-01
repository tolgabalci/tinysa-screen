import AppKit

/// The menu bar: the app (settings), File (a screenshot, GIFs), Edit (copy the screenshot), View (sizes, control, the
/// presenter's pointer and pen, full screen), Band (the analyzer's span), Window (float on top), Help.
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
  /// Shown in place of the item before it while ⌥ is down.
  func alternate(_ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags) -> NSMenuItem {
    let alternate = item(title, action, key, modifiers)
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
    "tinySA Screen",
    [
      item("About tinySA Screen", #selector(AppDelegate.showAbout(_:))),
      .separator(),
      item("Settings…", #selector(AppDelegate.showSettings(_:)), ","),
      .separator(),
      item("Hide tinySA Screen", #selector(NSApplication.hide(_:)), "h"),
      item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
      item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
      .separator(),
      item("Quit tinySA Screen", #selector(NSApplication.terminate(_:)), "q"),
    ])
  _ = menu(
    "File",
    [
      item("Save Screenshot", #selector(AppDelegate.saveScreenshot(_:)), "s"),  // "to <the folder>" when shown
      .separator(),
      item("Record GIF", #selector(AppDelegate.toggleRecording(_:)), "r"),
      alternate("Stop and Save Recording", #selector(AppDelegate.stopAndSaveRecording(_:)), "r", [.command, .option]),
      .separator(),
      item("Close", #selector(NSWindow.performClose(_:)), "w"),
    ])
  _ = menu(
    "Edit",
    [
      // The text fields (a band's name) need these: AppKit's ⌘-keys reach them only through the menu.
      item("Undo", Selector(("undo:")), "z"),
      item("Redo", Selector(("redo:")), "z", [.command, .shift]),
      .separator(),
      item("Cut", #selector(NSText.cut(_:)), "x"),
      item("Copy Screenshot", #selector(AppDelegate.copy(_:)), "c"),
      item("Paste", #selector(NSText.paste(_:)), "v"),
      item("Select All", #selector(NSText.selectAll(_:)), "a"),
    ])
  _ = menu(
    "View",
    [
      item("Actual Size", #selector(AppDelegate.actualSize(_:)), "1"),
      item("Double Size", #selector(AppDelegate.doubleSize(_:)), "2"),
      item("Triple Size", #selector(AppDelegate.tripleSize(_:)), "3"),
      .separator(),
      item("Control the tinySA by Clicking", #selector(AppDelegate.toggleControl(_:)), "k"),
      item("Back to the tinySA's Main Screen", #selector(AppDelegate.escape(_:)), "\u{1b}", []),
      item("Take the tinySA Back…", #selector(AppDelegate.takeBack(_:)), ""),
      item("Keep the tinySA to Myself", #selector(AppDelegate.toggleKeep(_:)), ""),
      item("Pointer", #selector(AppDelegate.togglePointer(_:)), "l"),
      item("Pen", #selector(AppDelegate.togglePen(_:)), "d"),
      item("Replay", #selector(AppDelegate.toggleReplay(_:)), "\u{8}", []),
      .separator(),
      item("Peak Hold", #selector(AppDelegate.togglePeakHold(_:)), "p", [.command, .option]),
      item("Clear Peak Hold", #selector(AppDelegate.clearPeakHold(_:)), "\u{8}", [.command, .option]),
      submenu(
        "Hold Peaks For",
        Preferences.peakWindows.map { seconds in
          let choice = item(SettingsView.holdingTitle(seconds), #selector(AppDelegate.setPeakWindow(_:)))
          choice.tag = seconds
          return choice
        }),
      .separator(),
      // Filled by the trace controller: each of the analyzer's traces, and Reset Traces.
      submenu("Traces", []),
      .separator(),
      item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
    ])
  // Filled by the band controller each time it opens.
  _ = menu("Band", [])
  let window = menu(
    "Window",
    [
      item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
      item("Zoom", #selector(NSWindow.performZoom(_:))),
      item("Float on Top", #selector(AppDelegate.toggleFloatOnTop(_:))),
      .separator(),
      item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
    ])
  let help = menu(
    "Help",
    [
      item("tinySA Screen on GitHub", #selector(AppDelegate.openRepository(_:))),
      item("Working with Other Programs", #selector(AppDelegate.openIntegrationGuide(_:))),
    ])
  NSApp.windowsMenu = window
  NSApp.helpMenu = help
  return bar
}

if CommandLineTool.isAsked(CommandLine.arguments) {
  exit(CommandLineTool.run(CommandLine.arguments))
}

#if DEBUG
  if MainActor.assumeIsolated({ EditorDemo.runIfAsked() }) { exit(0) }
#endif

MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  // Drawing the README's pictures, the app shows nothing: no window, no icon in the Dock.
  app.setActivationPolicy(AppDelegate.neverShown ? .prohibited : .regular)
  app.mainMenu = makeMenuBar()

  // Quit as from the menu on `kill` or Control-C too, so the analyzer's live screen is turned off: left on, it would go
  // on sending to no one, and the next program to open the analyzer would find its console full of it.
  let quitSignals = [SIGTERM, SIGINT, SIGHUP].map { number -> DispatchSourceSignal in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { NSApp.terminate(nil) }
    source.resume()
    return source
  }

  app.run()
  withExtendedLifetime((delegate, quitSignals)) {}
}
