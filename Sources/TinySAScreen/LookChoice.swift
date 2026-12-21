import AppKit

/// Which of the app's two looks a launch has: the app's own (`Look`, on every macOS, light or dark as Settings ›
/// Appearance says) or macOS 26's, Liquid Glass (`ToolbarLook.glass`), which Settings turns on or off and which is
/// always dark.
///
/// macOS gives a program the look of the SDK its file says it was built with, once, as it starts: glass in every
/// control, title bar and menu, or in none. Nothing can change that while the program runs, and no window or control
/// can opt out. So the app holds the program twice (`scripts/build-app.sh`): `tinysa-screen`, which says macOS 13's
/// SDK and has the app's own look everywhere, and beside it `tinysa-screen-glass`, the same program saying the SDK it
/// was really built with. As the app starts, before anything of AppKit's is asked for, the copy that's running hands
/// over to the other one if the other's look is the one wanted (`handOver`): the same process, so the Dock, the
/// window's place and the settings are the same. A change of the setting takes a restart (`AppDelegate.restart`).
///
/// A program outside an app, as a debug build is, never hands over: it has the look its file says.
enum LookChoice {
  /// The name of the copy with macOS 26's look, beside the app's own program.
  static let glassCopy = "tinysa-screen-glass"
  /// The app's own program, which has the app's own look.
  static let ownCopy = "tinysa-screen"

  /// Whether the running program is the copy with macOS 26's look.
  static var runsGlassCopy: Bool { (ToolbarLook.builtWithSDK ?? 0) >= 26 }

  /// macOS 26's look for this launch: Liquid Glass is on in Settings, and it can be had.
  static func wantsGlass(setting: Bool, canGlass: Bool) -> Bool { canGlass && setting }

  /// Whether this Mac can show macOS 26's look at all: macOS 26 or later.
  static var macHasGlass: Bool {
    if #available(macOS 26.0, *) { return true }
    return false
  }

  /// The folder the running program's file is in, if that's an app's (`…/Contents/MacOS`).
  static var programsFolder: URL? {
    var size = UInt32(MAXPATHLEN)
    var buffer = [CChar](repeating: 0, count: Int(size))
    guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
    let folder = URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath().deletingLastPathComponent()
    let parts = folder.pathComponents
    guard parts.count >= 3, parts[parts.count - 1] == "MacOS", parts[parts.count - 2] == "Contents",
      parts[parts.count - 3].hasSuffix(".app")
    else { return nil }
    return folder
  }

  /// The other copy's file, where the app has both and this Mac has macOS 26's look.
  static var otherCopy: URL? {
    guard macHasGlass, let folder = programsFolder else { return nil }
    let other = folder.appendingPathComponent(runsGlassCopy ? ownCopy : glassCopy)
    return FileManager.default.isExecutableFile(atPath: other.path) ? other : nil
  }

  /// Whether Settings offers Liquid Glass: the app can change between its looks here. Elsewhere it has its own look
  /// alone, whatever the setting says.
  static var offered: Bool {
    #if DEBUG
      if ProcessInfo.processInfo.environment["TINYSA_SCREEN_LOOK_OFFERED"] != nil { return true }
    #endif
    return otherCopy != nil
  }

  /// Whether the look wanted now isn't the running program's, so a restart would change it.
  static var restartChangesLook: Bool {
    guard otherCopy != nil else { return false }
    return wantsGlass(setting: Preferences.liquidGlass, canGlass: true) != runsGlassCopy
  }

  /// Set for the copy handed over to, so it never hands back: one hand-over a launch.
  private static let handedOver = "TINYSA_SCREEN_LOOK_HANDED_OVER"

  /// As the app starts: the other copy in this one's place, if its look is the one wanted. Returns if this copy is
  /// the right one, there's no other, or the hand-over failed (this copy's look then).
  static func handOver() {
    let already = getenv(handedOver) != nil
    unsetenv(handedOver)  // not for the programs the app starts
    guard !already, restartChangesLook, let other = otherCopy else { return }
    setenv(handedOver, "1", 1)
    var arguments = CommandLine.arguments.map { strdup($0) }
    arguments[0] = strdup(other.path)
    arguments.append(nil)
    execv(other.path, arguments)
    // Still here: it couldn't be started.
    unsetenv(handedOver)
    for argument in arguments { free(argument) }
  }
}

/// Settings › Appearance: the app's windows light, dark, or as the Mac is (System Settings › Appearance). It's the
/// app's own look that follows it, at once and as the Mac changes. Liquid Glass is always dark.
enum AppAppearance: String, CaseIterable {
  case system, light, dark

  /// Its name in Settings.
  var name: String {
    switch self {
    case .system: "System"
    case .light: "Light"
    case .dark: "Dark"
    }
  }

  /// What the app's appearance is set to for it: nothing for the Mac's own.
  var appearance: NSAppearance? {
    switch self {
    case .system: nil
    case .light: NSAppearance(named: .aqua)
    case .dark: NSAppearance(named: .darkAqua)
    }
  }

  /// What the app wears: dark in Liquid Glass, else as chosen.
  static func worn(chosen: AppAppearance, glass: Bool) -> AppAppearance { glass ? .dark : chosen }

  /// The app's appearance set as Settings has it now, every window following at once.
  @MainActor
  static func apply() {
    NSApp.appearance = worn(chosen: Preferences.appearance, glass: ToolbarLook.glass).appearance
    MacAppearance.record()
  }
}

/// Whether the Mac is light now (System Settings › Appearance), for what's asked off the main thread, as a program's
/// GIF with the window's theme is. The app keeps AppKit's answer as it changes while it follows the Mac, which holds
/// under the Mac's Auto too. The command line, with no app, reads the Mac's setting.
enum MacAppearance {
  private static let lock = NSLock()
  nonisolated(unsafe) private static var known: Bool?
  @MainActor private static var watch: NSKeyValueObservation?

  static var isLight: Bool {
    lock.withLock { known } ?? (UserDefaults.standard.string(forKey: "AppleInterfaceStyle") != "Dark")
  }

  /// Keeps the answer from now on, as the Mac changes.
  @MainActor
  static func follow() {
    record()
    watch = NSApp.observe(\.effectiveAppearance) { _, _ in MainActor.assumeIsolated { record() } }
  }

  /// AppKit's answer now, while the app follows the Mac: with a theme of its own the app's appearance isn't the Mac's.
  @MainActor
  static func record() {
    guard let app = NSApp, app.appearance == nil else { return }
    let light = !Look.isDark(app.effectiveAppearance)
    lock.withLock { known = light }
  }
}
