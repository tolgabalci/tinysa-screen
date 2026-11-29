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
    var events: [ControlReply] = []

    public var holder: Holder { Holder(name: name, pid: pid, purpose: purpose) }
  }

  /// A program's request waiting its turn: who, and for what.
  public struct Waiter: Equatable, Sendable {
    public var name: String
    public var why: WaitingFor
    var ticket: Int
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
  public var keptByPerson: Bool {
    get { lock.locked { personKeeps } }
    set {
      lock.locked { personKeeps = newValue }
      onChange?()
    }
  }

  /// Since when the person has been recording in the window (nil when they aren't): programs' changes to the analyzer
  /// wait meanwhile, but for sessions made before it began, whose work it records.
  public var personRecordingSince: Date? {
    get { lock.locked { recordingSince } }
    set {
      let changed = lock.locked { () -> Bool in
        defer { recordingSince = newValue }
        return (recordingSince == nil) != (newValue == nil)
      }
      if changed { onChange?() }
    }
  }

  /// The programs waiting their turn now, first first.
  public var waiting: [Waiter] { lock.locked { waiters.values.sorted { $0.ticket < $1.ticket } } }

  /// A request starting to wait: its place in line.
  func startWaiting(_ name: String, for why: WaitingFor) -> UUID {
    let id = UUID()
    lock.locked {
      tickets += 1
      waiters[id] = Waiter(name: name, why: why, ticket: tickets)
    }
    onChange?()
    return id
  }

  /// Whether a waiting request is first in line (none waiting before it).
  func isFirst(_ id: UUID) -> Bool {
    lock.locked {
      guard let mine = waiters[id] else { return true }
      return !waiters.values.contains { $0.ticket < mine.ticket }
    }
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

  /// A session that holds the analyzer added, in one step with the check that no other program holds it: the holder
  /// that does instead (the entry not added), or nil (added). Two programs let in at once never both hold it.
  func addIfFree(_ entry: Entry) -> Entry? {
    let other = lock.locked { () -> Entry? in
      if entry.holds, let other = order.lazy.compactMap({ self.entries[$0] }).first(where: { $0.holds && !$0.ended }) {
        return other
      }
      entries[entry.id] = entry
      order.append(entry.id)
      return nil
    }
    if other == nil { onChange?() }
    return other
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

  /// An event for a session, sent on its connection (peaks it follows, say).
  /// An event for a session to send, dated now unless it says when it happened.
  func queue(_ event: ControlReply, for id: UUID) {
    var event = event
    if event.t == nil { event.t = Automation.seconds(Date()) }
    lock.locked { entries[id]?.events.append(event) }
  }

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
      event.note = "The person at tinySA Screen's window asks for the tinySA back: let go of it (end the hold) at the next safe point"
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
      event.note = "The person at tinySA Screen's window took the tinySA back: the hold is over"
      entry.events.append(event)
    }
    return (holder, lines)
  }
}
