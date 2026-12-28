import AppKit
import TinySAKit

/// The peak hold, drawn over the analyzer's picture: the held trace as a line in its colour (cyan unless another is
/// chosen); with the peaks listed, their numbers in tags placed as the labels are (right above each peak where there's
/// room) and their frequencies, levels and times in a box at the top of the graph, in the corner the analyzer leaves
/// emptier; else above each peak, when, the megahertz and the level. As a GIF or a screenshot draws it
/// (`PeakPicture`), the words the same.
@MainActor
final class PeakOverlay {
  let layer = CALayer()
  /// Over the picture; under the pen's ink (`ScreenView.inkOnTop`), the pointer and the window's words
  /// (`ScreenView.wordsOnTop`).
  static let zPosition: CGFloat = 5
  private let line = CAShapeLayer()
  /// The line's flat part with Line at peak minimum on, 1 dB below the level a peak must reach: faint, under `line`,
  /// which has what rises above it.
  private let faint = CAShapeLayer()
  private let marks = CALayer()
  private(set) var state: PeakHold.State?
  /// Each label's or tag's box as last drawn, in `marks`' points, and its peak's top on the screen: a ⌘-click on a box
  /// is on its peak (`peak(at:)`).
  private var boxes: [(rect: CGRect, column: Int, row: Int)] = []

  /// The peak whose label or tag box is under `point`, in the coordinates of the layer the overlay is in: the top one
  /// where boxes meet. Nil off every box.
  func peak(at point: CGPoint) -> (column: Int, row: Int)? {
    let inMarks = marks.convert(point, from: layer.superlayer)
    return boxes.last { $0.rect.contains(inMarks) }.map { ($0.column, $0.row) }
  }

  /// The line's colour, its tags' and its boxes' edge.
  var color = PeakColor.cyan.color
  /// The readouts in a box, the peaks numbered; beside each peak; or the numbers only (the list beside the screen has
  /// the rest).
  var readouts = PeakLook.Readouts.box
  /// The peaks ringed for the list: the rows highlighted there and the one the pointer is over, each a ring around
  /// its top where the picture has it now.
  var highlighted: [Ring] = []
  /// The tinySA's markers ringed for the list (Peaks › tinySA Markers): each at its point on the picture, as the
  /// tinySA draws it, whether or not the app's own peaks show.
  var spots: [MarkerSpots.Spot] = []
  /// The rings' colour: the Mac's accent, as a highlighted row and a button that's on have it.
  var ringColor: NSColor { ThemeColor.color }
  /// How many rings the last picture drew (the tests).
  private(set) var ringsDrawn = 0

  /// A peak to ring: its number, and where the list has it (nil: wherever it is). In a replayed picture, a peak with
  /// that number somewhere else is another one: numbers go to new peaks as old ones go.
  struct Ring: Equatable {
    var number: Int
    var column: Int?

    func matches(_ peak: PeakHold.Peak, in graph: Graph) -> Bool {
      peak.number == number && (column.map { abs($0 - peak.column) <= PeakLog.nearby(graph) } ?? true)
    }
  }
  /// The labels' colour: their edges, and the arrows from labels moved away from their peaks.
  var labelColor = PeakColor.accent.color
  /// A label's edge, in points: one more than the box of readouts has (`readoutBox`).
  static let labelEdge: CGFloat = 2
  /// White words on black, or black on white in the app's own look while the window is light: set by the view before
  /// each drawing (`ScreenView`), so a change of theme shows at the next, a wash or a fade under way going on from
  /// where it is.
  var look = LabelLook.dark
  /// The peaks' times on a 24-hour clock, "17:05:32".
  var hours24 = false
  /// Where the labels went last frame: a label stays where it was, where it can.
  private var labelMemory = LabelMemory()
  /// A replay's picture: its labels as the window had drawn them (`LabelPlaces.asDrawn`), nil where none were noted.
  struct Replayed {
    var labels: LabelPlaces?
  }
  /// The replay's picture shown now, nil on the live screen. A replay has a memory of its own, so the live screen's
  /// labels (`live`) are as they were when it ends, whatever layout of the replay's is still under way. A replay laid
  /// its labels out again until 1.8.1: over two inventories only 17 and 24% of them were where the window had had them.
  var replay: Replayed? {
    didSet {
      guard (replay == nil) != (oldValue == nil) else { return }
      if replay != nil {
        live = (labelMemory, labelScale)
        labelMemory = labelMemory.copy()
      } else if let live {
        let replays = ObjectIdentifier(labelMemory)
        laidOut[replays] = nil
        arrived[replays] = nil
        waiting[replays] = nil
        (labelMemory, labelScale) = live
        self.live = nil
      }
    }
  }
  private var live: (memory: LabelMemory, scale: CGFloat?)?
  /// How many drawings of a replay had their labels as they were, and how many laid them out (the tests).
  private(set) var replayed = (asDrawn: 0, laidOut: 0)
  /// Where the numbers' tags went last frame, the same way.
  private let tagMemory = LabelMemory()
  /// Which labels are new, for their wash (`noteLabels`).
  private var newLabels = NewLabels()
  /// When the hold noted last began (`PeakHold.State.since`): labels fading as another begins go with theirs.
  private var holdBegan: Date?
  /// When the wash of each label washing now began, by its peak's number on this picture, in Core Animation's time,
  /// and the wash (shorter in a replay that plays faster). `newLabels` follows each wash on its own label.
  private var washStarts: [Int: (start: CFTimeInterval, wash: LabelWash)] = [:]
  /// How strong the theme colour is over a label's black at the wash's fullest: as plain as the side list's wash over
  /// its rows, and the white words still read on it. In the window's light labels, `LabelLook.washStrength`.
  nonisolated static let washStrength: CGFloat = 0.55
  /// A new label's wash, in the window and a GIF: the side list's timing (`NewMark`), in the theme colour as it is now.
  nonisolated static var gifWash: LabelWash {
    let theme = ThemeColor.color.usingColorSpace(.sRGB) ?? .systemBlue
    func byte(_ c: CGFloat) -> UInt8 { UInt8((min(max(c, 0), 1) * 255).rounded()) }
    return LabelWash(
      held: NewMark.washHeld, fade: NewMark.washFade, strength: Double(washStrength),
      color: PeakLook.Color(
        red: byte(theme.redComponent), green: byte(theme.greenComponent), blue: byte(theme.blueComponent)))
  }

  /// The window's peaks for a new picture, live or replayed: the labels new on it begin their wash, a fill of the
  /// theme colour that holds and fades to the label's background as a new row of the side list does (`NewMark`). Not a
  /// label added by hand, already filled, nor one that moved, joined another or changed its readouts. `continuing` false (a replay
  /// begins or ends) takes what shows as seen, none new. `speed`: how many times faster than it happened the picture
  /// plays (a replay), the wash shorter for it as in a GIF (`LabelWash.at(speed:)`). A screenshot draws none, and a
  /// GIF washes its own by its playing (`gifWash`).
  /// `at`: when the picture was, a replay's in its recording (a label gone for a moment is itself when back). `waits`:
  /// a new label's wash waits for its sound (`startWash`), on the live screen with Peak sounds on. What came and went
  /// on it, for the peaks' sounds: none while the hold is off or hidden (nil), whose labels didn't go.
  @discardableResult
  func noteLabels(
    _ state: PeakHold.State?, continuing: Bool = true, speed: Double = 1, at moment: Date = Date(), waits: Bool = false,
    leavesWait: Bool = false
  ) -> LabelChanges {
    let now = clock()
    let wash = Self.gifWash.at(speed: speed)
    guard let state else {
      newLabels.reset()
      washStarts = [:]
      shapes = [:]
      ids = [:]
      ghosts = [:]
      holdBegan = nil
      return LabelChanges()
    }
    // With Labels, a signal's tips are one label, and one for its sounds (`PeakHold.forLabels`).
    let peaks = (readouts == .labels ? PeakHold.forLabels(state) : state).peaks
    nearby = PeakLog.nearby(state.graph)
    let picture = newLabels.next(
      peaks, nearby: nearby, continuing: continuing, now: moment, clock: now, lasting: wash.total,
      since: state.since, waits: waits, sweep: state.sweep)
    ids = picture.ids
    // A label leaving stays where it was and fades out whole: at once (`fade`), or with its leave sound (`startFade`).
    // One back is itself again, and one gone with its hold (another span, Clear Peaks) goes at once.
    let shownIDs = Set(picture.ids.values)
    if let began = holdBegan, began != state.since { ghosts = [:] }
    holdBegan = state.since
    ghosts = ghosts.filter { !shownIDs.contains($0.key) && !$0.value.over(at: now) }
    gaveWay.formIntersection(ghosts.keys)
    if continuing {
      // A label shown now on the same top, reading the same megahertz and decibels, is the signal's label: one leaving
      // there with the same words is that signal's too, its number handed to another peak in the same sweep, and goes
      // at once. Left to fade, the one signal showed two labels for its fade (1.8.0, an RFID inventory: "919 MHz 2 dBm"
      // twice, small at the top and whole below).
      let readings = peaks.map { ($0.column, Self.reading($0, unit: state.unit)) }
      for label in picture.leftLabels {
        guard let look = drawn[label.id] else { continue }
        if let was = shownReadings[label.id], !was.isEmpty,
          readings.contains(where: { abs($0.0 - label.column) <= nearby && $0.1 == was })
        {
          continue
        }
        ghosts[label.id] = Ghost(look: look, since: now, fade: leavesWait ? nil : (now, Self.fade(speed: speed)))
      }
    } else {
      ghosts = [:]
    }
    let changes = LabelChanges(
      entered: picture.newIDs, left: picture.leftLabels, gone: picture.goneLabels, ids: picture.ids)
    // Each wash as it began (a replay's speed may have changed since), a new one as now.
    let shown = Set(picture.ids.values)
    shapes = shapes.filter { shown.contains($0.key) }
    for id in picture.newIDs where !waits { shapes[id] = wash }
    #if DEBUG
      // The showcase's pictures of the wash (TINYSA_SCREEN_SHOWCASE_WASH=0.8): every label as new that long ago.
      if let age = Showcase.washAge {
        washStarts = [:]
        for peak in peaks where !peak.byHand { washStarts[peak.number] = (now - age, wash) }
        return changes
      }
    #endif
    washStarts = picture.washes.mapValues { ($0, wash) }
    for (number, start) in picture.washes { if let id = ids[number], let shape = shapes[id] { washStarts[number] = (start, shape) } }
    return changes
  }

