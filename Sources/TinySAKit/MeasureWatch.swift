import Foundation

/// MEASURE started or ended in the tinySA's own menus, told before anything acts on the markers it reset. The firmware
/// turns every marker off and sets the measurement's own as it's chosen (ui.c `menu_measure_acb`, `markers_reset`), its
/// console doesn't say which measurement runs, and the screen draws the graph before the panel that names it. On a tinySA
/// Ultra+ ZS406 on v1.4-345 the panel was read 1.4 s after the markers went, and by then they'd been taken for turned
/// off by the person and others placed in the measurement: −3dB WIDTH read 25.5 MHz.
///
/// So once a menu, a keypad or another screen has covered the graph, what the markers do waits (`waiting`) until the
/// panel is read from the graph after it: from its second picture, or the first one after that with the panel as in the
/// picture before it. Safe from any thread.
public final class MeasureWatch: @unchecked Sendable {
  /// The pictures counted since the graph came back.
  struct Count: Equatable {
    /// The latest pictures with the panel changing in each (AUTO's attenuation) are read all the same.
    static let most = 4

    private(set) var waiting = false
    private(set) var cover = ScreenState.graph
    /// Counts the times the graph was covered.
    private(set) var covers = 0
    private var pictures = 0
    private var panel: Int?

    /// A picture showing `cover`, its panel's pixels as `panel`: whether to read its panel now.
    mutating func picture(_ cover: ScreenState, panel: @autoclosure () -> Int?) -> Bool {
      if cover != .graph, self.cover == .graph { covers += 1 }
      self.cover = cover
      guard cover == .graph else {
        (waiting, pictures, self.panel) = (true, 0, nil)
        return false
      }
      guard waiting else { return false }
      let now = panel()
      defer { self.panel = now }
      pictures += 1
      return pictures >= Self.most || (pictures > 1 && now == self.panel)
    }

    /// The panel read from a picture after cover `covers`: over, unless the graph was covered again meanwhile.
    mutating func read(after covers: Int) { if covers == self.covers { waiting = false } }
  }

  private let lock = NSLock()
  private let queue = DispatchQueue(label: "tinySA MEASURE", qos: .userInitiated)
  private let readPanel: @Sendable (Snapshot) -> AnalyzerSetup.Panel?
  private var count = Count()
  private var reading = false

  /// The panel read after a menu: the measurement running, by its name, or nil for none. Before `waiting` ends. Not
  /// called where the panel couldn't be read.
  public var onRead: (@Sendable (String?) -> Void)?

  public init(readPanel: @escaping @Sendable (Snapshot) -> AnalyzerSetup.Panel? = { AnalyzerSetup.panel(on: $0) }) {
    self.readPanel = readPanel
  }

  /// Whether a menu may have started or ended a measurement that the panel hasn't been read for yet.
  public var waiting: Bool { lock.locked { count.waiting } }

  /// Whether a marker gone, or elsewhere, can't be told for the person's doing yet: `waiting`, but for the menu itself,
  /// where MODIFY MARKERS › DELETE is and which MEASURE closes.
  public var mayBeMeasure: Bool { lock.locked { count.waiting && count.cover != .menu } }

  /// The next picture, showing `cover`.
  public func picture(_ screen: Snapshot, cover: ScreenState) {
    // The copy of the screen may be from before the menu closed.
    guard cover != .graph || !screen.levelsMayBeStale else { return }
    let due = lock.locked { () -> Int? in
      guard count.picture(cover, panel: PanelWatch.print(of: screen)), !reading else { return nil }
      reading = true
      return count.covers
    }
    guard let due else { return }
    queue.async { [self] in
      let panel = readPanel(screen)
      // Covered again while it was read: read once that's over.
      if let panel, lock.locked({ count.covers == due }) { onRead?(panel.measurement) }
      lock.locked {
        reading = false
        count.read(after: due)
      }
    }
  }

  /// The measurement last told (nil for none), whether one that ended has left Trace 2 frozen, and whether the command
  /// for it is on its way.
  private var running: String?
  private var leftFrozen = false
  private var sending = false

  /// Lets Trace 2 go once a measurement has ended: the firmware freezes it as a measurement starts and as it ends
  /// (sa_core.c `set_measurement`), its console doesn't say so, and nothing on the tinySA lets it go. After MEASURE › OFF
  /// on a tinySA Ultra+ ZS406 on v1.4-345 none of its 450 points changed in 40 s, with new bursts on the screen.
  public static let letGo = "trace 2 freeze off"

  /// The measurement running, by its name, or nil for none, as the panel or the set-up says it, as often as they do.
  /// `send` gets the command that lets Trace 2 go, and says whether the tinySA took it; until it has, it's sent again
  /// the next time none is told running.
  public func told(_ name: String?, send: (String, @escaping @Sendable (Bool) -> Void) -> Void) {
    let due = lock.locked { () -> Bool in
      if running != nil, name == nil { leftFrozen = true }
      running = name
      guard name == nil, leftFrozen, !sending else { return false }
      sending = true
      return true
    }
    guard due else { return }
    send(Self.letGo) { [self] taken in
      lock.locked {
        sending = false
        if taken { leftFrozen = false }
      }
    }
  }

  /// The measurement running, as last told: a picture from as it began can show its markers and not its name yet.
  public var measuring: String? { lock.locked { running } }

  /// Another analyzer, or none.
  public func reset() { lock.locked { (count, running, leftFrozen) = (Count(), nil, false) } }
}
