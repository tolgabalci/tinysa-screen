import Foundation

/// Programs using the analyzer through tinySA Screen in sessions (`session` requests): who they are and what for, as
/// the window names them, and which one holds the analyzer (no other program changes it meanwhile, and the window's
/// own controls that would reach it are locked). The person at the window comes first: they can keep the analyzer to
/// themselves (programs' changes wait), ask a holder to let go, and end a hold.
public final class Sessions: @unchecked Sendable {
  public struct Entry: Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var pid: Int32?
    public var purpose: String?
    /// Holding the analyzer: no other program changes it, the window's controls that would are locked.
    public var holds: Bool
    /// Console commands sent when it ends, however it ends: the program's way to put the analyzer back.
    public var onEnd: [String] = []
    /// When the window asked it to let go, and whether the window ended its hold.
    public var wanted: Date?
    public var ended = false
    /// When it was made: a recording the person starts later doesn't hold it back (it shows what the program does).
    public var opened = Date()
    /// It cleared its peaks (`clear-peaks`) since its last recording began: the next starts empty, carrying nothing in.
    public var cleared = false
    /// It asked for the live screen off while it holds the analyzer (`picture` live false): pictures by its rate.
    public var quiet = false
    /// Asked to end, and why ("ended": its program said so; "app-quit"), with the ref of the request that asked: its
    /// connection ends it then (`Automation.closeSession`).
    public var closing: String?
    public var closingRef: String?
    /// It asked for the window to close (`close`): closed as it ends, as `closeAtEnd` in its opening request does.
    public var closeAtEnd = false
    var events: [ControlReply] = []