  /// Label `id`'s wash begins now, as its sound does, in `shape` (a sonar ping's follows the ping), with Reduce Motion
  /// too: a slow change of colour, no movement. Whether it shows.
  @discardableResult
  func startWash(_ id: Int, _ shape: LabelWash) -> Bool {
    let now = clock()
    guard newLabels.startWash(id, clock: now, lasting: shape.total) else { return false }
    shapes[id] = shape
    washStarts = newLabels.washes(at: now).mapValues { ($0, Self.gifWash) }
    for (number, start) in newLabels.washes(at: now) {
      if let id = ids[number], let shape = shapes[id] { washStarts[number] = (start, shape) }
    }
    return true
  }

  /// A label leaving, shown as it was last drawn: waiting for its leave sound at full (`fade` nil), or fading out.
  struct Ghost {
    struct Look {
      var frame: CGRect
      var words: String
      var byHand: Bool
      var arrow: (CGPoint, CGPoint)?
      /// Left waiting for its sound: it fades out from its dim state.
      var dim = false
      /// A number's tag (Box), not a label.
      var tag = false
      /// The held line's piece under its peak as it was drawn, valley to valley, kept with it (`PeakHold.kept`), drawn
      /// where it stands above the line drawn now (`PeakHold.standing`).
      var line: PeakHold.LineKept?
      /// The picture it was drawn over, in the overlay's layer, and its points to the screen's pixel.
      var picture: CGRect
      var scale: CGFloat

      /// The same over the picture in `rect` now, `scale` points to the screen's pixel: as the window changes size, a
      /// label leaving stays where it was in the picture, not where the picture used to be in the window.
      func fitted(to rect: CGRect, scale: CGFloat) -> Look {
        guard (rect, scale) != (picture, self.scale), self.scale > 0 else { return self }
        let t = CGAffineTransform(translationX: rect.minX, y: rect.maxY)
          .scaledBy(x: scale / self.scale, y: scale / self.scale)
          .translatedBy(x: -picture.minX, y: -picture.maxY)
        var look = self
        look.frame = frame.applying(t)
        look.arrow = arrow.map { ($0.0.applying(t), $0.1.applying(t)) }
        look.picture = rect
        look.scale = scale
        return look
      }

      /// Inside `view`, shifted in only as far as it must be, its arrow's start with it: a label leaving in the room
      /// above the picture as the window shrinks stays whole on the screen for its fade, never cut off at the edge.
      func kept(within view: CGRect) -> Look {
        func shift(_ low: CGFloat, _ high: CGFloat, _ min: CGFloat, _ max: CGFloat) -> CGFloat {
          low < min ? min - low : high > max ? Swift.max(max - high, min - low) : 0
        }
        let dx = shift(frame.minX, frame.maxX, view.minX, view.maxX)
        let dy = shift(frame.minY, frame.maxY, view.minY, view.maxY)
        guard dx != 0 || dy != 0 else { return self }
        var look = self
        look.frame = frame.offsetBy(dx: dx, dy: dy)
        look.arrow = arrow.map { (CGPoint(x: $0.0.x + dx, y: $0.0.y + dy), $0.1) }
        return look
      }
    }

    var look: Look
    /// When it left, and when its fade began and its shape (from 1 to 0).
    var since: CFTimeInterval
    var fade: (start: CFTimeInterval, shape: LabelWash)?

    /// Whether it has faded out, or waited longer than any sound would keep it (`waitsAtMost`).
    func over(at now: CFTimeInterval) -> Bool {
      if let fade { return now - fade.start >= fade.shape.total }
      return now - since > PeakOverlay.waitsAtMost
    }

    /// How much of it shows `age` seconds into its fade.
    func shown(at now: CFTimeInterval) -> Double {
      guard let fade else { return 1 }
      return fade.shape.amount(at: max(0, now - fade.start))
    }
  }

  /// How much of a waiting label's edge, arrow and words shows: translucent, over its box's background as ever.
  nonisolated static let waitingOpacity: CGFloat = 0.3

  /// A label waiting for its sound: its edge and words faint, its box as it is.
  private static func dim(_ box: CALayer, words: CALayer) {
    if let edge = box.borderColor, let faint = edge.copy(alpha: edge.alpha * waitingOpacity) { box.borderColor = faint }
    words.opacity = Float(waitingOpacity)
  }

  /// Every label waiting for its sound lights now, the usual way (the sounds turned off, a replay begins).
  @discardableResult
  func lightWaiting() -> Bool {
    let waiting = newLabels.waitingIDs
    for id in waiting { startWash(id, Self.gifWash) }
    return !waiting.isEmpty
  }

  /// The standard fade of a label leaving: as long as a new label's wash at `speed` (4 s at the speed it happened),
  /// easing out.
  nonisolated static func fade(speed: Double = 1) -> LabelWash { fade(lasting: LabelWash.onScreen(speed: speed)) }

  /// The standard fade of a label leaving lasting `lasting`: from full, easing out.
  nonisolated static func fade(lasting: TimeInterval) -> LabelWash {
    LabelWash(held: 0, fade: lasting, strength: 1, color: PeakLook.Color(red: 0, green: 0, blue: 0))
  }
  /// The longest a label leaving waits for its sound: past it, it fades out anyway.
  nonisolated static let waitsAtMost: CFTimeInterval = 30

  /// How many labels leaving kept their peaks in the line drawn last.
  private var keptLast = 0

  /// When the drawn line next lets go of a leaving label's peak: as its fade ends, or it has waited its longest for
  /// its sound. The line is drawn again then, as nothing else may draw it.
  var nextPeakLetGo: CFTimeInterval? {
    let now = clock()
    return ghosts.filter { !gaveWay.contains($0.key) && $0.value.look.line != nil && !$0.value.over(at: now) }
      .values.map { $0.fade.map { $0.start + $0.shape.total } ?? $0.since + Self.waitsAtMost }.min()
  }

  /// The time washes and fades go by: Core Animation's (tests move their own on).
  var clock: () -> CFTimeInterval = CACurrentMediaTime

  /// Labels leaving that gave way to a new peak under them, gone at once (`givingWay`), their leave sounds left out.
  private var gaveWay = Set<Int>()
  /// How long a label leaving that gives way takes to go: none. Its box, its arrow and its peak in the held line go in
  /// the drawing that gives its room to another, as a GIF has them. With 0.3 s, its peak left the line at once while its
  /// box and arrow faded: an arrow at nothing, the owner's "a definite error" (a label's peak stays in the held line
  /// till the label has gone), and a box at full strength under the label taking its place.
  nonisolated static let givingWay: TimeInterval = 0

  /// Whether label `id`, leaving, gave way to a new peak under it: its leave sound is left out (`PeakSounds`).
  func gaveWay(_ id: Int) -> Bool { gaveWay.contains(id) }

  /// A path's runs of points, in order (a piece of the line: a run from each move, through its lines).
  static func runs(of path: CGPath) -> [[CGPoint]] {
    var runs: [[CGPoint]] = []
    path.applyWithBlock { element in
      switch element.pointee.type {
      case .moveToPoint: runs.append([element.pointee.points[0]])
      case .addLineToPoint: if runs.isEmpty { runs.append([]) }; runs[runs.count - 1].append(element.pointee.points[0])
      default: break
      }
    }
    return runs
  }

  /// The labels leaving, by their own numbers, and every label's look as last drawn.
  private var ghosts: [Int: Ghost] = [:]
  private var drawn: [Int: Ghost.Look] = [:]
  /// The megahertz and the level each label drawn last showed, by its id, as its words have them (`reading`).
  private var shownReadings: [Int: [String]] = [:]

  /// A label's megahertz and level lines, as its words have them ("919 MHz", "2 dBm"): none before its levels are read.
  static func reading(_ peak: PeakHold.Peak, unit: String?) -> [String] {
    guard peak.frequency != nil, peak.level != nil else { return [] }
    return Array(peak.label(hours24: false, unit: unit).suffix(2))
  }

  /// Label `id`, leaving, fades out now in `shape` (its leave sound's: a return's follows the return), or the standard
  /// way (nil). Whether it was leaving.
  @discardableResult
  func startFade(_ id: Int, _ shape: LabelWash? = nil, age: TimeInterval = 0) -> Bool {
    guard ghosts[id] != nil else { return false }
    guard !gaveWay.contains(id) else { return true }  // its quick fade keeps its course
    ghosts[id]?.fade = (clock() - age, shape ?? Self.fade())
    return true
  }

  /// Every label leaving that waits for its sound fades out now (the sounds turned off, a replay begins).
  @discardableResult
  func fadeWaiting() -> Bool {
    let waiting = ghosts.filter { $0.value.fade == nil }.map(\.key).sorted()
    for id in waiting { startFade(id) }
    return !waiting.isEmpty
  }

  #if DEBUG
    /// How many labels leaving keep their peaks in the held line drawn last (the tests).
    var keptPeaks: Int { keptLast }
    /// The held line's rows as drawn last, the leaving labels' peaks kept in it (the tests).
    private(set) var lineRowsDrawn: [Int?] = []
    /// How many labels leaving were drawn last, and their opacities (the tests).
    var leavingDrawn: [Float] { marksLeaving }

