import Foundation

@testable import TinySAScreen

/// The name for settings of a test's own, as `UserDefaults(suiteName:)` takes it: a path makes them a file in the run's
/// temporary folder (`TestSettings`), which goes as the run ends. A plain name leaves an empty file in the user's
/// Preferences after each run, the domain removed or not.
func ownSettings() -> String {
  _ = Preferences.defaults  // makes the folder, and removes it as the run ends
  return NSTemporaryDirectory() + "tinysa-screen-tests-\(getpid())/\(UUID().uuidString)"
}
