/// The app's two editions, built from the same code. This is the one place that says which one a build is and what
/// it's called: the window's title, the menus, the messages, Settings, the About box and the command line take the name
/// from here, and the build scripts read it from here too (`scripts/edition.sh`), so keep a case to a line.
///
/// - `download`: the app on GitHub and Homebrew, with the command line, the MCP server and all that lets other programs
///   work with it (docs/INTEGRATION.md).
/// - `store`: the app on the Mac App Store (built with -DSTORE_EDITION by `scripts/build-store.sh`). It's in Apple's
///   sandbox, and holds nothing of what other programs work with it through.
///
/// What programs know the app by stays as it is whatever the name: `Integration.ownName`, the folders' names, the
/// settings' keys, the log's subsystem and the `tinysa-screen` command.
public enum Edition: CaseIterable, Sendable {
  case download, store

  /// This build's.
  public static var current: Edition {
    #if STORE_EDITION
      .store
    #else
      .download
    #endif
  }

  /// This build's name, as the person sees it.
  public static var name: String { current.name }

  public var name: String {
    switch self {
    case .download: "tinySA Screen+"
    case .store: "tinySA Screen"
    }
  }

  /// The app icon's picture in Resources: the download's has a small + on it.
  public var icon: String {
    switch self {
    case .download: "AppIconPlus"
    case .store: "AppIcon"
    }
  }

  /// The app's bundle ID. The two differ, so both can be installed, each with its own settings.
  public var bundleIdentifier: String {
    switch self {
    case .download: "io.github.tolgabalci.tinysa-screen"
    case .store: "com.tolgabalci.analyzerscreen"
    }
  }
}