    /// The labels leaving, by their own numbers: whether each fades, and how long (the tests).
    var leaving: [Int: TimeInterval?] { ghosts.mapValues { $0.fade.map(\.shape.total) } }
  #endif

  /// The opacities of the labels leaving drawn last.
  private var marksLeaving: [Float] = []

  /// The labels leaving, drawn as they were, beneath the others, each fading as its fade says.
  private func drawGhosts(font: NSFont, padding: CGFloat, scale: CGFloat, contentsScale: CGFloat) {
    let now = clock()
    marksLeaving = []
    #if DEBUG
      leavingBoxes = []
    #endif
    let onFill = PeakColor.words(on: labelColor)
    for (id, ghost) in ghosts.sorted(by: { $0.key < $1.key }) where !ghost.over(at: now) {
      let group = CALayer()
      group.frame = layer.bounds
      if let (from, to) = ghost.look.arrow {
        let arrow = arrow(from: from, to: to, scale: scale)
        if ghost.look.dim { arrow.opacity = Float(Self.waitingOpacity) }
        group.addSublayer(arrow)
      }
      let box: CALayer
      let words: CATextLayer
      if ghost.look.tag {
        // A number's tag, as the tags are drawn.
        box = CALayer()
        box.backgroundColor = (ghost.look.byHand ? labelColor : color).cgColor
        box.cornerRadius = 2 * scale
        words = text(ghost.look.words, font: font, color: ghost.look.byHand ? onFill : .black, contentsScale: contentsScale)
        words.frame = CGRect(x: 2 * scale, y: 0, width: ghost.look.frame.width - 4 * scale, height: ghost.look.frame.height)
      } else {
        box = ghost.look.byHand ? filledBox(scale: scale) : labelBox(ghost.look.frame.size, scale: scale)
        words = text(
          ghost.look.words, font: font, color: ghost.look.byHand ? onFill : look.words, contentsScale: contentsScale,
          centred: true)
        words.frame = CGRect(
          x: padding, y: padding, width: ghost.look.frame.width - 2 * padding,
          height: ghost.look.frame.height - 2 * padding)
      }
      box.frame = ghost.look.frame
      if ghost.look.dim { Self.dim(box, words: words) }
      box.addSublayer(words)
      group.addSublayer(box)
      group.opacity = Float(ghost.shown(at: now))
      marksLeaving.append(group.opacity)
      #if DEBUG
        leavingBoxes.append((ghost.look.frame, ghost.look.words + (gaveWay.contains(id) ? " (gave way)" : "") + (ghost.fade == nil ? " (waiting)" : ""), group.opacity))
      #endif
      if let fade = ghost.fade {
        // Run by Core Animation from its fade's start, as a wash is.
        let total = fade.shape.total
        let steps = max(40, fade.shape.curve?.count ?? 0)
        let times = (0...steps).map { total * Double($0) / Double(steps) }
        let out = CAKeyframeAnimation(keyPath: "opacity")
        out.values = times.map { fade.shape.amount(at: $0) }
        out.keyTimes = times.map { NSNumber(value: $0 / total) }
        out.beginTime = fade.start
        out.duration = total
        out.fillMode = .both
        out.isRemovedOnCompletion = false
        group.add(out, forKey: "fade")
      }
      marks.addSublayer(group)
    }
  }

  /// Each label washing's wash, by its own number, and its labels' own numbers by their numbers, as last shown.
  private var shapes: [Int: LabelWash] = [:]
  private var ids: [Int: Int] = [:]
  private var nearby = 3

  /// What came and went on a picture: the labels new on it, the ones that left it and the ones gone for good, in order, by their own
  /// numbers (`NewLabels`), and every label's own number by its number.
  struct LabelChanges: Equatable {
    var entered: [Int] = []
    /// The labels that left the graph with it, and the ones gone for good by now.
    var left: [NewLabels.Gone] = []
    var gone: [NewLabels.Gone] = []
    var ids: [Int: Int] = [:]
  }

  /// The labels gone for good by now, with no new picture (`NewLabels.goneLabels`), and when the next one away will
  /// have, if it doesn't come back.
  func labelsGone(now: Date = Date()) -> [NewLabels.Gone] { newLabels.goneLabels(now: now) }
  var nextLabelGone: Date? { newLabels.leaving }
  /// Whether label `id` still shows, or is away a moment; whether one gone shows again.
  func shows(_ id: Int) -> Bool { newLabels.shows(id) }
  func onGraph(_ id: Int) -> Bool { newLabels.onGraph(id) }

  /// Label `id`, leaving, goes at once: another shows at its place.
  func dropGhost(_ id: Int) { ghosts[id] = nil }
  func showsAgain(_ gone: NewLabels.Gone) -> Bool { newLabels.showsAgain(gone, nearby: nearby) }

  #if DEBUG
    /// The labels washing now, by number, and how long each one's wash is (the tests).
    var washing: [Int: TimeInterval] { washStarts.mapValues(\.wash.total) }
  #endif

  init() {
    faint.fillColor = nil
    faint.lineJoin = .round
    layer.addSublayer(faint)
    line.fillColor = nil
    line.lineWidth = 1.5
    line.lineJoin = .round
    line.shadowOpacity = 0.8
    line.shadowRadius = 1
    line.shadowOffset = .zero
    layer.addSublayer(line)
    layer.addSublayer(marks)
    layer.zPosition = Self.zPosition
  }

  /// The hold over the picture in `rect`, `scale` points to the screen's pixel, drawn only over the screen's first
  /// `across` pixels from its left (all of it when nil): none over the analyzer's keypad, the graph left of its menu.
  func show(_ state: PeakHold.State?, in rect: CGRect, scale: CGFloat, contentsScale: CGFloat, across: Int? = nil) {
    // With Labels, a signal's tips are one label (`PeakHold.forLabels`).
    let state = readouts == .labels ? state.map(PeakHold.forLabels) : state
    self.state = state
    let showing = CACurrentMediaTime()
    defer { flight.shown(seconds: CACurrentMediaTime() - showing) }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    textsHanded = [:]
    defer {
      // The words' layers this drawing didn't use go; those it did are kept for the next.
      for key in Array(texts.keys) {
        let used = textsHanded[key] ?? 0
        if used == 0 { texts[key] = nil } else if texts[key]!.count > used { texts[key]!.removeLast(texts[key]!.count - used) }
      }
      CATransaction.commit()
    }
    layer.frame = layer.superlayer?.bounds ?? rect
    marks.sublayers = nil
    keptLast = 0
    boxes = []
    ringsDrawn = 0
    if let across {
      let mask = layer.mask ?? CALayer()
      mask.backgroundColor = NSColor.black.cgColor
      mask.frame = CGRect(x: 0, y: 0, width: max(0, rect.minX + CGFloat(across) * scale), height: layer.bounds.height)
      layer.mask = mask
    } else {
      layer.mask = nil
    }
    func point(_ column: Int, _ row: Int) -> CGPoint {
      CGPoint(x: rect.minX + (CGFloat(column) + 0.5) * scale, y: rect.maxY - (CGFloat(row) + 0.5) * scale)
    }
    // The markers' rings, with or without peaks of the app's own under them.
    if scale > 0, across != 0 {
      for spot in spots { marks.addSublayer(ring(around: point(spot.x, spot.y), scale: scale)) }
      ringsDrawn = spots.count
    }
    guard let state, scale > 0, across != 0 else {
      line.path = nil
      faint.path = nil
      return
    }
    // The labels leaving over the picture as it is now: the window may have changed size since they were drawn.
    for (id, ghost) in ghosts {
      ghosts[id]?.look = ghost.look.fitted(to: rect, scale: scale).kept(within: layer.bounds)
    }
    // New labels keep clear of those leaving, waiting for their sound or fading (`PeakLabels.Taken`), in the
    // picture's top-down points: their boxes, arrows and peaks, as the line keeps them.
    // One over a peak's top now gives way: no label of that peak could keep clear of it. It fades out quickly, its
    // peak gone from the line at once, its leave sound left out (`gaveWay`), and is gone for the labels.
    let now = clock()
    var taken: [PeakLabels.Taken] = []
    var takenIDs: [Int] = []
    if readouts == .labels {
      func inPicture(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - rect.minX, y: rect.maxY - point.y) }
      let peakTops = state.peaks.map { CGPoint(x: (CGFloat($0.column) + 0.5) * scale, y: (CGFloat($0.row) + 0.5) * scale) }
      // In the order they came (their ids), never the dictionary's: it differs from one launch of the app to the next,
      // and the layout with it (1.8.0: replays of one capture under three hash seeds gave three layouts).
      for (id, ghost) in ghosts.sorted(by: { $0.key < $1.key }) where !ghost.over(at: now) && !gaveWay.contains(id) {
        let f = ghost.look.frame
        let spot = PeakLabels.Taken(
          rect: CGRect(x: f.minX - rect.minX, y: rect.maxY - f.maxY, width: f.width, height: f.height),
          arrow: ghost.look.arrow.map { (inPicture($0.0), inPicture($0.1)) },
          line: ghost.look.line.map { kept in
            // Its peak where the line keeps it, standing out of the line as it is now.
            PeakHold.standing(kept, over: state.lineRows).map { run in
              run.map { inPicture(point(state.graph.left + $0.i, $0.row)) }
            }
          } ?? [])
        if spot.covers(peakTops, gap: CGFloat(PeakLabels.labelGap) * scale) {
          startFade(id, Self.fade(lasting: Self.givingWay))
          gaveWay.insert(id)
        } else {
          taken.append(spot)
          takenIDs.append(id)
        }
      }
    }
    // The line as it's drawn (`lineRows`), each leaving label's peak kept in it whole till the label has gone
    // (`PeakHold.line(_:keeping:)`). With Line at peak minimum, all of it faint, and over that, at full strength,
    // each segment that rises above the flat part (`PeakHold.risen`). Drawn again after the labels where a label
    // leaving gives way to them.
    func drawLine() {
      let color = look.line(self.color)
      line.strokeColor = color.cgColor
      line.shadowColor = look.halo.cgColor
      let keeping = ghosts.sorted { $0.key < $1.key }.filter { !$0.value.over(at: now) && !gaveWay.contains($0.key) }
        .compactMap(\.value.look.line)
      keptLast = keeping.count
      let lineRows = PeakHold.line(state.lineRows, keeping: keeping)
      #if DEBUG
        lineRowsDrawn = lineRows
      #endif
      let risen = PeakHold.risen(state, rows: lineRows)
      func path(_ wanted: (Int) -> Bool) -> CGMutablePath {
        let path = CGMutablePath()
        var drawing = false
        for (i, row) in lineRows.enumerated() {
          guard let row else {
            drawing = false
            continue
          }
          let p = point(state.graph.left + i, row)
          if drawing, wanted(i) {
            path.addLine(to: p)
          } else {
            path.move(to: p)
          }
          drawing = true
        }
        return path
      }
      if let risen {
        faint.path = path { _ in true }
        faint.strokeColor = color.withAlphaComponent(color.alphaComponent * PeakHold.flatOpacity).cgColor
        faint.lineWidth = max(1, scale * 0.75)
        line.path = path { risen[$0] }
      } else {
        faint.path = nil
        line.path = path { _ in true }
      }
      line.lineWidth = max(1, scale * 0.75)
    }
    drawLine()