    public var holder: Holder { Holder(name: name, pid: pid, purpose: purpose) }
  }

  /// A program's request waiting its turn: who, and for what; the session it's in and when that was made (a recording
  /// the person began after doesn't hold it back), for whether it could go now.
  public struct Waiter: Equatable, Sendable {
    public var name: String
    public var why: WaitingFor
    var ticket: Int
    var session: UUID? = nil
    var opened: Date? = nil
  }

  /// What a request waits for: the person keeping the analyzer, the person's recording, or another program's hold.
  public enum WaitingFor: Equatable, Sendable {
    case person
    case recording
    case holder(String)

    public var isHolder: Bool {
      if case .holder = self { return true }
      return false
    }
  }

  private let lock = NSLock()
  private var entries: [UUID: Entry] = [:]
  private var order: [UUID] = []
  private var personKeeps = false
  private var recordingSince: Date?
  private var waiters: [UUID: Waiter] = [:]
  private var tickets = 0
  /// Called on any change (a session coming or going, a purpose, a hold), for the window: on no particular thread.
  public var onChange: (() -> Void)?

  public init() {}

  /// The sessions now, oldest first.
  public var all: [Entry] { lock.locked { order.compactMap { entries[$0] } } }

  /// The session holding the analyzer, if one does.
  public var holder: Entry? { lock.locked { order.lazy.compactMap { self.entries[$0] }.first { $0.holds && !$0.ended } } }

  /// The person at the window keeps the analyzer to themselves: programs' changes wait (Keep the tinySA to Myself).
  /// Each session is told as it changes: person.keeps, person.released.
  public var keptByPerson: Bool {
    get { lock.locked { personKeeps } }
    set {
      lock.locked {
        guard personKeeps != newValue else { return }
        personKeeps = newValue
        broadcast { _ in
          var event = ControlReply(ok: true)
          event.event = newValue ? "person.keeps" : "person.released"
          event.note =
            newValue
            ? "The person using \(Edition.name) is keeping the tinySA to themselves. Changes wait until they release it."
            : "The person using \(Edition.name) released the tinySA. Changes go through again."
          return event
        }
      }
      onChange?()
    }
  }

  /// Since when the person has been recording in the window (nil when they aren't): programs' changes to the analyzer
  /// wait meanwhile, but for sessions made before it began, whose work it records.
  /// Each session is told as it starts and ends: person.recording (saying whether that session's changes wait),
  /// person.recording-ended.
  public var personRecordingSince: Date? {
    get { lock.locked { recordingSince } }
    set {
      let changed = lock.locked { () -> Bool in
        defer { recordingSince = newValue }
        let changed = (recordingSince == nil) != (newValue == nil)
        if changed {
          broadcast { entry in
            var event = ControlReply(ok: true)
            if let newValue {
              event.event = "person.recording"
              event.note =
                entry.opened < newValue
                ? "The person using \(Edition.name) is recording, including this session's work. Changes still go through."
                : "The person using \(Edition.name) is recording. Changes to the tinySA wait until the recording ends."
            } else {
              event.event = "person.recording-ended"
              event.note = "The person using \(Edition.name) stopped recording."
            }
            return event
          }
        }
        return changed
      }
      if changed { onChange?() }
    }
  }

  /// An event for every session, made for each (the lock held).
  private func broadcast(_ event: (Entry) -> ControlReply) {
    let now = Automation.seconds(Date())
    for id in order {
      guard var entry = entries[id] else { continue }
      var line = event(entry)
      line.t = now
      entry.events.append(line)
      entries[id] = entry
    }
  }

  /// The programs waiting their turn now, first first.
  public var waiting: [Waiter] { lock.locked { waiters.values.sorted { $0.ticket < $1.ticket } } }

  /// A request starting to wait: its place in line. `session` and `opened`: the session it's in, and when that was made.
  func startWaiting(_ name: String, for why: WaitingFor, session: UUID? = nil, opened: Date? = nil) -> UUID {
    let id = UUID()
    lock.locked {
      tickets += 1
      waiters[id] = Waiter(name: name, why: why, ticket: tickets, session: session, opened: opened)
    }
    onChange?()
    return id
  }

  /// Whether a request is first in line: no request waiting before it (for one with no place in line yet, none waiting
  /// at all) could go now too. So a request that has just come never takes a freed analyzer ahead of those already
  /// waiting for it, while one that nothing holds back goes on past those still held back (by another program's hold,
  /// or a recording begun before their sessions were made).
  func isFirst(_ id: UUID?) -> Bool {
    lock.locked {
      let mine = id.flatMap { waiters[$0] }
      if id != nil, mine == nil { return true }  // out of line already
      return !waiters.values.contains { other in (mine.map { other.ticket < $0.ticket } ?? true) && free(for: other) }
    }
  }

  /// Whether nothing holds a waiting request back now: no hold but its own session's, the person not keeping the
  /// analyzer, and no recording of theirs begun before its session was made (or for a request in none). Under the lock.
  private func free(for waiter: Waiter) -> Bool {
    if let holder = order.lazy.compactMap({ self.entries[$0] }).first(where: { $0.holds && !$0.ended }),
      holder.id != waiter.session
    {
      return false
    }
    if personKeeps { return false }
    if let since = recordingSince, waiter.opened.map({ $0 >= since }) ?? true { return false }
    return true
  }

  /// Why a waiting request waits now (for the window to say), as it changes.
  func waits(_ id: UUID, for why: WaitingFor) {
    let changed = lock.locked { () -> Bool in
      guard var waiter = waiters[id], waiter.why != why else { return false }
      waiter.why = why
      waiters[id] = waiter
      return true
    }
    if changed { onChange?() }
  }

  func stopWaiting(_ id: UUID) {
    let removed = lock.locked { waiters.removeValue(forKey: id) != nil }
    if removed { onChange?() }
  }

  /// A session that holds the analyzer added (or one there already taking the hold: `hold` true), in one step with the
  /// check that no other program holds it: the holder that does instead (nothing changed), or nil (it holds it now).
  /// Two programs let in at once never both hold it.
  func addIfFree(_ entry: Entry) -> Entry? {
    let other = lock.locked { () -> Entry? in
      if entry.holds,
        let other = order.lazy.compactMap({ self.entries[$0] }).first(where: { $0.holds && !$0.ended && $0.id != entry.id })
      {
        return other
      }
      if var there = entries[entry.id] {
        there.holds = true
        entries[entry.id] = there
      } else {
        entries[entry.id] = entry
        order.append(entry.id)
      }
      return nil
    }
    if other == nil { onChange?() }
    return other
  }

  /// A session lets go of the hold, staying on (`hold` false): others may change the analyzer again, and the
  /// window's asking it to let go is done with.
  func letGo(_ id: UUID) {
    _ = update(id) { entry in
      entry.holds = false
      entry.wanted = nil
      entry.quiet = false  // ends with the hold
    }
  }

  func add(_ entry: Entry) {
    lock.locked {
      entries[entry.id] = entry
      order.append(entry.id)
    }
    onChange?()
  }

  /// Takes every session out (the app quitting): each one's end commands, for the caller to send, in the order they
  /// came. Their own ends then find them gone and send nothing twice.
  func removeAll() -> [[String]] {
    let lines = lock.locked { () -> [[String]] in
      defer {
        entries.removeAll()
        order.removeAll()
      }
      return order.compactMap { entries[$0] }.map { $0.ended ? [] : $0.onEnd }
    }
    onChange?()
    return lines
  }

  /// Takes a session out: its end commands, for the caller to send.
  func remove(_ id: UUID) -> [String] {
    let lines = lock.locked { () -> [String] in
      defer {
        entries[id] = nil
        order.removeAll { $0 == id }
      }
      return entries[id].map { $0.ended ? [] : $0.onEnd } ?? []  // ended by the window: sent then already
    }
    onChange?()
    return lines
  }

  func update(_ id: UUID, _ change: (inout Entry) -> Void) -> Bool {
    let found = lock.locked { () -> Bool in
      guard var entry = entries[id] else { return false }
      change(&entry)
      entries[id] = entry
      return true
    }
    if found { onChange?() }
    return found
  }

  func entry(_ id: UUID) -> Entry? { lock.locked { entries[id] } }

  /// An event for a session to send on its connection (peaks it follows, say), dated now unless it says when it
  /// happened.
  func queue(_ event: ControlReply, for id: UUID) {
    var event = event
    if event.t == nil { event.t = Automation.seconds(Date()) }
    lock.locked {
      guard var entry = entries[id] else { return }
      entry.events.append(event)
      // A program that doesn't take its sweeps in time: past ten minutes' worth waiting, the oldest dropped and said
      // (`sweeps.dropped`, before the sweeps still sent), never silently.
      if event.event == "sweep", entry.events.count > Self.sweepBacklog {
        let waiting = entry.events.indices.filter { entry.events[$0].event == "sweep" }
        if waiting.count > Self.sweepBacklog {
          let dropping = Array(waiting.prefix(waiting.count - Self.sweepBacklog / 2))
          var dropped = ControlReply(ok: true)
          dropped.event = "sweeps.dropped"
          dropped.ref = event.ref
          dropped.dropped = dropping.count
          dropped.t = event.t
          dropped.note = "Dropped the \(dropping.count) oldest sweeps. The program didn't read them in time."
          for i in dropping.reversed() { entry.events.remove(at: i) }
          entry.events.insert(dropped, at: dropping[0])
        }
      }
      entries[id] = entry
    }
  }

  /// Sweeps waiting for a session's program, at most: ten minutes' worth at a sweep a second.
  static let sweepBacklog = 600

  /// Events queued for a session, taken.
  func takeEvents(_ id: UUID) -> [ControlReply] {
    lock.locked { () -> [ControlReply] in
      guard var entry = entries[id] else { return [] }
      defer {
        entry.events.removeAll()
        entries[id] = entry
      }
      return entry.events
    }
  }

  #if DEBUG
    /// For a check of the window: the holder asked to let go `seconds` earlier than it was (End Its Hold comes a minute
    /// after asking).
    public func backdateWanted(by seconds: TimeInterval) {
      guard let holder else { return }
      _ = update(holder.id) { $0.wanted = $0.wanted?.addingTimeInterval(-seconds) }
    }
  #endif

  /// The window asks the holder to let go: a "wanted" event in its session, which lets go at its next safe point.
  @discardableResult
  public func askHolderToLetGo() -> Entry? {
    guard let holder else { return nil }
    _ = update(holder.id) { entry in
      entry.wanted = entry.wanted ?? Date()
      var event = ControlReply(ok: true)
      event.event = "hold.wanted"
      event.t = Automation.seconds(Date())
      event.by = "window"
      event.note = "The person using \(Edition.name) wants the tinySA back. End the hold as soon as it's safe."
      entry.events.append(event)
    }
    return holder
  }

  /// The window ends the hold: an "ended" event in the session, its end commands for the caller to send now, and its
  /// later requests that would change the analyzer refused (held).
  public func endHold() -> (holder: Entry, onEnd: [String])? {
    guard let holder else { return nil }
    var lines: [String] = []
    _ = update(holder.id) { entry in
      entry.ended = true
      lines = entry.onEnd
      var event = ControlReply(ok: true)
      event.event = "hold.ended"
      event.t = Automation.seconds(Date())
      event.note = "The person using \(Edition.name) took the tinySA back. The hold has ended."
      entry.events.append(event)
    }
    return (holder, lines)
  }
}
