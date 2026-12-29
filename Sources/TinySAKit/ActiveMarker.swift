import Foundation
import os

/// The tinySA left with a marker chosen once the app has turned its last one off, so its MARKER › MODIFY MARKERS menu
/// opens.
///
/// The firmware keeps the number of the marker its menus act on (`active_marker`). `marker N off` for that marker sets
/// it to none (main.c cmd_marker), and MODIFY MARKERS then draws its buttons with no text to fill in: a tinySA Ultra+
/// ZS406 on v1.4-345 stops there until it's switched off and on. The menu's own DELETE turns the marker off and keeps
/// its number, and no console command does. So after the last marker is off, marker 1 is turned on and deleted by the
/// menu (`commands`), which also puts right a tinySA left in that state before.
///
/// Owed from the last marker's turning off (`lastOff`) until it's done (`mend`), or a marker comes on (`markerOn`). The
/// firmware leaves any menu that's open before it presses (`cmd_menu` starts from the main screen), so the presses never
/// land in the person's menu, but they'd close it: they go only while the graph shows, looked at again just before.
public final class ActiveMarker: @unchecked Sendable {
  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "markers")

  /// Marker 1 on, MARKER › MODIFY MARKERS › DELETE pressed, and the menu it leaves open closed.
  static let commands = ["marker 1 on", "menu 7 1 8", "menu"]
  /// How long tinySA Markers go without a peak to mark before it's done: a band where peaks come and go would have it
  /// after each.
  public static let quiet: TimeInterval = 10
  /// How many times it's tried, and how long apart; and how long after a time nothing could be sent (a menu opened just
  /// then), which doesn't count.
  static let tries = 3
  static let retryAfter: TimeInterval = 5
  static let lookAgainAfter: TimeInterval = 0.5

  private let session: Session
  private let lock = NSLock()
  /// When it may go, from the last marker's turning off; nil with nothing owed.
  private var owedFrom: Date?
  private var tried = 0
  /// Counts what's owed and what's no longer: an attempt that a newer turning off, or a marker on, followed.
  private var generation = 0
  /// What the latest picture showed.
  private var cover: ScreenState?

  public init(session: Session) {
    self.session = session
  }

  /// The firmware versions `commands` are for, by the number after "v1.4-". DELETE is the eighth button of MODIFY
  /// MARKERS, the first of the seventh, MARKER, in every version from v1.4-105, on the tinySA and the tinySA Ultra
  /// alike. The `menu` command counts them from 1 since v1.4-106, and closes a menu alone since v1.4-109
  /// (`AnalyzerSetup.multiBandPressVersions`). v1.4-366 has the buttons in the same places, and still draws MODIFY
  /// MARKERS with no text where no marker is chosen. A newer version joins once its menus have been read.
  static let versions = 109...366

  /// Whether DELETE is known to be where `commands` press it on firmware `version`; not when the version isn't known.
  public static func deletes(firmware version: String?) -> Bool {
    AnalyzerSetup.number(ofFirmware: version).map(versions.contains) ?? false
  }

  /// Whether a line is that press.
  static func pressesDelete(_ line: String) -> Bool {
    line.split(separator: " ").map { $0.lowercased() } == ["menu", "7", "1", "8"]
  }

  /// Whether the analyzer connected has it done.
  public var applies: Bool { Self.deletes(firmware: session.analyzer?.firmware) }

  /// The last marker was turned off: owed, `wait` seconds from now at the earliest.
  public func lastOff(quietFor wait: TimeInterval = 0, at now: Date = Date()) {
    lock.locked {
      owedFrom = now.addingTimeInterval(wait)
      tried = 0
      generation += 1
    }
  }

  /// A marker is on, or about to be: its number is the one chosen, and nothing is owed.
  public func markerOn() {
    lock.locked {
      owedFrom = nil
      generation += 1
    }
  }

  /// What the latest picture showed (on the session's thread): as the app quits, the presses go only over the graph.
  public func seen(_ cover: ScreenState) { lock.locked { self.cover = cover } }

  /// Whether it's owed, and whether it may go by `now`.
  public var owed: Bool { lock.locked { owedFrom != nil } }
  public func due(at now: Date = Date()) -> Bool {
    lock.locked { owedFrom.map { $0 <= now } ?? false } && applies
  }

  /// Done now, if it's due: waits for it (not on the main thread). `mayAct`: asked once more just before it goes, on the
  /// session's thread. Not done over a menu or a keypad (owed still, tried again later), nor with a marker on.
  public func mend(mayAct: @escaping @Sendable () -> Bool = { true }) {
    guard due() else { return }
    let began = lock.locked { generation }
    guard case .success(let listing) = session.console(["marker"], timeout: 5, reads: true, borrows: false),
      listing.stopped == nil, let list = listing.sent.first.flatMap({ MarkerPlacement.listed($0.reply) })
    else { return later(began, "its markers weren't listed") }
    guard list.isEmpty else {
      lock.locked { if generation == began { owedFrom = nil } }
      return
    }
    let result = session.console(Self.commands + ["marker"], timeout: 5, borrows: false) { [weak self] shown in
      guard let self else { return false }
      return shown == .graph && self.lock.locked { self.generation == began } && mayAct()
    }
    guard case .success(let run) = result, !run.sent.isEmpty else { return later(began, "nothing sent", counts: false) }
    let left = run.sent.last.flatMap { $0.command == "marker" ? MarkerPlacement.listed($0.reply) : nil }
    guard run.stopped == nil, left?[1] == nil else {
      // Marker 1 is on still: off as before.
      _ = session.console(["marker 1 off"], timeout: 5, borrows: false)
      return later(began, run.stopped?.reason ?? "marker 1 stayed on")
    }
    lock.locked { if generation == began { owedFrom = nil } }
    let took = run.sent.last.map { $0.t1.timeIntervalSince(run.sent[0].t0) } ?? 0
    Self.log.notice(
      "The last marker off: the tinySA left with marker 1 chosen, for MODIFY MARKERS, in \(Int(took * 1000), privacy: .public) ms")
  }

  /// Done now, waited for and tried again for `seconds` at most: the command line's, with no window to do it later.
  public func mend(within seconds: TimeInterval) {
    guard applies else { return }
    let deadline = Date().addingTimeInterval(seconds)
    while owed, Date() < deadline {
      mend()
      if owed { Thread.sleep(forTimeInterval: 0.1) }
    }
  }

  /// Not done, for `why`: tried again in a few seconds, `tries` times in all where it `counts`.
  private func later(_ began: Int, _ why: String, counts: Bool = true) {
    let gaveUp = lock.locked { () -> Bool in
      guard generation == began, owedFrom != nil else { return false }
      if counts { tried += 1 }
      owedFrom = tried < Self.tries ? Date().addingTimeInterval(counts ? Self.retryAfter : Self.lookAgainAfter) : nil
      return owedFrom == nil
    }
    guard counts else { return }  // a menu open just then, or a recording begun: soon
    Self.log.notice(
      "The tinySA not left with a marker chosen, \(why, privacy: .public)\(gaveUp ? ": not tried again" : "", privacy: .public)")
  }

  /// As the app quits (on the session's thread, `Session.beforeLetGo`): done if it's owed and the graph showed last,
  /// however short a while ago the marker went off.
  public func lettingGo(_ send: (String) -> Bool) {
    let goes = lock.locked { () -> Bool in
      defer { owedFrom = nil }
      return owedFrom != nil && cover == .graph
    }
    guard goes, applies, send(Self.commands[0]) else { return }
    let deleted = send(Self.commands[1])
    if deleted { _ = send(Self.commands[2]) } else { _ = send("marker 1 off") }
    Self.log.notice(
      "Letting go of the tinySA: \(deleted ? "left with marker 1 chosen, for MODIFY MARKERS" : "DELETE wasn't answered, marker 1 turned off", privacy: .public)")
  }
}
