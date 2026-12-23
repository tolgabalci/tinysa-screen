import Foundation

/// A folder the person picked, opened for reading and writing: in Apple's sandbox (the store edition) a folder picked
/// in an earlier launch is the app's to use only between opening and closing it. It closes by itself once nothing holds
/// it. The download isn't in the sandbox, and has nothing to open.
public final class FolderAccess: @unchecked Sendable {
  private let lock = NSLock()
  private var opened: URL?

  /// `url` opened, where it says it has to be: a folder from a bookmark, or one just picked or dropped.
  init(_ url: URL?, scoped: Bool = SaveFolder.scoped) {
    if scoped, let url, url.startAccessingSecurityScopedResource() { opened = url }
  }

  /// A folder or file just dropped on the app.
  public static func dropped(_ url: URL) -> FolderAccess { FolderAccess(url) }

  deinit { close() }

  public func close() {
    lock.lock()
    let url = opened
    opened = nil
    lock.unlock()
    url?.stopAccessingSecurityScopedResource()
  }
}
