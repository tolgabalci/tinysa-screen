import Foundation

/// When the left panel's changes are read again from the console (`SetupKeeper.readReadings`): at once, unless the
/// last read found the RBW and External gain as they were, as in zero span, whose Scan line is the time each sweep
/// took and changes every sweep, or a panel line the readings don't hold. Then not again for `quiet`, so the panel is
/// read as often as what it says changes, not its every redraw. A read that a click or a typed value came first for
/// (it gives way: `Session.console`) is asked again `retry` later. Another span starts it over.
public struct PanelRereads: Equatable, Sendable {
  public static let quiet: TimeInterval = 30
  public static let retry: TimeInterval = 2

  private var quietUntil: Date?

  public init() {}

  /// How long a panel change seen at `now` waits to be read: nil, at once.
  public func wait(now: Date) -> TimeInterval? {
    guard let quietUntil, quietUntil > now else { return nil }
    return quietUntil.timeIntervalSince(now)
  }

  /// A read ended at `now`, what was known `before` it, and what it read (nil: nothing, it gave way or got no answer):
  /// how long until it's asked again, or nil.
  public mutating func read(before: AnalyzerSetup.State, read: AnalyzerSetup.Readings?, now: Date) -> TimeInterval? {
    guard let read else { return Self.retry }
    let same = (read.rbw == nil || read.rbw == before.rbw) && (read.externalGain == nil || read.externalGain == before.externalGain)
    quietUntil = same ? now.addingTimeInterval(Self.quiet) : nil
    return nil
  }

  /// Another span: its RBW and sweep's time read again as soon as the panel changes.
  public mutating func spanSet() { quietUntil = nil }
}
