import Foundation

/// The files the app shares with other programs (docs/INTEGRATION.md), or keeps for itself, by their folder.
/// How programs work with the app, feeding it, borrowing the analyzer and asking the open app, is in Feeding.swift and
/// ControlSocket.swift, which only the download has (`Edition`).
public enum Integration {
  /// The home folder the files are in (another one in tests).
  public internal(set) static var home = FileManager.default.homeDirectoryForCurrentUser
  #if DEBUG
    /// Another home folder for the files, for a debug build's checks with a stand-in feeder (TINYSA_SCREEN_HOME), which
    /// leave the real feeder and its analyzer alone.
    public static func useHome(_ folder: URL) { home = folder }
  #endif
  /// The app's own folder in the home folder's caches, which the store edition keeps in its container.
  public static var folder: URL { home.appendingPathComponent("Library/Caches/tinySA Screen", isDirectory: true) }
}
