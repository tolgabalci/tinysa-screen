import Foundation

/// Up to 1.8.2 the download was "tinySA Screen.app". Set-ups that name that path (an AI app's, a link to the command
/// line, a script) keep working through a hidden link there to the app as it's called now. Homebrew's cask makes the
/// same link as it upgrades, and takes it away as it uninstalls (packaging/homebrew/tinysa-screen.rb).
public enum OldPath {
  public static let name = "tinySA Screen.app"

  /// Makes the link beside the app, where nothing is there yet: never in place of the version before, or of the
  /// store edition, which has that name. Only for an app under its own name in an Applications folder.
  /// - Returns: whether it was made.
  @discardableResult
  public static func link(
    to app: URL, folders: [URL] = applications
  ) -> Bool {
    let folder = app.deletingLastPathComponent()
    guard app.lastPathComponent == Edition.download.name + ".app",
      folders.contains(where: { $0.standardizedFileURL.path == folder.standardizedFileURL.path })
    else { return false }
    let old = folder.appendingPathComponent(name).path
    var there = stat()
    guard lstat(old, &there) != 0, errno == ENOENT, symlink(app.path, old) == 0 else { return false }
    lchflags(old, UInt32(UF_HIDDEN))
    return true
  }

  public static let applications = [
    URL(fileURLWithPath: "/Applications"),
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications"),
  ]
}
