import Foundation

/// When the live picture stopped and came back, in the window's words (`Status.note`), kept as it happens: a recording
/// or a capture over those seconds says so in its reply's notes, whoever asked for it and however it was begun.
struct PictureLog: Sendable {
  /// The status's note from `time` on: nil while the picture is live.
  private struct Change: Sendable {
    var time: Date
    var note: String?
  }

  private var changes: [Change] = []
  /// When the latest change let go of happened: what the picture did up to then isn't known any more.
  private var forgotten: Date?
  /// The changes kept, the latest: a picture that stops and comes back every few seconds for hours has more.
  static let most = 1000

  /// The status's note as it is from `time` on, kept when it differs from the one before.
  mutating func add(_ note: String?, at time: Date = Date()) {
    guard note != changes.last?.note else { return }
    changes.append(Change(time: time, note: note))
    if changes.count > Self.most {
      let over = changes.count - Self.most
      forgotten = changes[over - 1].time
      changes.removeFirst(over)
    }
  }

  /// What a recording from `start` to `end` says of the picture: each time it stopped, with why, and each time it came
  /// back, by the clock. One that began with the picture stopped says since when.
  func notes(from start: Date, to end: Date, clock: (Date) -> String = Automation.clock) -> [String] {
    var notes: [String] = []
    if let forgotten, forgotten > start, let first = changes.first {
      notes.append("The picture stopped and came back more often than listed here, before \(clock(first.time)).")
    }
    if let before = changes.last(where: { $0.time <= start }), let note = before.note {
      notes.append("\(clock(before.time)): \(note)")
    }
    for change in changes where change.time > start && change.time <= end {
      notes.append("\(clock(change.time)): \(change.note ?? "The picture came back.")")
    }
    return notes
  }
}