    let font = NSFont.monospacedDigitSystemFont(ofSize: max(8, 5.5 * scale), weight: .semibold)
    // A ring for each peak a wanted row names: one a peak, however many rows name it, none for a row whose peak
    // isn't in the picture.
    let ringed = state.peaks.filter { peak in highlighted.contains { $0.matches(peak, in: state.graph) } }
    ringsDrawn += ringed.count
    for peak in ringed { marks.addSublayer(ring(around: point(peak.column, peak.row), scale: scale)) }
    // From the picture's top-down points to the layer's.
    func inLayer(_ point: CGPoint) -> CGPoint { CGPoint(x: rect.minX + point.x, y: rect.maxY - point.y) }
    guard readouts != .labels else {
      // By each peak (above it, where there's room): when, the megahertz and the level, centred, placed as a GIF
      // places them.
      // The words as far in from the edge's inside as they were from a one-point edge.
      let padding = 2 * scale + (Self.labelEdge - 1)
      // A label added by hand: filled in the labels' colour, its words black, or white where that reads better.
      let onFill = PeakColor.words(on: labelColor)
      // Each in every form it may take: whole, and smaller where it doesn't fit whole near its peak.
      let forms = PeakLabels.forms
      let wholes = state.peaks.map { $0.label(hours24: hours24, unit: state.unit) }
      let formTexts = state.peaks.indices.map { k in
        forms.map { form in
          text(
            PeakLabels.lines(wholes[k], in: form).joined(separator: "\n"), font: font,
            color: state.peaks[k].byHand ? onFill : look.words, contentsScale: contentsScale, centred: true)
        }
      }
      let sizes = formTexts.indices.map { k in
        zip(forms, formTexts[k]).map { form, text in
          let size = text.preferredFrameSize()
          return CGSize(width: size.width + 2 * padding, height: size.height + 2 * padding)
        }
      }
      // The window's room above the picture, empty there: labels go up there as they go higher in the graph.
      // As much as the labels' room may ask for, at most: a tall window's empty space isn't searched all the way up.
      let most = CGFloat(LabelRoom.steps + 1) * LabelRoom.step * scale
      let above = Self.roomAbove ? min(max(0, layer.bounds.maxY - rect.maxY), most) : 0
      // The room above each further step of the labels' room would give, in this layout's points: laid out with each
      // too, to say how many steps the labels want (`LabelRoom.stepsWanted`).
      let more = Self.roomAbove ? (roomsAbove?() ?? []).map { min($0 * scale, most) } : []
      // The step taken only to spare a label drawn smaller (`LabelRoom.lastResort`).
      let lastResort = Self.roomAbove ? self.lastResort?() : nil
      // The picture scaled (the window resized, or the labels' room made): the labels where they were on it, not
      // laid out afresh, and no move of theirs.
      if let was = labelScale, was != scale, was > 0 { labelMemory.rescale(by: scale / was) }
      labelScale = scale
      let (tops, places, chosen, gone) = place(
        sizes, forms, for: state, scale: scale, gap: PeakLabels.labelGap, memory: labelMemory, taken: taken,
        above: above, more: more, lastResort: lastResort)
      // As drawn, for a drawing that waits for its next layout (`asItWas`).
      if !lastLayout.waiting { labelMemory.noteDrawn(places, forms: chosen, tops: tops, for: state) }
      // Not a replay's: a recording and the next replay go by the live screen's.
      if replay == nil, !lastLayout.cached, let noted = labelMemory.places(scale: scale, at: Date()) {
        labelsNoted?(noted)
      }
      if !lastLayout.cached {
        // How much of the room above the picture the labels take, in the screen's pixels, and whether they want more:
        // the window makes it (`LabelRoom`).
        let highest = places.filter { $0.rect != .zero }.map(\.rect.minY).min() ?? 0
        roomAtTop?(stepsWanted, max(0, -highest) / scale)
      }
      // A label leaving that left a new label no spot even at its smallest gives way, as one over a top does: it
      // fades out quickly, its peak gone from the line at once.
      if !gone.isEmpty {
        for k in gone.sorted() where k < takenIDs.count {
          startFade(takenIDs[k], Self.fade(lasting: Self.givingWay))
          gaveWay.insert(takenIDs[k])
        }
        drawLine()
      }
      // Each label in the form it takes.
      let texts = zip(formTexts, chosen).map { texts, form in texts[forms.firstIndex(of: form) ?? 0] }
      let words = state.peaks.indices.map { k in
        PeakLabels.lines(wholes[k], in: chosen[k]).joined(separator: "\n")
      }
      labelsDrawn = Set(zip(state.peaks, places).filter { $0.1.rect != .zero }.map { $0.0.number })
      #if DEBUG
        lastForms = (
          zip(places, chosen).filter { $0.0.rect != .zero }.map(\.1), lastLayout.cached ? nil : lastLayout.seconds
        )
      #endif
      flight.drew(
        state, places: places, forms: chosen, words: words, dim: newLabels.waitingNumbers, leaving: taken.count,
        layout: lastLayout, scale: scale)
      // Labels leaving, beneath the others, the layout not counting them (`Ghost`).
      drawGhosts(font: font, padding: padding, scale: scale, contentsScale: contentsScale)
      let before = drawn
      drawn = [:]
      shownReadings = [:]
      for (k, (peak, (place, top))) in zip(state.peaks, zip(places, tops)).enumerated() where place.rect != .zero {
        guard let id = ids[peak.number] else { continue }
        shownReadings[id] = Self.reading(peak, unit: state.unit)
        let r = place.rect
        drawn[id] = Ghost.Look(
          frame: CGRect(x: rect.minX + r.minX, y: rect.maxY - r.maxY, width: r.width, height: r.height),
          words: words[k], byHand: peak.byHand, arrow: place.arrowStart.map { (inLayer($0), inLayer(top)) },
          dim: newLabels.waitingNumbers.contains(peak.number),
          line: state.kept(under: peak) ?? before[id]?.line,  // as it last held it
          picture: rect, scale: scale)
      }
      // A label new and waiting for its sound: its box solid, its edge, arrow and words faint till the sound.
      let dim = newLabels.waitingNumbers
      for (peak, (place, top)) in zip(state.peaks, zip(places, tops)) where place.rect != .zero {
        if let start = place.arrowStart {
          let arrow = arrow(from: inLayer(start), to: inLayer(top), scale: scale)
          if dim.contains(peak.number) { arrow.opacity = Float(Self.waitingOpacity) }
          marks.addSublayer(arrow)
        }
      }
      for (peak, (text, place)) in zip(state.peaks, zip(texts, places)) where place.rect != .zero {
        let r = place.rect
        let frame = CGRect(x: rect.minX + r.minX, y: rect.maxY - r.maxY, width: r.width, height: r.height)
        let box =
          peak.byHand
          ? filledBox(scale: scale) : labelBox(frame.size, scale: scale, washFrom: washStarts[peak.number])
        box.frame = frame
        text.frame = CGRect(x: padding, y: padding, width: r.width - 2 * padding, height: r.height - 2 * padding)
        if dim.contains(peak.number) { Self.dim(box, words: text) }
        box.addSublayer(text)
        marks.addSublayer(box)
        boxes.append((box.frame, peak.column, peak.row))
      }
      #if DEBUG
        Self.drewLabels?(
          zip(places, words).filter { $0.0.rect != .zero }.map { place, words in
            let r = place.rect
            return (CGRect(x: rect.minX + r.minX, y: rect.maxY - r.maxY, width: r.width, height: r.height), words)
          }, leavingBoxes, lastLayout.waiting)
        Self.drewArrows?(
          zip(state.peaks, places).filter { $0.1.rect != .zero }.map { ($0.0.number, $0.1.arrowStart != nil) },
          lastLayout.waiting)
      #endif
      return
    }

