import Foundation

/// The files a GIF being written leaves while it's made: its images in a file of their own, then the hidden partial
/// GIF beside its output (`GIF.write`). Each is removed as the writing ends, however it ends; a process that quits
/// before then removes what's still listed (`removeAll`), so a quit that couldn't wait for a GIF leaves nothing behind.
public enum GIFLeftovers {
  private static let lock = NSLock()
  nonisolated(unsafe) private static var files = Set<URL>()

  /// A file being written, to remove if the process quits first.
  static func add(_ file: URL) {
    lock.locked { _ = files.insert(file) }
  }

  /// A file renamed into place or removed: no longer the quit's to remove.
  static func remove(_ file: URL) {
    lock.locked { _ = files.remove(file) }
  }

  /// The files of GIFs still being written.
  public static var listed: [URL] { lock.locked { Array(files) } }

  /// Every file of a GIF still being written removed: as the process quits without waiting for it. Their GIFs are lost.
  /// The number removed.
  @discardableResult
  public static func removeAll() -> Int {
    let gone = lock.locked { () -> Set<URL> in
      defer { files.removeAll() }
      return files
    }
    for file in gone { try? FileManager.default.removeItem(at: file) }
    return gone.count
  }
}
