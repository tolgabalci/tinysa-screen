import CoreGraphics
import Foundation

/// The seconds the app keeps (`FrameRecorder.keepRecent`), played back fast in the window: each frame in turn, at up
/// to 20 times the speed it came at, slower when the Mac can't show them that fast (none is left out), with the peaks
/// as the window drew them; then on through the frames that came meanwhile until it reaches the live screen, so
/// nothing between the replay and the live screen is missed.
public final class Replay: @unchecked Sendable {
  /// The fastest it plays: 20 times faster than it happened, as fast as a GIF plays.
  public static let fastest: Double = 20

  /// A frame to show, as it was.
  public struct Frame: @unchecked Sendable {
    public let image: CGImage
    public let snapshot: Snapshot
    /// When the analyzer drew it.
    public let time: Date
    /// The window's peak hold as drawn then: nil while it was off (or held back).
    public let peaks: PeakHold.State?
    /// The window's labels as it had drawn them by the next picture (`Clip.labels(before:)`), for the replay to draw
    /// so again: nil where none were noted.
    public let labels: LabelPlaces?
    /// How far behind the live screen it is: its time to the latest picture's.
    public let behind: TimeInterval
    /// How fast it plays now, times as fast as it happened.
    public let speed: Double
  }

  private let recorder: FrameRecorder
  private let speed: Double
  private let lock = NSLock()
  private var stopped = false
  /// Wakes the replay's wait for its next frame as it's stopped: a frame due seconds away (a still stretch kept) needn't
  /// keep it going.
  private let wake = DispatchSemaphore(value: 0)

  /// `speed`: how many times faster than it happened, at most (tests play faster).
  public init(recorder: FrameRecorder, speed: Double = Replay.fastest) {
    self.recorder = recorder
    self.speed = speed
  }

  /// Stops it where it is: `ended` is told false.
  public func stop() {
    lock.locked { stopped = true }
    wake.signal()
  }

  private var isStopped: Bool { lock.locked { stopped } }

  /// Plays from the start of the seconds kept, on a thread of its own: `show` gets each frame there and calls its
  /// second argument once the frame is shown (the next waits for it, a second at most, so the replay never runs ahead
  /// of the window); `ended` is told true once the latest picture was shown (the live screen is next), false when it
  /// was stopped. The seconds it starts with, or nil when nothing is kept.
  public func start(
    show: @escaping @Sendable (Frame, @escaping @Sendable () -> Void) -> Void,
    ended: @escaping @Sendable (Bool) -> Void
  ) -> TimeInterval? {
    guard let clip = recorder.recent(), !clip.frames.isEmpty else { return nil }
    let seconds = recorder.recentSeconds()
    Thread { [self] in
      ended(play(from: clip, show: show))
    }.start()
    return seconds
  }

  /// The replay itself: true once it's caught up with the live screen.
  private func play(from first: Clip, show: (Frame, @escaping @Sendable () -> Void) -> Void) -> Bool {
    var clip = first
    var queue = ArraySlice(first.frames)
    var last: Date?
    // The replay's clock: a frame is due when its time, less the anchor's, has gone by at `speed` times since the
    // wall clock's anchor. Re-anchored when the Mac fell behind, so it slows down rather than rushing to make up.
    var anchor = (content: first.frames[0].time, wall: Date())
    var recent: [(content: Date, wall: Date)] = []
    while !isStopped {
      if queue.isEmpty {
        // On through the frames that came meanwhile; none newer than the last shown: the live screen is next.
        guard let last, let newer = recorder.recent() else { return true }
        let more = newer.frames.drop { $0.time <= last }
        if more.isEmpty { return true }
        clip = newer
        queue = more
      }
      let frame = queue.removeFirst()
      guard let snapshot = autoreleasepool(invoking: { frame.snapshot() }), let image = snapshot.image() else {
        last = frame.time
        continue
      }
      let due = anchor.wall.addingTimeInterval(frame.time.timeIntervalSince(anchor.content) / speed)
      let now = Date()
      if due > now {
        _ = wake.wait(timeout: .now() + due.timeIntervalSince(now))
      } else if now.timeIntervalSince(due) > 0.1 {
        anchor = (frame.time, now)  // behind: on from here at the same pace, not in a rush
      }
      guard !isStopped else { break }
      let shownAt = Date()
      recent.append((frame.time, shownAt))
      if recent.count > 12 { recent.removeFirst() }
      let pace = Self.pace(recent, fastest: speed)
      let live = recorder.latestSnapshot()?.time ?? frame.time
      // Its labels were laid out a few milliseconds after it came, before the next one.
      let next = queue.first?.time ?? .distantFuture
      let done = DispatchSemaphore(value: 0)
      show(
        Frame(
          image: image, snapshot: snapshot, time: frame.time, peaks: clip.peaks(at: frame.time),
          labels: clip.labels(before: next), behind: max(0, live.timeIntervalSince(frame.time)), speed: pace),
        { done.signal() })
      // Until the window has shown it, however long its thread is held up: up to 1.7, 1 s at most, and frames that
      // piled up then were drawn one over the other in an instant, never seen. Stopping the replay ends the wait.
      while done.wait(timeout: .now() + 0.1) == .timedOut, !isStopped {}
      last = frame.time
    }
    return false
  }

  /// How fast the last frames played, times as fast as they happened: their stretch of time over the wall clock's,
  /// at most `fastest`; `fastest` until there are two.
  static func pace(_ shown: [(content: Date, wall: Date)], fastest: Double) -> Double {
    guard let first = shown.first, let last = shown.last, shown.count >= 2 else { return fastest }
    let wall = last.wall.timeIntervalSince(first.wall)
    let content = last.content.timeIntervalSince(first.content)
    guard wall > 0.05, content > 0 else { return fastest }
    return min(fastest, content / wall)
  }

  /// The title as it starts: "1 minute replay", "45 seconds replay".
  public static func title(_ seconds: TimeInterval) -> String {
    let whole = max(1, Int(seconds.rounded()))
    let (minutes, rest) = (whole / 60, whole % 60)
    let secondsText = rest == 1 ? "1 second" : "\(rest) seconds"
    let minutesText = minutes == 1 ? "1 minute" : "\(minutes) minutes"
    let length = minutes == 0 ? secondsText : rest == 0 ? minutesText : "\(minutesText) \(secondsText)"
    return "\(length) replay"
  }
}