    // Each peak's number in a tag of the hold's colour, placed as the labels are: right above its peak, centred,
    // where there's room; else higher with an arrow, aside or below.
    // A tag's number in black on the hold's colour; on the labels' colour (one added by hand), black or white as
    // reads better.
    let onLabelColor = PeakColor.words(on: labelColor)
    let tags = state.peaks.map {
      text("\($0.number)", font: font, color: $0.byHand ? onLabelColor : .black, contentsScale: contentsScale)
    }
    let sizes = tags.map { tag in
      let size = tag.preferredFrameSize()
      return CGSize(width: size.width + 4 * scale, height: size.height)
    }
    let (tops, places, _, _) = place(
      sizes.map { [$0] }, [.full], for: state, scale: scale, gap: PeakLabels.tagGap, memory: tagMemory)
    // Tags leaving, beneath the others, as labels leave (`Ghost`).
    drawGhosts(font: font, padding: 0, scale: scale, contentsScale: contentsScale)
    let before = drawn
    drawn = [:]
    for (peak, (place, top)) in zip(state.peaks, zip(places, tops)) where place.rect != .zero {
      guard let id = ids[peak.number] else { continue }
      let r = place.rect
      drawn[id] = Ghost.Look(
        frame: CGRect(x: rect.minX + r.minX, y: rect.maxY - r.maxY, width: r.width, height: r.height),
        words: "\(peak.number)", byHand: peak.byHand, arrow: place.arrowStart.map { (inLayer($0), inLayer(top)) },
        tag: true, line: state.kept(under: peak) ?? before[id]?.line, picture: rect, scale: scale)
    }
    for (place, top) in zip(places, tops) where place.rect != .zero {
      if let start = place.arrowStart { marks.addSublayer(arrow(from: inLayer(start), to: inLayer(top), scale: scale)) }
    }
    for (peak, (tag, place)) in zip(state.peaks, zip(tags, places)) where place.rect != .zero {
      let box = CALayer()
      box.backgroundColor = (peak.byHand ? labelColor : color).cgColor  // one added by hand in the labels' colour
      box.cornerRadius = 2 * scale
      let r = place.rect
      box.frame = CGRect(x: rect.minX + r.minX, y: rect.maxY - r.maxY, width: r.width, height: r.height)
      tag.frame = CGRect(x: 2 * scale, y: 0, width: r.width - 4 * scale, height: r.height)
      box.addSublayer(tag)
      marks.addSublayer(box)
      boxes.append((box.frame, peak.column, peak.row))
    }

