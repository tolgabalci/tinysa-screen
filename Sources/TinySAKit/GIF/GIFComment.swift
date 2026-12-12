import Foundation

/// What a GIF says of itself in its comment, which tinySA Screen writes at the file's start: where the picture
/// came from and when it was recorded.
public enum GIFComment {
  /// The GIF's comment, read from the bytes its file starts with (the comment comes before the first image).
  /// Nil for a file that isn't a GIF or has no comment there.
  public static func text(in data: Data) -> String? {
    let bytes = [UInt8](data)
    guard bytes.count >= 13, bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46 else { return nil }
    var at = 13
    if bytes[10] & 0x80 != 0 { at += 3 * (1 << (Int(bytes[10] & 7) + 1)) }
    while at + 1 < bytes.count {
      // Only extensions come before the first image.
      guard bytes[at] == 0x21 else { return nil }
      let label = bytes[at + 1]
      at += 2
      var words: [UInt8] = []
      var ended = false
      while at < bytes.count {
        let size = Int(bytes[at])
        at += 1
        if size == 0 {
          ended = true
          break
        }
        guard at + size <= bytes.count else { return nil }
        if label == 0xFE { words += bytes[at..<at + size] }
        at += size
      }
      guard ended else { return nil }  // cut short
      if label == 0xFE { return String(decoding: words, as: UTF8.self) }
    }
    return nil
  }

  /// The comment of the GIF at `url`: its first 64 KB are read, which hold the header, the colours and the comment.
  public static func text(of url: URL) -> String? {
    guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? file.close() }
    return text(in: file.readData(ofLength: 65536))
  }

  /// When the recording began and ended, as the comment has them: "2026-12-12T10:42:07-08:00 to
  /// 2026-12-12T10:42:31-08:00" among its parts. Nil where it says no such thing.
  public static func recorded(in comment: String) -> (start: Date, end: Date)? {
    let format = ISO8601DateFormatter()
    format.formatOptions = [.withInternetDateTime]
    for part in comment.components(separatedBy: " · ") {
      let times = part.components(separatedBy: " to ")
      guard times.count == 2, let start = format.date(from: times[0]), let end = format.date(from: times[1]),
        end >= start
      else { continue }
      return (start, end)
    }
    return nil
  }
}
