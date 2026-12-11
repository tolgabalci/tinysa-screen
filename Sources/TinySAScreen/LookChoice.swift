import Foundation

/// Which of the app's two looks a launch has: the app's own (`Look`, on every macOS, light and dark) or macOS 26's,
/// Liquid Glass (`ToolbarLook.glass`), which the person turns on in Settings and which shows while the Mac is dark.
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

  /// macOS 26's look for this launch: Liquid Glass is on in Settings, the Mac is dark, and it can be had.
  static func wantsGlass(setting: Bool, macIsDark: Bool, canGlass: Bool) -> Bool {
    canGlass && setting && macIsDark
  }

  /// Whether this Mac can show macOS 26's look at all: macOS 26 or later.
  static var macHasGlass: Bool {
    if #available(macOS 26.0, *) { return true }
    return false
  }

  /// The Mac is in its dark appearance now, as System Settings › Appearance has it (Auto as it stands at the moment).
  static var macIsDark: Bool {
    #if DEBUG
      if let tried = ProcessInfo.processInfo.environment["TINYSA_SCREEN_MAC_APPEARANCE"] { return tried == "dark" }
    #endif
    return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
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

  /// Whether Settings offers Liquid Glass: the app can change between its looks here.
  static var offered: Bool {
    #if DEBUG
      if ProcessInfo.processInfo.environment["TINYSA_SCREEN_LOOK_OFFERED"] != nil { return true }
    #endif
    return otherCopy != nil
  }

  /// Whether the look wanted now isn't the running program's, so a restart would change it.
  static var restartChangesLook: Bool {
    guard otherCopy != nil else { return false }
    return wantsGlass(setting: Preferences.liquidGlass, macIsDark: macIsDark, canGlass: true) != runsGlassCopy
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
