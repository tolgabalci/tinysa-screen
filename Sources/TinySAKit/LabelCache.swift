import Foundation

/// The screen's labels read before, kept on disk (in the feed folder, ~/Library/Caches/tinySA Screen/labels.json),
/// keyed by their pixels' fingerprint (`Graph.labelPrint`): a span read once is known at once by every later process,
/// the window's and the command line's, without the Mac's text recognition. Only reads that passed every check (two
/// sizes agreeing, the span agreeing with the grid) are kept, and a scale the analyzer said itself (`GraphScale.from`).
/// The 500 used last are kept.
public final class LabelCache: @unchecked Sendable {
  /// On for the app and the command line (they turn it on as they start); off otherwise, so tests read labels afresh
  /// and leave the user's cache alone.
  nonisolated(unsafe) public static var enabled = false

  /// The cache in the feed folder of the home in use (a debug check's own, with TINYSA_SCREEN_HOME).
  public static var shared: LabelCache {
    let file = Integration.feedFolder.appendingPathComponent("labels.json")
    return caches.locked {
      if let cache = caches.value[file] { return cache }
      let cache = LabelCache(file: file)
      caches.value[file] = cache
      return cache
    }
  }
  private static let caches = LockedValue<[URL: LabelCache]>([:])

  private struct Entry: Codable {
    var level0: Double
    var perRow: Double
    var start: Int64
    var stop: Int64
    var used: Double
  }

  private let file: URL
  private let lock = NSLock()
  private var entries: [String: Entry]?
  /// How many are kept: those used last.
  let most: Int

  public init(file: URL, most: Int = 500) {
    self.file = file
    self.most = most
  }

  /// The scale of labels with this fingerprint, read before.
  public func scale(for print: Int) -> GraphScale? {
    lock.locked { () -> GraphScale? in
      load()
      let key = String(print)
      guard var entry = entries?[key] else { return nil }
      entry.used = Date().timeIntervalSince1970
      entries?[key] = entry
      return GraphScale(level0: entry.level0, perRow: entry.perRow, start: entry.start, stop: entry.stop)
    }
  }

  /// A scale read (or told) for labels with this fingerprint, kept for later.
  public func store(_ scale: GraphScale, for print: Int) {
    lock.locked {
      load()
      var all = entries ?? [:]
      all[String(print)] = Entry(
        level0: scale.level0, perRow: scale.perRow, start: scale.start, stop: scale.stop,
        used: Date().timeIntervalSince1970)
      if all.count > most {
        for key in all.sorted(by: { $0.value.used < $1.value.used }).prefix(all.count - most).map(\.key) {
          all[key] = nil
        }
      }
      entries = all
      try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      if let data = try? JSONEncoder().encode(all) { try? data.write(to: file, options: .atomic) }
    }
  }

  /// Read from disk the first time, and again when another process may have added to it (the file newer).
  private var loadedAt: Date?

  private func load() {
    let modified = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate]) as? Date
    if entries != nil, let loadedAt, modified.map({ $0 <= loadedAt }) ?? true { return }
    loadedAt = Date()
    guard let data = try? Data(contentsOf: file), let read = try? JSONDecoder().decode([String: Entry].self, from: data)
    else {
      if entries == nil { entries = [:] }
      return
    }
    entries = read.merging(entries ?? [:]) { disk, here in disk.used >= here.used ? disk : here }
  }
}

/// A value read and set from more than one thread.
final class LockedValue<Value>: @unchecked Sendable {
  private let lock = NSLock()
  var value: Value

  init(_ value: Value) { self.value = value }

  func locked<T>(_ body: () throws -> T) rethrows -> T {
    lock.lock()
    defer { lock.unlock() }
    return try body()
  }
}

extension GraphScale {
  /// The scale from what the analyzer says of itself, no text read: its span (`sweep`) and the first trace's reference
  /// level and dB a division (`trace`'s reply, "1: dBm 10.000000000 10.000000000"), on the graph's grid (the reference
  /// level at its top line). Nil when it can't be told (another unit than dBm, no grid).
  public static func from(sweep: SweepRange, trace reply: String, graph: Graph) -> GraphScale? {
    guard graph.gridRows.count > 1,
      let first = reply.split(whereSeparator: \.isNewline).first?.split(separator: " ").map(String.init),
      first.count >= 4, first[1] == "dBm", let reference = Double(first[2]), let perDivision = Double(first[3]),
      perDivision > 0
    else { return nil }
    let step = Double(graph.gridRows[1] - graph.gridRows[0])
    let perRow = -perDivision / step
    return GraphScale(
      level0: reference - perRow * Double(graph.gridRows[0]), perRow: perRow, start: sweep.start, stop: sweep.stop)
  }
}