    // The readouts, when the labels have been read: past ten peaks, two columns of them under the hold's period, so
    // the box isn't as tall as the graph.
    let lines = state.readouts(hours24: hours24)
    guard readouts == .box, let title = lines.first else { return }
    let peaks = Array(lines.dropFirst())
    let split = peaks.count > 10 ? (peaks.count + 1) / 2 : peaks.count
    let readout = text(
      ([title] + peaks.prefix(split)).joined(separator: "\n"), font: font, color: look.words, contentsScale: contentsScale)
    let rest = Array(peaks.dropFirst(split))
    let more = rest.isEmpty
      ? nil : text(([""] + rest).joined(separator: "\n"), font: font, color: look.words, contentsScale: contentsScale)
    let first = readout.preferredFrameSize()
    let second = more?.preferredFrameSize() ?? .zero
    let gap = more == nil ? 0 : 8 * scale
    let size = CGSize(width: first.width + gap + second.width, height: max(first.height, second.height))
    let box = readoutBox(scale: scale, edge: color)
    let padding = 3 * scale
    // At the emptiest spot the hold found, kept inside the graph.
    let corner = point(0, state.quietSpot.y)
    let left = CGFloat(state.readoutsLeft(width: Double((size.width + 2 * padding) / scale)))
    box.frame = CGRect(
      x: corner.x + left * scale, y: corner.y - size.height - 2 * padding, width: size.width + 2 * padding,
      height: size.height + 2 * padding)
    readout.frame = CGRect(x: padding, y: padding, width: first.width, height: size.height)
    box.addSublayer(readout)
    if let more {
      more.frame = CGRect(x: padding + first.width + gap, y: padding, width: second.width, height: size.height)
      box.addSublayer(more)
    }
    marks.addSublayer(box)
  }

  /// Where boxes of `sizes` go, one for each of `state`'s peaks, top-down in the picture's points from its top left,
  /// and the peaks' tops: as `PeakLabels` places labels, `gap` of the screen's pixels from their peaks, the oldest
  /// peak's first, inside the graph, off the held line and the other tops where they can, each where it was last frame
  /// unless it must move (`memory`).
  ///
  /// Laid out off the main thread with no time limit, so the labels are as good however busy the Mac is: a limit cut
  /// layouts short on a busy Mac, labels took their smallest forms and stayed so with room to spare, and moved out and
  /// back (1.8.0 builds 891 to 894, an RFID inventory at a load of 10). Till a layout's ready, each label is drawn where
  /// it was (`memory`), its arrow to its peak's top as it is now, and one with no place yet waits, undrawn. A layout
  /// that comes back for things since changed is where the next one starts from, and only the newest waits its turn.
  private func place(
    _ sizes: [[CGSize]], _ forms: [PeakLabels.Form], for state: PeakHold.State, scale: CGFloat, gap: Int,
    memory: LabelMemory, taken: [PeakLabels.Taken] = [], above: CGFloat = 0, more: [CGFloat] = [], lastResort: Int? = nil
  ) -> (tops: [CGPoint], places: [PeakLabels.Place], forms: [PeakLabels.Form], gone: Set<Int>) {
    if memory === labelMemory, let replay {
      // A replay: as the window drew them then, where they fit in the room above the picture it has or can make.
      let room = max(above, more.max() ?? 0)
      if let was = replay.labels?.asDrawn(state, sizes: sizes, forms: forms, scale: scale, room: room, taken: taken) {
        let highest = -(was.places.map(\.rect.minY).min() ?? 0)
        stepsWanted = highest <= above + 1 ? 0 : (more.firstIndex { $0 >= highest - 1 }.map { $0 + 1 } ?? 0)
        memory.rememberDrawn(was.places, forms: was.forms, for: state)
        replayed.asDrawn += 1
        lastLayout = LabelFlight.Layout(why: "a replay, as they were drawn")
        return was
      }
      if !state.peaks.isEmpty { replayed.laidOut += 1 }
    }
    // The same as last time (a wash or a fade begun, the pointer over a row): the layout as it was, not worked out again.
    let key = PlaceKey(
      state: state, sizes: sizes, forms: forms, scale: scale, gap: gap, above: above, more: more,
      lastResort: lastResort, flatLine: PeakHold.flatLine,
      taken: taken.map { PlaceKey.Spot(rect: $0.rect, from: $0.arrow?.from, to: $0.arrow?.to, line: $0.line) })
    let id = ObjectIdentifier(memory)
    if let last = laidOut[id], last.key == key {
      lastLayout = arrived.removeValue(forKey: id) ?? LabelFlight.Layout(cached: true)
      return last.result
    }
    let asked = CACurrentMediaTime()
    if Self.inline {
      let out = Self.layOut(
        sizes, forms, for: state, scale: scale, gap: gap, memory: memory, taken: taken, above: above, more: more,
        lastResort: lastResort)
      lastLayout = LabelFlight.Layout(
        fresh: out.fresh, far: out.far, left: out.left, why: out.why, seconds: CACurrentMediaTime() - asked)
      if memory === labelMemory {
        notePressed(out.pressed)
        stepsWanted = out.wants
      }
      layouts += 1
      laidOut[id] = (key, out.result)
      return out.result
    }
    lay(key, id: id, asked: asked) {
      Self.layOut(
        sizes, forms, for: state, scale: scale, gap: gap, memory: memory, taken: taken, above: above, more: more,
        lastResort: lastResort)
    }
    lastLayout = LabelFlight.Layout(cached: true, waiting: true)
    return Self.asItWas(sizes, forms, for: state, scale: scale, gap: gap, memory: memory)
  }

  /// Lays out on the labels' queue, unless one's under way for that memory: then this waits, the newest only.
  private func lay(_ key: PlaceKey, id: ObjectIdentifier, asked: CFTimeInterval, _ work: @escaping @Sendable () -> Laid) {
    guard !laying.contains(id) else {
      waiting[id] = { [weak self] in self?.lay(key, id: id, asked: asked, work) }
      return
    }
    laying.insert(id)
    let box = KeyBox(key)
    Self.queue.async {
      let began = CACurrentMediaTime()
      let out = work()
      let took = CACurrentMediaTime() - began
      DispatchQueue.main.async { [weak self] in
        MainActor.assumeIsolated {
          guard let self else { return }
          self.laying.remove(id)
          if id == ObjectIdentifier(self.labelMemory) {
            self.notePressed(out.pressed)
            self.stepsWanted = out.wants
          }
          self.layouts += 1
          self.laidOut[id] = (box.key, out.result)
          self.arrived[id] = LabelFlight.Layout(
            fresh: out.fresh, far: out.far, left: out.left, why: out.why, seconds: took,
            waited: CACurrentMediaTime() - asked)
          if let next = self.waiting.removeValue(forKey: id) { next() }
          self.laidOutNow?()
        }
      }
    }
  }

  /// The labels as they were till the layout's ready: each as the window last drew it, where it was and with an arrow or
  /// none (`LabelMemory.lastDrawn`), else where `memory` has it, in its form, its arrow aimed at its peak's top as it is
  /// now; those with no place yet at `.zero`, not drawn.
  static func asItWas(
    _ sizes: [[CGSize]], _ forms: [PeakLabels.Form], for state: PeakHold.State, scale: CGFloat, gap: Int,
    memory: LabelMemory
  ) -> (tops: [CGPoint], places: [PeakLabels.Place], forms: [PeakLabels.Form], gone: Set<Int>) {
    let tops = state.peaks.map { CGPoint(x: (CGFloat($0.column) + 0.5) * scale, y: (CGFloat($0.row) + 0.5) * scale) }
    var aims = tops
    let previous = memory.previous(for: state)
    let previousForms = memory.previousForms(for: state)
    let drawn = memory.lastDrawn(for: state)
    var places: [PeakLabels.Place] = []
    var chosen: [PeakLabels.Form] = []
    for k in state.peaks.indices {
      let form = (k < previousForms.count ? previousForms[k] : nil) ?? forms[0]
      let last = k < drawn.count ? drawn[k] : nil
      guard k < previous.count, let was = last?.rect ?? previous[k], k < sizes.count,
        let size = forms.firstIndex(of: form).flatMap({ $0 < sizes[k].count ? sizes[k][$0] : nil })
      else {
        places.append(PeakLabels.Place(rect: .zero))
        chosen.append(forms[0])
        continue
      }
      let rect = CGRect(x: was.midX - size.width / 2, y: was.midY - size.height / 2, width: size.width, height: size.height)
      let top = tops[k]
      // An arrow where the window last drew one. A label beside its peak has none, and with a test of its own it had
      // one here for the 3 to 15 ms until its layout came, a flash between its side and its peak (915 MHz at 08:31,
      // build 1057; in 22 to 46% of layouts over five raw captures). Only where none was drawn yet, right over its top.
      let touching =
        last.map { !$0.arrow }
        ?? (rect.maxY <= top.y && rect.maxY >= top.y - CGFloat(gap) * scale * 3 && rect.minX <= top.x
          && rect.maxX >= top.x)
      // Its arrow to a real tip where its signal's tips are joined (`PeakLabels.aimed`).
      let aim = touching ? top : state.peaks[k].tip.map { CGPoint(x: (CGFloat($0) + 0.5) * scale, y: top.y) } ?? top
      aims[k] = aim
      places.append(PeakLabels.Place(rect: rect, arrowStart: touching ? nil : PeakLabels.arrow(from: rect, to: aim).from))
      chosen.append(form)
    }
    return (aims, places, chosen, [])
  }

  /// What a layout gave: its places, and for the flight recorder the labels it had no place of before for and what
  /// refused the spots by their peaks.
  #if DEBUG
    /// What a layout went by and gave, for a replay to look at the spots a label didn't take.
    struct Probe {
      var names: [String]
      var tops: [CGPoint]
      var places: [PeakLabels.Place]
      var taken: [PeakLabels.Taken]
      var bounds: CGRect
      var words: [CGRect]
      var trace: [CGPoint?]
      var others: [CGPoint]
      var gap: CGFloat
      /// Each label's whole size, and the forms it was laid out in.
      var wholes: [CGSize] = []
      var forms: [PeakLabels.Form] = []
      /// Each peak's real tip where its signal's tips are joined (`PeakHold.Peak.tip`).
      var tips: [CGPoint?] = []
      /// Each label's box as the layout gave it, before it went right above its peak (`PeakLabels.homed`) or moved for
      /// its arrow to a real tip (`PeakLabels.aimed`).
      var laid: [CGRect] = []
    }
    nonisolated(unsafe) static var probe: ((Probe) -> Void)?
    /// Each drawing of the labels, for a replay to check what's on the screen: the labels' boxes and words, those
    /// leaving with their opacities, in the layer's points, and whether it waits for its layout (`asItWas`).
    nonisolated(unsafe) static var drewLabels: (([(CGRect, String)], [(CGRect, String, Float)], Bool) -> Void)?
    /// Each drawing's labels by their peaks' numbers, whether each has an arrow, and whether it waits for its layout: for a replay
    /// to check that a drawing waiting for its layout draws each label's arrow as its layout did (`asItWas`).
    nonisolated(unsafe) static var drewArrows: (([(Int, Bool)], Bool) -> Void)?
    private var leavingBoxes: [(CGRect, String, Float)] = []
  #endif
  private typealias Laid = (
    result: (tops: [CGPoint], places: [PeakLabels.Place], forms: [PeakLabels.Form], gone: Set<Int>), fresh: Set<Int>,
    far: [Int: String], left: [Int: String], why: String?, pressed: Set<Int>, wants: Int
  )
  private final class KeyBox: @unchecked Sendable {
    let key: PlaceKey
    init(_ key: PlaceKey) { self.key = key }
  }
  private static let queue = DispatchQueue(label: "io.github.tolgabalci.tinysa-screen.labels", qos: .userInitiated)
  /// Laid out on the spot, as tests want them.
  static var inline = NSClassFromString("XCTestCase") != nil
  /// The labels pressed for room at the top of the graph as the last layout found them, by their peaks' numbers
  /// (`PeakLabels.pressedAtTop`): the labels' log says each change.
  private var pressedAtTop = Set<Int>()
  private func notePressed(_ pressed: Set<Int>) {
    guard pressed != pressedAtTop else { return }
    pressedAtTop = pressed
    flight.pressedAtTop(pressed, in: state)
  }

  /// How many steps more of the labels' room above the picture the last layout wants (`LabelRoom.stepsWanted`).
  private var stepsWanted = 0
  /// The room above the picture each further step of the labels' room would give, the next first, in the screen's
  /// pixels: none at the last step (`ScreenView`'s `LabelRoom`).
  var roomsAbove: (() -> [CGFloat])?
  /// Which of those steps is taken only to spare a label drawn smaller (`LabelRoom.lastResort`).
  var lastResort: (() -> Int?)?

  /// Whether labels take room above the picture (`LabelRoom`): Settings › Peaks › Allow label overflow, set as the
  /// app starts and as it changes (`AppDelegate`), and off for a replay's comparison (LABELS_NO_ROOM, `roomRefused`).
  nonisolated(unsafe) static var roomAbove = !roomRefused
  /// LABELS_NO_ROOM: no room above the picture whatever Settings say, for a replay or a comparison of layouts with
  /// none.
  nonisolated static let roomRefused = ProcessInfo.processInfo.environment["LABELS_NO_ROOM"] != nil

  /// The scale the labels were last laid out at.
  private var labelScale: CGFloat?

  /// After each layout of the labels: how many steps more room above the picture they want
  /// (`LabelRoom.stepsWanted`), and how much of the room above the picture they take, in the screen's pixels
  /// (`ScreenView`'s `LabelRoom`).
  var roomAtTop: ((_ more: Int, _ used: CGFloat) -> Void)?

  /// Called as a layout off the main thread is ready: the peaks drawn again (`ScreenView`).
  var laidOutNow: (() -> Void)?
  /// The labels as each new layout drew them, in the screen's pixels: a GIF or the editor's preview of that moment
  /// starts from them (`FrameRecorder.noteLabels`).
  var labelsNoted: ((LabelPlaces) -> Void)?
  private var laying = Set<ObjectIdentifier>()
  /// Whether a layout is under way or waiting its turn (the tests).
  var layingOut: Bool { !laying.isEmpty || !waiting.isEmpty }
  private var waiting: [ObjectIdentifier: () -> Void] = [:]
  private var arrived: [ObjectIdentifier: LabelFlight.Layout] = [:]

  /// What a layout went by: the same, the same layout.
  private struct PlaceKey: Equatable {
    struct Spot: Equatable {
      var rect: CGRect
      var from: CGPoint?
      var to: CGPoint?
      var line: [[CGPoint]]
    }
    var state: PeakHold.State
    var sizes: [[CGSize]]
    var forms: [PeakLabels.Form]
    var scale: CGFloat
    var gap: Int
    var above: CGFloat
    var more: [CGFloat]
    var lastResort: Int?
    var flatLine: Bool
    var taken: [Spot]
  }
  /// How many times labels were laid out (the tests).
  private(set) var layouts = 0
  /// How the last layout went, and the labels' flight recorder, which says why a label moved far or hid.
  private var lastLayout = LabelFlight.Layout()
  let flight = LabelFlight()
  #if DEBUG
    /// The forms of the labels the last drawing drew, and how long its layout took if it laid them out (the tests).
    private(set) var lastForms: (forms: [PeakLabels.Form], seconds: Double?) = ([], nil)
  #endif
  /// The peaks, by their numbers, whose labels the last drawing drew (the tests).
  private(set) var labelsDrawn = Set<Int>()
  private var laidOut: [ObjectIdentifier: (key: PlaceKey, result: (tops: [CGPoint], places: [PeakLabels.Place], forms: [PeakLabels.Form], gone: Set<Int>))] = [:]

  nonisolated private static func layOut(
    _ sizes: [[CGSize]], _ forms: [PeakLabels.Form], for state: PeakHold.State, scale: CGFloat, gap: Int,
    memory: LabelMemory, taken: [PeakLabels.Taken], above: CGFloat = 0, more: [CGFloat] = [],
    lastResort: Int? = nil
  ) -> Laid {
    memory.startOver()
    let tops = state.peaks.map { CGPoint(x: (CGFloat($0.column) + 0.5) * scale, y: (CGFloat($0.row) + 0.5) * scale) }
    // A signal's tips joined as one: its arrow points at a real tip (`PeakLabels.aimed`).
    let tips = state.peaks.map { peak in
      peak.tip.map { CGPoint(x: (CGFloat($0) + 0.5) * scale, y: (CGFloat(peak.row) + 0.5) * scale) }
    }
    // Inside the graph, a few pixels clear of the left panel's words, and the window's room above the picture.
    let graph = PeakLabels.bounds(state.graph, scale: scale, above: above, step: CGFloat(gap) * scale)
    let analyzerWords = state.words.map {
      CGRect(x: CGFloat($0.x) * scale, y: CGFloat($0.y) * scale, width: CGFloat($0.width) * scale,
        height: CGFloat($0.height) * scale)
    }
    // With room above the picture, the left panel too (`PeakLabels.panel`), which the band over it reaches.
    let words = analyzerWords + PeakLabels.panel(state.graph, scale: scale, above: above)
    // The oldest peak's first: a newer one gives way, moved clear with an arrow to its peak.
    let order = state.peaks.indices.sorted {
      (state.peaks[$0].time ?? .distantPast, state.peaks[$0].number)
        < (state.peaks[$1].time ?? .distantPast, state.peaks[$1].number)
    }
    // The held line, which they keep off where they can.
    let trace = state.lineRows.enumerated().map { i, row -> CGPoint? in
      row.map { CGPoint(x: (CGFloat(state.graph.left + i) + 0.5) * scale, y: (CGFloat($0) + 0.5) * scale) }
    }
    let others = PeakHold.unlabelled(in: state).map {
      CGPoint(x: (CGFloat($0.column) + 0.5) * scale, y: (CGFloat($0.row) + 0.5) * scale)
    }
    var gone = Set<Int>()
    let previous = memory.previous(for: state)
    // The same as the last layout went by (only the held line's levels changed): the same places, not worked out again.
    let inputs = LabelMemory.Inputs(
      since: state.since, numbers: state.peaks.map(\.number), tops: tops, sizes: sizes, forms: forms, bounds: graph,
      gap: CGFloat(gap) * scale, words: words, taken: taken)
    // The labels pressed for room at the top, by their peaks' numbers (`PeakLabels.pressedAtTop`).
    func pressed(_ placed: [(place: PeakLabels.Place, form: PeakLabels.Form)]) -> Set<Int> {
      Set(
        PeakLabels.pressedAtTop(
          placed, wholes: sizes.map { $0.first ?? .zero }, tops: tops, within: graph, gap: CGFloat(gap) * scale,
          whole: forms.first ?? .full
        ).map { state.peaks[$0].number })
    }
    // A label doesn't go back onto a spot it left a moment ago while where it is now is still clean (`PeakLabels.notBack`),
    // on either path a layout takes, with room above the picture or none: the owner's rule 7, everywhere. With none it
    // was off, and labels went out and back 6 times over five raw captures (raw-929 at 2001 and 1300 points,
    // constrained-961 at 1300). The moves are noted for the next.
    let moment = state.times.compactMap { $0 }.max() ?? Date()
    // On the layout itself, before the labels are homed and their arrows aimed (`PeakLabels.homed`, `aimed`): a label
    // kept where it was gets its arrow aimed from there, at its real tip, and moves after the layout no further than
    // `aimed` lets any label. Run after them, the guard left 19 arrows off their tips and moved 58 labels further from
    // their peaks than laid out, at 2001 points.
    func notBack(
      _ places: [PeakLabels.Place], around: [PeakLabels.Taken], reused: Bool
    ) -> [PeakLabels.Place] {
      PeakLabels.notBack(
        places, previous: previous, numbers: state.peaks.map(\.number), memory: memory, at: moment, tops: tops,
        within: graph, gap: CGFloat(gap) * scale, trace: trace, words: words, others: others, taken: around,
        reused: reused)
    }
    if let again = memory.reused(inputs, others: others) {
      let settled = PeakLabels.homed(
        notBack(again.map(\.place), around: taken, reused: true), tops: tops, within: graph,
        gap: CGFloat(gap) * scale, trace: trace, words: words, others: others, around: taken)
      let aim = PeakLabels.aimed(
        settled, tops: tops, tips: tips, within: graph, gap: CGFloat(gap) * scale, trace: trace, words: words,
        others: others, around: taken)
      return ((aim.tops, aim.places, again.map(\.form), []), [], [:], [:], nil, pressed(again), 0)
    }
    let why = memory.miss(inputs, others: others)
    let fresh = Set(state.peaks.indices.filter { $0 >= previous.count || previous[$0] == nil }.map { state.peaks[$0].number })
    memory.markSolver(0)
    var formed = PeakLabels.place(
      forms: sizes, forms, at: tops, order: order, within: graph, gap: CGFloat(gap) * scale, trace: trace,
      previous: previous, previousForms: memory.previousForms(for: state), others: others,
      words: words, around: taken, givingWay: { gone = $0 }, tips: tips, numbers: state.peaks.map(\.number),
      memory: memory, now: state.times.compactMap { $0 }.max())
    // With room above the picture, a label over 2 heights from its peak and its neighbours laid out afresh, the rest
    // where they are, and taken where it's clearly nearer (`PeakLabels.loosened`, `clearlyNearer`). A label moved so a
    // moment ago stays out of the next one, and never goes back onto the spot it left for it. The layout's memory goes
    // from where the layout before the trial began, and back where the trial isn't taken (`crowdLayout`).
    if above > 0,
      let crowd = PeakLabels.crowdLayout(
        formed, sizes: sizes, forms, tops: tops, order: order, within: graph, gap: CGFloat(gap) * scale, trace: trace,
        previous: previous, previousForms: memory.previousForms(for: state), others: others, words: words,
        taken: taken, tips: tips, numbers: state.peaks.map(\.number), memory: memory, at: moment)
    {
      formed = crowd.placed
      gone = crowd.gone
    }
    let staying = taken.indices.filter { !gone.contains($0) }.map { taken[$0] }
    // Labels right above their peaks where that's free (`PeakLabels.homed`), then arrows at real tips.
    let kept = notBack(formed.map(\.place), around: staying, reused: false)
    for i in formed.indices where i < kept.count { formed[i].place = kept[i] }
    let settled = PeakLabels.homed(
      formed.map(\.place), tops: tops, within: graph, gap: CGFloat(gap) * scale, trace: trace, words: words,
      others: others, around: staying)
    let aim = PeakLabels.aimed(
      settled, tops: tops, tips: tips, within: graph, gap: CGFloat(gap) * scale, trace: trace, words: words,
      others: others, around: taken.indices.filter { !gone.contains($0) }.map { taken[$0] })
    let places = aim.places
    let aimedTops = aim.tops
    // How many steps more of room above the picture would spare the labels the most (`LabelRoom.stepsWanted`): laid
    // out again with each further step's room, as the window would lay them out once it's made, every step, since the
    // most room of those that spare as much is taken. Only where a step gives room, and there's something to spare.
    var wants = 0
    if more.contains(where: { $0 > above + 0.5 }) {
      let whole = forms.first ?? .full
      let g = CGFloat(gap) * scale
      let now = LabelRoom.need(formed, tops: tops, whole: whole, gap: g, trace: trace, within: graph)
      if now.weight > 0 {
        var tried: [LabelRoom.Need?] = []
        var last = above
        for room in more {
          // A step that gives no more room than the one before it spares nothing more.
          guard room > last + 0.5 else {
            tried.append(nil)
            continue
          }
          last = room
          let roomier = PeakLabels.bounds(state.graph, scale: scale, above: room, step: g)
          let placed = PeakLabels.place(
            forms: sizes, forms, at: tops, order: order, within: roomier, gap: g, trace: trace, previous: previous,
            previousForms: memory.previousForms(for: state), others: others,
            words: analyzerWords + PeakLabels.panel(state.graph, scale: scale, above: room), around: taken, tips: tips)
          // A step whose layout puts no label in the room it adds is no use (the owner: a full shrink with the room above
          // empty).
          guard placed.contains(where: { $0.place.rect != .zero && $0.place.rect.minY < graph.minY - 0.5 }) else {
            tried.append(nil)
            continue
          }
          tried.append(LabelRoom.need(placed, tops: tops, whole: whole, gap: g, trace: trace, within: roomier))
        }
        wants = LabelRoom.stepsWanted(now, tried, lastResort: lastResort)
      }
    }
    // For the flight recorder: what refused the spots right by its peak, for each label placed away from it (with an
    // arrow) that's new there.
    var far: [Int: String] = [:]
    // For the flight recorder: for each label moved further than its height, whether the spot it left was still clean
    // with the others where they are now, and if not, what broke it.
    var left: [Int: String] = [:]
    let names = state.peaks.map { peak in
      peak.frequency.map { String(format: "%.0f MHz", Double($0) / 1e6) } ?? "#\(peak.number)"
    }
    #if DEBUG
      probe?(
        Probe(
          names: names, tops: aimedTops, places: places,
          taken: taken.indices.filter { !gone.contains($0) }.map { taken[$0] }, bounds: graph, words: words, trace: trace,
          others: others, gap: CGFloat(gap) * scale, wholes: sizes.map { $0.first ?? .zero }, forms: formed.map(\.form),
          tips: tips, laid: formed.map(\.place.rect)))
    #endif
    for k in places.indices where k < previous.count {
      guard let was = previous[k], was != .zero else { continue }
      let now = places[k].rect
      guard hypot(was.midX - now.midX, was.midY - now.midY) > max(was.height, now.height) else { continue }
      let broken = PeakLabels.refusals(
        k, rect: was, tops: aimedTops, places: places, names: names, taken: taken, within: graph, words: words,
        trace: trace, others: others, gap: CGFloat(gap) * scale)
      // Right by its peak now, with no arrow, from a spot with one: the one move a label makes from a clean spot.
      let home = places[k].arrowStart == nil && broken.isEmpty
      left[state.peaks[k].number] = home ? "home" : broken.isEmpty ? "clean" : broken.joined(separator: ", ")
    }
    if forms.count > 1 {
      let g = CGFloat(gap) * scale
      for k in places.indices where places[k].arrowStart != nil && k < sizes.count && !sizes[k].isEmpty {
        if k < previous.count, let was = previous[k],
          hypot(was.midX - places[k].rect.midX, was.midY - places[k].rect.midY) <= places[k].rect.height
        {
          continue
        }
        let size = sizes[k][0]
        let top = aimedTops[k]
        let near: [(String, CGRect)] = [
          ("above", CGRect(x: top.x - size.width / 2, y: top.y - g - size.height, width: size.width, height: size.height)),
          ("below", CGRect(x: top.x - size.width / 2, y: top.y + g, width: size.width, height: size.height)),
          ("left", CGRect(x: top.x - g - size.width, y: top.y - size.height / 2, width: size.width, height: size.height)),
          ("right", CGRect(x: top.x + g, y: top.y - size.height / 2, width: size.width, height: size.height)),
        ]
        // Sides refused for the same reasons said once.
        var said: [(sides: [String], why: String)] = []
        for (side, rect) in near {
          var found: [String] = []
          for reason in PeakLabels.refusals(
            k, rect: rect, tops: aimedTops, places: places, names: names, taken: taken, within: graph, words: words,
            trace: trace, others: others, gap: g) where !found.contains(reason)
          {
            found.append(reason)
          }
          let why = found.isEmpty ? "free" : found.joined(separator: ", ")
          if let k = said.firstIndex(where: { $0.why == why }) { said[k].sides.append(side) } else { said.append(([side], why)) }
        }
        far[state.peaks[k].number] = said.map { $0.sides.joined(separator: ", ") + ": " + $0.why }
          .joined(separator: "; ")
      }
    }
    memory.remember(places, forms: forms.count > 1 ? formed.map(\.form) : [], for: state)
    memory.noteLayout(inputs, formed, others: others)
    return ((aimedTops, places, formed.map(\.form), gone), fresh, far, left, why, pressed(formed), wants)
  }

  /// A ring in the Mac's accent colour around a peak's top, for a row of the list (highlighted, or under the pointer).
  private func ring(around top: CGPoint, scale: CGFloat) -> CAShapeLayer {
    let layer = CAShapeLayer()
    let radius = 7 * scale
    layer.path = CGPath(
      ellipseIn: CGRect(x: top.x - radius, y: top.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
    layer.fillColor = nil
    layer.strokeColor = look.ring(ringColor).cgColor
    layer.lineWidth = max(2, scale)
    layer.shadowColor = look.halo.cgColor
    layer.shadowOpacity = 0.9
    layer.shadowRadius = 1.5
    layer.shadowOffset = .zero
    return layer
  }

  /// A line in the labels' colour from a label to its peak's top, its head there (`LabelLook.mark`).
  private func arrow(from: CGPoint, to: CGPoint, scale: CGFloat) -> CAShapeLayer {
    let layer = CAShapeLayer()
    let mark = look.mark(labelColor)
    let length = hypot(to.x - from.x, to.y - from.y)
    guard length > 1 else { return layer }
    let (ux, uy) = ((to.x - from.x) / length, (to.y - from.y) / length)
    let head = 5 * scale
    let side = 2.5 * scale
    let base = CGPoint(x: to.x - ux * head, y: to.y - uy * head)
    let line = CGMutablePath()
    line.move(to: from)
    line.addLine(to: base)
    let tip = CGMutablePath()
    tip.move(to: to)
    tip.addLine(to: CGPoint(x: base.x - uy * side, y: base.y + ux * side))
    tip.addLine(to: CGPoint(x: base.x + uy * side, y: base.y - ux * side))
    tip.closeSubpath()
    let shaft = CAShapeLayer()
    shaft.path = line
    shaft.strokeColor = mark.arrowColor.cgColor
    shaft.lineWidth = max(1, scale)
    shaft.fillColor = nil
    layer.path = tip
    layer.fillColor = mark.arrowColor.cgColor
    layer.addSublayer(shaft)
    // A little translucent, shaft, head and shadow as one, so what's under an arrow shows through it and two that
    // cross both stay in sight (`LabelLook.Mark`).
    layer.name = "arrow"
    layer.allowsGroupOpacity = true
    layer.opacity = Float(mark.arrowOpacity)
    layer.shadowColor = look.halo.cgColor
    layer.shadowOpacity = 0.8
    layer.shadowRadius = 1
    layer.shadowOffset = .zero
    return layer
  }

  /// The box of readouts: black and mostly opaque, or white in the light look, edged in `edge`, the hold's colour.
  private func readoutBox(scale: CGFloat, edge: NSColor, width: CGFloat = 1) -> CALayer {
    let box = CALayer()
    box.backgroundColor = look.background.cgColor
    let mark = look.mark(edge)
    box.borderColor = (look.light ? mark.color.withAlphaComponent(mark.opacity) : edge.withAlphaComponent(0.8)).cgColor
    box.borderWidth = width
    box.cornerRadius = 3 * scale
    return box
  }

  /// A label's box: its background black, or white in the light look, and mostly opaque, its edge in the labels' colour
  /// and a little translucent too (`LabelLook.mark`), so the traces and the grid show through it where labels crowd. The
  /// background stops at the edge's inside, or what's under the edge would hide what the edge lets through.
  /// A new label's background washes (`washFrom`: when its wash began, and the wash): the theme colour, held and eased
  /// out as the side list's wash is, run by Core Animation from that time. A label drawn again meanwhile takes it up
  /// where it is.
  private func labelBox(
    _ size: CGSize, scale: CGFloat, washFrom: (start: CFTimeInterval, wash: LabelWash)? = nil
  ) -> CALayer {
    let box = CALayer()
    let mark = look.mark(labelColor)
    box.borderColor = mark.color.withAlphaComponent(mark.opacity).cgColor
    box.borderWidth = Self.labelEdge
    box.cornerRadius = 3 * scale
    let inside = CALayer()
    inside.name = "label background"
    inside.backgroundColor = washColor(0)
    inside.frame = CGRect(origin: .zero, size: size).insetBy(dx: Self.labelEdge, dy: Self.labelEdge)
    inside.cornerRadius = max(0, 3 * scale - Self.labelEdge)
    box.addSublayer(inside)
    if let washFrom {
      let (start, washing) = washFrom
      let total = washing.total
      let age = clock() - start
      if age < total {
        // Now as its model (a picture of the window draws that), the rest as the animation, eased as the list's.
        inside.backgroundColor = washColor(washing.amount(at: age))
        let steps = max(40, washing.curve?.count ?? 0)  // a ping's curve at its own steps
        let times = (0...steps).map { total * Double($0) / Double(steps) }
        let wash = CAKeyframeAnimation(keyPath: "backgroundColor")
        wash.values = times.map { washColor(washing.amount(at: $0)) }
        wash.keyTimes = times.map { NSNumber(value: $0 / total) }
        wash.beginTime = start
        wash.duration = total
        wash.fillMode = .both
        wash.isRemovedOnCompletion = false
        inside.add(wash, forKey: "wash")
      }
    }
    return box
  }

  /// A label's background with the wash at `strength` (0 none, 1 its fullest), in the theme colour as it is now.
  private func washColor(_ strength: Double) -> CGColor { look.background(washed: strength, in: ThemeColor.color) }

  /// How opaque the labels' edges and arrows are: 0.8 for a bright colour, more for one that would be too dim
  /// over the graph's black (`LabelLook.mark`).
  var markAlpha: CGFloat { look.mark(labelColor).opacity }

  /// A label added by hand: a solid box in the labels' colour, edged a little darker so it holds its shape over the
  /// trace.
  private func filledBox(scale: CGFloat) -> CALayer {
    let box = CALayer()
    box.backgroundColor = labelColor.cgColor
    box.borderColor = NSColor.black.withAlphaComponent(0.5).cgColor
    box.borderWidth = Self.labelEdge
    box.cornerRadius = 3 * scale
    return box
  }

  /// Words for a layer, `centred` line by line (a label's), else from the left.
  /// The words' layers by what they show, kept from one drawing to the next so a label's words aren't rasterised again
  /// at every drawing: as many of each as a drawing used, handed out in turn.
  private struct TextKey: Hashable {
    var string: String
    var font: NSFont
    var color: NSColor
    var contentsScale: CGFloat
    var centred: Bool
  }
  private var texts: [TextKey: [CATextLayer]] = [:]
  private var textsHanded: [TextKey: Int] = [:]

  private func text(
    _ string: String, font: NSFont, color: NSColor, contentsScale: CGFloat, centred: Bool = false
  ) -> CATextLayer {
    let key = TextKey(string: string, font: font, color: color, contentsScale: contentsScale, centred: centred)
    let k = textsHanded[key] ?? 0
    textsHanded[key] = k + 1
    if let kept = texts[key], k < kept.count {
      // As it was made: dimmed words (a label waiting for its sound) come back to full.
      kept[k].opacity = 1
      return kept[k]
    }
    let layer = makeText(string, font: font, color: color, contentsScale: contentsScale, centred: centred)
    texts[key, default: []].append(layer)
    return layer
  }

  private func makeText(
    _ string: String, font: NSFont, color: NSColor, contentsScale: CGFloat, centred: Bool
  ) -> CATextLayer {
    let layer = CATextLayer()
    var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    if centred {
      let paragraph = NSMutableParagraphStyle()
      paragraph.alignment = .center
      attributes[.paragraphStyle] = paragraph
      layer.alignmentMode = .center
    }
    layer.string = NSAttributedString(string: string, attributes: attributes)
    layer.contentsScale = contentsScale
    layer.isWrapped = false
    return layer
  }
}

/// How the window showed its peaks from moments on (Labels or a Box), as far back as pictures are kept: a replay draws
/// each picture's peaks the way they were shown when it came, not as they're chosen now.
struct PeaksShown {
  private(set) var changes: [(time: Date, display: PeakDisplay)]

  init(_ display: PeakDisplay) { changes = [(.distantPast, display)] }

  /// The peaks shown this way from `time` on; what came before the longest a replay goes back forgotten.
  mutating func note(_ display: PeakDisplay, at time: Date) {
    guard changes.last?.display != display else { return }
    changes.append((time, display))
    let since = time.addingTimeInterval(-(FrameRecorder.longestAllowed + 60))
    if let i = changes.lastIndex(where: { $0.time <= since }), i > 0 { changes.removeFirst(i) }
  }

  func display(at time: Date) -> PeakDisplay {
    (changes.last { $0.time <= time } ?? changes[0]).display
  }

  /// The readouts for a picture replayed: as the window showed them then.
  func readouts(at time: Date) -> PeakLook.Readouts { display(at: time).window }
}
