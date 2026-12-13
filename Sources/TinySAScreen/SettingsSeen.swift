import Foundation

/// Whether the app's settings changed, each time anything in the Mac's defaults did.
///
/// `UserDefaults.didChangeNotification` comes for every key, AppKit's own among them. AppKit saves the window's frame
/// ("NSWindow Frame tinySA Screen") at every step of a drag by the title bar, about ten times a second, and each one
/// ran the whole of the app's settings handler: the peak hold, the side list and the toolbar fitted again, in the
/// middle of the window's move. Keys that begin with NS are AppKit's, and none of the app's does. The window's place
/// on its screen (`WindowPlace.key`), saved as each move ends, is the app's but no setting either.
struct SettingsSeen {
  private var last: NSDictionary?

  /// What the app keeps for the next launch, not settings: the window's place, saved at the end of every move, and the
  /// holds' levels, written as they step.
  static let memory: Set<String> = [WindowPlace.key, Preferences.Key.referenceHeld, Preferences.Key.attenuationHeld]

  /// The settings the app follows, out of all of them.
  static func own(_ all: [String: Any]) -> NSDictionary {
    all.filter { !$0.key.hasPrefix("NS") && !Self.memory.contains($0.key) } as NSDictionary
  }

  /// Whether `all` differs from the settings as they were the last time, AppKit's own keys aside. The first time,
  /// they do.
  mutating func changed(_ all: [String: Any]) -> Bool {
    let own = Self.own(all)
    defer { last = own }
    guard let last else { return true }
    return !last.isEqual(own)
  }
}
