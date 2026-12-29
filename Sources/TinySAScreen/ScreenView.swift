import AppKit
import AudioToolbox
import TinySAKit
import os

/// The analyzer's screen, as large as the window allows with its pixels kept sharp, a note over its bottom when the
/// picture isn't live, and clicks turned into taps on the analyzer when it can take them. For presenting, the pointer
/// (a red dot following the mouse, which a call shows even when it doesn't show the cursor) and the pen (strokes that
/// fade after a few seconds) take the mouse instead.
final class ScreenView: NSView {
  enum Tool { case none, pointer, pen }

  /// The presenter's tool, or none: clicks tap the analyzer.
  var tool = Tool.none {
    didSet {
      guard tool != oldValue else { return }
      // A touch down on the analyzer when the tool came on is let go of now: the analyzer would wait for it, its
      // sweep stopped.
      if let held = touching {
        touching = nil
        onTap?(held.x, held.y, true)
      }
      if drawing != nil { endStroke() }
      pointer.isHidden = true
      window?.invalidateCursorRects(for: self)
      setAccessibilityValue(accessibilityText)
    }
  }
  /// Seconds a pen stroke stays before it fades.
  var inkSeconds: TimeInterval = 3
  /// Escape pressed: the tool ends, or the analyzer goes back to its graph.
  var onEscape: (() -> Void)?
  /// Whether clicks become taps: the picture is live over USB, or comes from a feeder that passes taps on, and control
  /// is on.
  var controllable = false {
    didSet {
      if controllable != oldValue { window?.invalidateCursorRects(for: self) }
    }
  }
  /// Whether a tap shows where it went, a small ring: through a feeder the analyzer's answer comes with its next
  /// picture, up to a second later.
  var tapEcho = false
  /// A tap at a pixel of the analyzer's screen: `released` when the button comes up.
  var onTap: ((_ x: Int, _ y: Int, _ released: Bool) -> Void)?
  /// A press on the picture while a replay plays stops it (true): nothing of that press reaches the analyzer, its
  /// drags and release neither, whether clicks reach the analyzer or not.
  var stopsReplay: (() -> Bool)?
  private var replayPress = false
  /// A click on the picture that can't tap the analyzer.
  var onUntappable: (() -> Void)?
  /// Whose a press at a pixel of the analyzer's screen is when it's the app's, not the analyzer's, for the log (its
  /// start frequency, which would open its keypad: the span picker opens instead; a key of its number keypad once a
  /// value is typed for it), or nil; and what to do when it's let go.
  var claimsPress: ((_ x: Int, _ y: Int) -> String?)?
  var onClaimedClick: (() -> Void)?
  /// A press the app took: nothing goes to the analyzer until it's let go.
  /// A press the window claimed (`claimsPress`): its mouse-down, and whether it moved past `dragDistance` (the
  /// window's drag, its click not made).
  private var claimed: (down: NSEvent, moved: Bool)?

  private let picture = CALayer()
  /// A value typed on the Mac for the tinySA's number keypad, drawn on its value line (`KeypadTyping`): a picture the
  /// screen's size, clear but for that line, laid over the picture the same way, pixel for pixel.
  private let typed = CALayer()
  private var pictureSize = CGSize(width: 480, height: 320)
  /// The room kept at the picture's left and right (`PictureSides`): none but in the window.
  var sides = PictureSides.none {
    didSet {
      guard sides != oldValue else { return }
      for centre in centres { centre.constant = sides.beyond / 2 }
      needsLayout = true
      window?.invalidateCursorRects(for: self)
    }
  }
  /// The notes, the replay's title and its badge, over the picture's middle.
  private var centres: [NSLayoutConstraint] = []
  private let pointer = CALayer()
  private let ink = CALayer()
  private lazy var peaks: PeakOverlay = {
    let overlay = PeakOverlay()
    // A layout off the main thread is ready: drawn now.
    overlay.laidOutNow = { [weak self] in self?.peaksChanged() }
    overlay.labelsNoted = { [weak self] in self?.labelsNoted?($0) }
    overlay.roomAtTop = { [weak self] in self?.noteRoom(more: $0, used: $1) }
    overlay.roomsAbove = { [weak self] in self?.roomsAbove ?? [] }
    overlay.lastResort = { [weak self] in self?.lastResort }
    return overlay
  }()
  /// The labels as laid out each time they're drawn anew, in the screen's pixels (`PeakOverlay.labelsNoted`).
  var labelsNoted: ((LabelPlaces) -> Void)?
  /// The pen's strokes, in fractions of the picture (0 to 1 across and down from the top left), so they stay on what
  /// they mark when the window changes size.
  private var strokes: [(layer: CAShapeLayer, points: [CGPoint])] = []
  /// How many strokes the pen has begun and rings the pointer has drawn (the tests).
  private(set) var strokesBegun = 0
  private(set) var ringsDrawn = 0
  /// The stroke being drawn (strokes before it may fade and go meanwhile).
  private var drawing: CAShapeLayer?
  private static let blankCursor = NSCursor(image: NSImage(size: NSSize(width: 1, height: 1)), hotSpot: .zero)
  private let noteBox = NSView()
  private let noteLabel = NSTextField(wrappingLabelWithString: "")
  private var statusNote: String?
  private var flashNote: String?
  private var flashTimer: Timer?
  /// A note that stays while what it says lasts, with a button that puts it right: the peaks waiting for trace 1.
  private var adviceNote: String?
  private var adviceAction: (() -> Void)?
  private let adviceButton = NoteButton(title: "", target: nil, action: nil)
  /// Where the note was and when it went: a click meant for it (its button, as it times out) that comes as it goes is
  /// the window's too, not a touch on what the analyzer shows under it.
  private var noteGone: (frame: NSRect, at: Date)?
  /// How long after a note goes a click where it was is still the note's.
  static let noteGrace: TimeInterval = 1
  /// A press that was the note's: its release is too.
  private var notePress = false
  /// The note's words to the box's edge, or to the advice's button.
  private var labelToEdge: NSLayoutConstraint!
  private var labelToButton: NSLayoutConstraint!
  /// Replay's title, large over the middle of the picture as it starts ("1 minute replay"), fading.
  private let replayTitleBox = PassingView()
  private let replayTitle = NSTextField(labelWithString: "")
  /// While a replay plays: how fast, and how far behind the live screen.
  private let replayBadgeBox = PassingView()
  private let replayBadge = NSTextField(labelWithString: "")
  private var lastDrag = Date.distantPast

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    picture.contentsGravity = .resizeAspect
    picture.magnificationFilter = .nearest  // the analyzer's pixels, sharp, as on its own screen
    picture.minificationFilter = .trilinear
    layer?.addSublayer(picture)
    typed.contentsGravity = .resizeAspect
    typed.magnificationFilter = .nearest
    typed.minificationFilter = .trilinear
    typed.isHidden = true
    layer?.addSublayer(typed)
    layer?.addSublayer(peaks.layer)
    // The pen draws over everything that's on the picture: the held line, the labels, their arrows and the circles.
    ink.zPosition = Self.inkOnTop
    layer?.addSublayer(ink)
    (picture.name, typed.name, peaks.layer.name, ink.name, pointer.name) = ("picture", "typed", "peaks", "ink", "pointer")
    pointer.bounds = CGRect(x: 0, y: 0, width: 18, height: 18)
    pointer.cornerRadius = 9
    pointer.backgroundColor = NSColor.systemRed.cgColor
    pointer.borderColor = NSColor(white: 1, alpha: 0.85).cgColor
    pointer.borderWidth = 1.5
    pointer.shadowColor = NSColor.systemRed.cgColor
    pointer.shadowOpacity = 0.9
    pointer.shadowRadius = 10
    pointer.shadowOffset = .zero
    pointer.isHidden = true
    pointer.zPosition = 10
    layer?.addSublayer(pointer)

    noteBox.wantsLayer = true
    noteBox.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.9).cgColor
    noteBox.layer?.zPosition = Self.wordsOnTop  // over the peaks' labels
    noteBox.layer?.cornerRadius = 8
    noteBox.isHidden = true
    noteBox.translatesAutoresizingMaskIntoConstraints = false
    noteLabel.font = .systemFont(ofSize: 14, weight: .medium)
    noteLabel.textColor = .white
    noteLabel.alignment = .center
    noteLabel.translatesAutoresizingMaskIntoConstraints = false
    noteBox.addSubview(noteLabel)
    // The box is dark in either appearance: its button drawn for that.
    noteBox.appearance = NSAppearance(named: .darkAqua)
    adviceButton.bezelStyle = .rounded
    adviceButton.font = .systemFont(ofSize: 13)
    adviceButton.target = self
    adviceButton.action = #selector(adviceClicked(_:))
    adviceButton.isHidden = true
    adviceButton.translatesAutoresizingMaskIntoConstraints = false
    adviceButton.setContentCompressionResistancePriority(.required, for: .horizontal)
    noteBox.addSubview(adviceButton)
    addSubview(noteBox)
    labelToEdge = noteLabel.trailingAnchor.constraint(equalTo: noteBox.trailingAnchor, constant: -14)
    labelToButton = noteLabel.trailingAnchor.constraint(equalTo: adviceButton.leadingAnchor, constant: -12)
    centres.append(noteBox.centerXAnchor.constraint(equalTo: centerXAnchor))
    NSLayoutConstraint.activate([
      noteLabel.leadingAnchor.constraint(equalTo: noteBox.leadingAnchor, constant: 14),
      labelToEdge,
      noteLabel.topAnchor.constraint(equalTo: noteBox.topAnchor, constant: 9),
      noteLabel.bottomAnchor.constraint(equalTo: noteBox.bottomAnchor, constant: -9),
      adviceButton.trailingAnchor.constraint(equalTo: noteBox.trailingAnchor, constant: -10),
      adviceButton.centerYAnchor.constraint(equalTo: noteBox.centerYAnchor),
      adviceButton.topAnchor.constraint(greaterThanOrEqualTo: noteBox.topAnchor, constant: 5),
      adviceButton.bottomAnchor.constraint(lessThanOrEqualTo: noteBox.bottomAnchor, constant: -5),
      noteBox.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
      noteBox.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -36),
    ])

    for (box, label, size, weight) in [
      (replayTitleBox, replayTitle, CGFloat(40), NSFont.Weight.bold), (replayBadgeBox, replayBadge, 14, .semibold),
    ] {
      box.wantsLayer = true
      box.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.85).cgColor
      box.layer?.zPosition = Self.wordsOnTop  // the replay's title over a peak's label, never cut by one
      box.layer?.cornerRadius = size > 20 ? 14 : 8
      box.isHidden = true
      box.translatesAutoresizingMaskIntoConstraints = false
      label.font = .monospacedDigitSystemFont(ofSize: size, weight: weight)
      label.textColor = .white
      label.alignment = .center
      label.translatesAutoresizingMaskIntoConstraints = false
      box.addSubview(label)
      addSubview(box)
      centres.append(box.centerXAnchor.constraint(equalTo: centerXAnchor))
      let (across, down) = size > 20 ? (CGFloat(28), CGFloat(14)) : (12, 5)
      NSLayoutConstraint.activate([
        label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: across),
        label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -across),
        label.topAnchor.constraint(equalTo: box.topAnchor, constant: down),
        label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -down),
        box.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -36),
      ])
    }
    NSLayoutConstraint.activate([
      replayTitleBox.centerYAnchor.constraint(equalTo: centerYAnchor),
      // Where "Live" comes as it ends, over the waterfall and the frequencies, not the top of the graph and its labels.
      badgeAtTheBottom,
    ])
    NSLayoutConstraint.activate(centres)

    setAccessibilityElement(true)
    setAccessibilityRole(.image)
    setAccessibilityLabel("tinySA screen")
  }

  /// Above the peak hold's line and labels (`PeakOverlay`) and the pointer: the notes, the replay's title and its badge.
  static let wordsOnTop: CGFloat = 20
  /// The pen's strokes: above the peaks' line, labels, arrows and circles (`PeakOverlay.zPosition`), under the
  /// pointer's dot, which is where the pen is, and the window's words. Up to build 575 the labels were drawn over
  /// the strokes, so a circle drawn around a label went behind it.
  static let inkOnTop: CGFloat = 8

  /// What's drawn on the picture, from the back to the front, by name (the tests): layers further front in the
  /// list cover those before them.
  var drawingOrder: [String] {
    (layer?.sublayers ?? []).enumerated()
      .sorted { ($0.element.zPosition, $0.offset) < ($1.element.zPosition, $1.offset) }
      .compactMap(\.element.name)
  }

  /// Replay's title over the middle of the picture as it starts, fading after a moment; said by VoiceOver.
  func showReplayTitle(_ text: String) {
    replayTitle.stringValue = text
    replayTitleBox.alphaValue = 1
    replayTitleBox.isHidden = false
    announce(text)
    replayTitleTimer?.invalidate()
    let timer = Timer(timeInterval: 1.3, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let box = self?.replayTitleBox else { return }
        NSAnimationContext.runAnimationGroup({ context in
          context.duration = 0.5
          box.animator().alphaValue = 0
        }, completionHandler: {
          MainActor.assumeIsolated { box.isHidden = true }
        })
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    replayTitleTimer = timer
  }
  private var replayTitleTimer: Timer?

  /// While a replay plays, at the bottom of the picture where "Live" comes as it ends: how fast and how far behind
  /// ("Replay at 20× · 0:42 behind"), above a note shown meanwhile; nil hides it, and the title too.
  func showReplayBadge(_ text: String?) {
    if let text {
      if replayBadge.stringValue != text { replayBadge.stringValue = text }
      replayBadgeBox.isHidden = false
      placeBadge()
    } else {
      replayBadgeBox.isHidden = true
      replayTitleTimer?.invalidate()
      replayTitleBox.isHidden = true
    }
  }

  /// The replay's badge where the notes go (`noteBox`), or right above a note shown at the same time.
  private lazy var badgeAtTheBottom = replayBadgeBox.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18)
  private lazy var badgeOverTheNote = replayBadgeBox.bottomAnchor.constraint(equalTo: noteBox.topAnchor, constant: -8)

  private func placeBadge() {
    let overNote = !noteBox.isHidden
    guard badgeOverTheNote.isActive != overNote else { return }
    // One at a time: deactivated first, so the two are never both active.
    let (off, on) = overNote ? (badgeAtTheBottom, badgeOverTheNote) : (badgeOverTheNote, badgeAtTheBottom)
    off.isActive = false
    on.isActive = true
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    // The picture where it fits with the labels' room above it (`LabelRoom`).
    picture.frame = pictureRect.rect
    typed.frame = pictureRect.rect
    ink.frame = bounds
    connectScene?.area = sides.area(in: bounds.size)
    for stroke in strokes { stroke.layer.path = path(stroke.points) }
    CATransaction.commit()
    drawPeaks()
  }

  /// The peak hold over the picture, or nothing (nil).
  /// `continuing` false: a replay begins or ends, and its labels aren't new. `speed`: how many times faster than it
  /// happened a replay plays, its new labels' wash shorter for it (`PeakOverlay.noteLabels`).
  /// `at`: when the picture was (a replay's, in its recording).
  /// `replay`: a replay's picture, its labels drawn as the window drew them then (`PeakOverlay.replay`); nil live.
  /// What came and went on the picture, for the peaks' sounds (`PeakOverlay.noteLabels`).
  @discardableResult
  func showPeaks(
    _ state: PeakHold.State?, continuing: Bool = true, speed: Double = 1, at moment: Date = Date(), waits: Bool = false,
    leavesWait: Bool = false, replay: PeakOverlay.Replayed? = nil
  ) -> PeakOverlay.LabelChanges {
    peakState = state
    // The live picture has the room above it that it had before the replay, whatever the replay's labels took.
    if replay != nil, peaks.replay == nil { liveRoom = labelRoom }
    if replay == nil, let room = liveRoom {
      if room.level != labelRoom.level { needsLayout = true }
      labelRoom = room
      liveRoom = nil
    }
    peaks.replay = replay
    let changes = peaks.noteLabels(
      state, continuing: continuing, speed: speed, at: moment, waits: waits, leavesWait: leavesWait)
    labelsShown &+= 1
    peaksChanged()
    setAccessibilityValue(accessibilityText)
    return changes
  }

  /// How many labels went for good by now with no new picture, and when the next one away will have
  /// (`PeakOverlay.labelsGone`).
  func labelsGone() -> [NewLabels.Gone] { peaks.labelsGone() }
  var nextLabelGone: Date? { peaks.nextLabelGone }
  func labelShows(_ id: Int) -> Bool { peaks.shows(id) }
  func labelOnGraph(_ id: Int) -> Bool { peaks.onGraph(id) }

  /// Label `id`, leaving, goes at once (`PeakOverlay.dropGhost`).
  func dropGhost(_ id: Int) {
    peaks.dropGhost(id)
    peaksChanged()
  }
  func labelShowsAgain(_ gone: NewLabels.Gone) -> Bool { peaks.showsAgain(gone) }
  /// Whether label `id`, leaving, gave way to a new peak under it (`PeakOverlay.gaveWay`).
  func labelGaveWay(_ id: Int) -> Bool { peaks.gaveWay(id) }

  #if DEBUG
    /// The peaks' clock, and their labels leaving: whether each fades, and how many pieces of the line they keep, at
    /// each's opacity (the tests).
    var peaksClock: () -> CFTimeInterval {
      get { peaks.clock }
      set { peaks.clock = newValue }
    }
    var leaving: [Int: TimeInterval?] { peaks.leaving }
    var labelsLayingOut: Bool { peaks.layingOut }
    var replayed: (asDrawn: Int, laidOut: Int) { peaks.replayed }
    var lastForms: (forms: [PeakLabels.Form], seconds: Double?) {
      drawPeaksNow()
      return peaks.lastForms
    }
    var keptPeaks: Int {
      drawPeaksNow()
      return peaks.keptPeaks
    }
    var leavingDrawn: [Float] {
      drawPeaksNow()
      return peaks.leavingDrawn
    }
  #endif

  /// Label `id`, leaving, fades out now, with its sound or the standard way (`PeakOverlay.startFade`).
  func startFade(_ id: Int, _ shape: LabelWash? = nil, age: TimeInterval = 0) {
    guard peaks.startFade(id, shape, age: age) else { return }
    peaksChanged()
  }

  /// Every label leaving that waits for its sound fades out now.
  func fadeWaiting() {
    if peaks.fadeWaiting() { peaksChanged() }
  }

  /// Every new label waiting for its sound lights now.
  func lightWaiting() {
    if peaks.lightWaiting() { peaksChanged() }
  }

  /// Label `id`'s wash begins now, with its sound (`PeakOverlay.startWash`): whether it shows.
  @discardableResult
  func startWash(_ id: Int, _ shape: LabelWash) -> Bool {
    guard peaks.startWash(id, shape) else { return false }
    peaksChanged()
    return true
  }

  private var peakState: PeakHold.State?
  #if DEBUG
    /// Whether the peak hold is shown (the live check).
    var showsPeaks: Bool { peakState != nil }
    /// Where the note was as it last went or changed (the tests).
    var noteGoneFrame: NSRect? { noteGone?.frame }
    /// The pen's strokes on the picture, and how many are being drawn or fading (the tests).
    var inkStrokes: Int { strokes.count }
  #endif

  /// What covers the analyzer's graph now, read from its picture: the peak hold isn't drawn over its keypad (the
  /// hold isn't what that shows), and over a menu only left of it.
  var cover = ScreenState.graph {
    didSet {
      if cover != oldValue { drawPeaks() }
    }
  }

  /// The peak hold's colour.
  var peakColor: NSColor {
    get { peaks.color }
    set {
      guard newValue != peaks.color else { return }
      peaks.color = newValue
      drawPeaks()
    }
  }

  /// The peak labels' colour: their edges, and the arrows from labels moved away from their peaks.
  var peakLabelColor: NSColor {
    get { peaks.labelColor }
    set {
      guard newValue != peaks.labelColor else { return }
      peaks.labelColor = newValue
      connectScene?.labelColor = newValue
      drawPeaks()
    }
  }

  /// The peak hold's readouts: in a box, the peaks numbered; beside each peak; or the numbers only.
  var peakReadouts: PeakLook.Readouts {
    get { peaks.readouts }
    set {
      guard newValue != peaks.readouts else { return }
      peaks.readouts = newValue
      drawPeaks()
    }
  }

  /// The peaks' times on a 24-hour clock.
  var peakTimes24: Bool {
    get { peaks.hours24 }
    set {
      guard newValue != peaks.hours24 else { return }
      peaks.hours24 = newValue
      drawPeaks()
    }
  }

  /// The peaks ringed for the list: its highlighted rows and the one the pointer is over.
  var highlightedPeaks: [PeakOverlay.Ring] {
    get { peaks.highlighted }
    set {
      guard newValue != peaks.highlighted else { return }
      peaks.highlighted = newValue
      drawPeaks()
    }
  }
  /// The tinySA's markers ringed for the list (Peaks › tinySA Markers): its highlighted rows' and the one the
  /// pointer is over, each at its point on the picture.
  var highlightedSpots: [MarkerSpots.Spot] {
    get { peaks.spots }
    set {
      guard newValue != peaks.spots else { return }
      peaks.spots = newValue
      drawPeaks()
    }
  }
  /// How many of them the picture has, so drew a ring for (the tests).
  var peakRingsDrawn: Int {
    drawPeaksNow()
    return peaks.ringsDrawn
  }

  /// How many times the peaks have been drawn (the tests).
  private(set) var peakDraws = 0

  /// The peaks changed (a picture's, a wash or a fade begun): drawn once this turn of the run loop, just before Core
  /// Animation commits it, however many changes came in it (a picture, then its sounds' washes and fades).
  private func peaksChanged() {
    guard peaksDue == nil else { return }
    let observer = CFRunLoopObserverCreateWithHandler(
      nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.exit.rawValue, false, Self.beforeCommit
    ) { [weak self] _, _ in
      MainActor.assumeIsolated { self?.drawPeaksNow() }
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    peaksDue = observer
  }

  /// Before Core Animation's own commit (its observer's order is 2,000,000).
  private static let beforeCommit = 1_999_000
  private var peaksDue: CFRunLoopObserver?

  /// The peaks drawn now if they changed and wait for this turn's end (the tests look at them at once).
  func drawPeaksNow() {
    guard let observer = peaksDue else { return }
    CFRunLoopObserverInvalidate(observer)
    peaksDue = nil
    drawPeaks()
  }

  private func drawPeaks() {
    if let observer = peaksDue {
      // Drawn now: the one waiting for the turn's end isn't needed.
      CFRunLoopObserverInvalidate(observer)
      peaksDue = nil
    }
    guard !drawingPaused else { return }  // drawn once as the window is seen again
    peakDraws += 1
    let (rect, scale) = pictureRect
    let width = Int(pictureSize.width)
    let across = cover.peaksWidth(width)
    // In the view's own appearance, so the Mac's accent colour (the rings', and the labels' unless another is chosen)
    // is the one the window shows.
    effectiveAppearance.performAsCurrentDrawingAppearance {
      peaks.look = look  // black words on white in the app's own look while the window is light
      peaks.show(
        peakState, in: rect, scale: scale, contentsScale: window?.backingScaleFactor ?? 2,
        across: across < width ? across : nil)
    }
    // A leaving label's peak stays in the line till its label has gone: the line drawn again then, without it.
    peakLetGo?.invalidate()
    peakLetGo = nil
    if let at = peaks.nextPeakLetGo {
      let timer = Timer(timeInterval: max(0, at - peaks.clock()) + 0.01, repeats: false) { [weak self] _ in
        MainActor.assumeIsolated { self?.peaksChanged() }
      }
      RunLoop.main.add(timer, forMode: .common)
      peakLetGo = timer
    }
  }
  private var peakLetGo: Timer?

  /// The Mac's colours changed (its accent colour among them), or the view's appearance: the peaks drawn again, their
  /// rings and labels in the new one.
  private var coloursWatch: NSObjectProtocol?
  private var themeWatch: NSObjectProtocol?

  private func watchColours() {
    guard coloursWatch == nil else { return }
    coloursWatch = NotificationCenter.default.addObserver(
      forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.drawPeaks() }
    }
    // And as Settings › Appearance › Theme color changes.
    themeWatch = NotificationCenter.default.addObserver(forName: ThemeColor.didChange, object: nil, queue: .main) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.drawPeaks() }
    }
  }

  /// How the picture and what's drawn on it look: dark, or light in the app's own look while the window is light. What's
  /// drawn on a picture that stays dark in a light window is dark too.
  private var look: LabelLook { staysDark ? .dark : windowLook }
  private var windowLook: LabelLook { .of(effectiveAppearance, blackIsClear: blackIsClear, glass: ToolbarLook.glass) }
  /// The picture shown has its own dark colours in a light window: one of too many colours to be the analyzer's screen,
  /// such as a photo a program feeds.
  private var staysDark = false {
    didSet { if staysDark != oldValue { drawPeaks() } }
  }
  /// Whether the picture shown was drawn in light colours (`LightPicture`).
  private var shownLight = false

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    if let shown, windowLook.light != shownLight { show(shown) }  // a paused picture too
    drawPeaks()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    drawPeaks()
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
  }

  override var acceptsFirstResponder: Bool { true }

  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 {  // Escape
      onEscape?()
    } else {
      super.keyDown(with: event)
    }
  }

  /// The picture's black is clear, and so are the bands beside the picture, so the frost the view lies on shows
  /// through (`ScreenAndInspector`, `ScreenAndList`). The traces, the grid, the text and the waterfall stay as they
  /// are, or take light colours while the window is light (`LightPicture`). Off, the picture is opaque on black.
  /// Recordings, GIFs and screenshots take the analyzer's own pictures.
  var blackIsClear = false {
    didSet {
      guard blackIsClear != oldValue else { return }
      layer?.backgroundColor = (blackIsClear ? NSColor.clear : NSColor.black).cgColor
      if let shown { show(shown) }
      drawPeaks()  // the labels' look goes by it (`LabelLook`)
    }
  }
  /// What counts as black while it's clear: pure black alone (0), or every pixel darker than this in red, green and
  /// blue (`Frost.withoutBlack`).
  var blackFloor: UInt8 = 0 {
    didSet { if blackFloor != oldValue, blackIsClear, let shown { show(shown) } }
  }
  /// The picture as it came, kept to draw again as `blackIsClear` changes.
  private var shown: CGImage?

  private func clearingBlack(_ image: CGImage) -> CGImage? {
    Self.cleared(image, floor: blackFloor)
      ?? (blackFloor == 0 ? Self.clearingBlackByDrawing(image) : Frost.withoutBlack(image, floor: blackFloor))
  }

  /// `image` with its pure black pixels clear and every other pixel as it is.
  static func clearingBlack(_ image: CGImage) -> CGImage? { cleared(image, floor: 0) ?? clearingBlackByDrawing(image) }

  /// The same, drawn first: for a picture of any layout.
  static func clearingBlackByDrawing(_ image: CGImage) -> CGImage? {
    let (width, height) = (image.width, image.height)
    guard width > 0, height > 0,
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.interpolationQuality = .none
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let data = context.data else { return nil }
    let pixels = data.bindMemory(to: UInt32.self, capacity: width * height)
    // Opaque black: the bytes red, green, blue and alpha as one number, as a Mac reads them.
    let black = UInt32(littleEndian: 0xFF00_0000)
    for i in 0..<(width * height) where pixels[i] == black { pixels[i] = 0 }
    return context.makeImage()
  }

  /// `image` cleared from its own bytes, where it's the analyzer's picture as the app makes it (four bytes a pixel, red,
  /// green, blue and one unused, `Snapshot.image`): every pixel under `floor` in red, green and blue clear (pure black
  /// alone at 0), every other one as it is and opaque. Nil for a picture of another layout. Drawing the picture into
  /// a context first and clearing it there took 0.13 ms a frame in a release build and 20 ms in a debug one, the main
  /// thread's busiest work in macOS 26's look (1.8.0). This takes 0.02 ms and 0.9 ms.
  static func cleared(_ image: CGImage, floor: UInt8) -> CGImage? {
    guard image.bitsPerPixel == 32, image.bitsPerComponent == 8, image.alphaInfo == .noneSkipLast,
      image.byteOrderInfo == .order32Big || image.byteOrderInfo == .orderDefault, image.bytesPerRow % 4 == 0,
      let space = image.colorSpace, space.model == .rgb, let data = image.dataProvider?.data,
      let bytes = CFDataGetBytePtr(data)
    else { return nil }
    let count = image.bytesPerRow / 4 * image.height
    guard count > 0, CFDataGetLength(data) >= count * 4 else { return nil }
    let from = UnsafeRawPointer(bytes).assumingMemoryBound(to: UInt32.self)
    let to = UnsafeMutablePointer<UInt32>.allocate(capacity: count)
    // A pixel's bytes red, green, blue and unused, read as one number on a Mac (little-endian): red the lowest.
    let colour = UInt32(0x00FF_FFFF)
    let opaque = UInt32(0xFF00_0000)
    let level = UInt32(floor)
    var i = 0
    if floor == 0 {
      while i < count {
        let pixel = from[i]
        to[i] = pixel & colour == 0 ? 0 : pixel | opaque
        i += 1
      }
    } else {
      while i < count {
        let pixel = from[i]
        let dark = pixel & 0xFF < level && pixel >> 8 & 0xFF < level && pixel >> 16 & 0xFF < level
        to[i] = dark ? 0 : pixel | opaque
        i += 1
      }
    }
    guard
      let provider = CGDataProvider(
        dataInfo: nil, data: to, size: count * 4, releaseData: { _, data, _ in data.deallocate() })
    else {
      to.deallocate()
      return nil
    }
    return CGImage(
      width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: image.bytesPerRow,
      space: space,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  func show(_ image: CGImage) {
    shown = image
    let size = CGSize(width: image.width, height: image.height)
    if size != pictureSize {
      pictureSize = size
      window?.invalidateCursorRects(for: self)
    }
    guard !drawingPaused else { return }  // the latest kept, shown as the window is seen again
    let clear = blackIsClear
    let floor = blackFloor
    let light = windowLook.light
    shownLight = light
    shownCount += 1
    let count = shownCount
    // The window's colour space, which Core Animation matches the picture to as it shows it.
    let space =
      window?.colorSpace?.cgColorSpace ?? window?.screen?.colorSpace?.cgColorSpace
      ?? (light ? CGColorSpace(name: CGColorSpace.sRGB) : nil)
    func set(_ ready: CGImage?) {
      onScreenCount = count
      let contents = ready ?? fallback(image)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      picture.contents = contents
      CATransaction.commit()
      staysDark = light && ready == nil
    }
    guard let space else { return set(nil) }
    let converter = windowPicture
    // A window on the screen: made ready off the main thread, shown as it's done unless a newer one is on the screen
    // already. Up to 1.7 one was dropped when a newer one had been asked for, so a steady stream of pictures could hold
    // the window on an old one. One that isn't (the showcase's, the tests'): at once, so it's there when it's pictured.
    guard window?.isVisible == true else {
      set(Self.converting.sync { converter.picture(image, in: space, clear: clear, floor: floor, light: light) })
      return
    }
    Self.converting.async { [weak self] in
      let ready = converter.picture(image, in: space, clear: clear, floor: floor, light: light)
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self, count > self.onScreenCount else { return }
          set(ready)
        }
      }
    }
  }

  /// The picture as before, for one `WindowPicture` can't make ready: Core Animation matches its colours. In the light
  /// look on its own black, since its colours are made for that.
  private func fallback(_ image: CGImage) -> CGImage {
    blackIsClear && !windowLook.light ? clearingBlack(image) ?? image : image
  }

  /// The pictures made ready for the window (`WindowPicture`), one after another, off the main thread.
  private static let converting = DispatchQueue(label: "io.github.tolgabalci.tinysa-screen.window-picture", qos: .userInteractive)
  private let windowPicture = WindowPicture()
  private var shownCount = 0
  /// The number of the picture on the screen (`shownCount` as it was asked for).
  private var onScreenCount = 0
  #if DEBUG
    /// What the picture's layer shows (the tests).
    var pictureContents: Any? { picture.contents }
    /// The look its labels were last drawn in.
    var labelLook: LabelLook { peaks.look }
  #endif

  /// The window can't be seen (covered, the display asleep, the screen locked): frames and the peaks aren't drawn,
  /// the latest frame and the peaks' state kept. Seen again, both are drawn once, as they are then.
  var drawingPaused = false {
    didSet {
      guard drawingPaused != oldValue else { return }
      connectScene?.plays = !drawingPaused
      guard !drawingPaused else { return }
      if let shown { show(shown) }
      drawPeaks()
    }
  }

  /// The tinySA's number keypad's value line with a value typed on the Mac (`text`, for VoiceOver), or nothing (nil).
  func showTyped(_ line: CGImage?, text: String?) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    typed.contents = line
    typed.isHidden = line == nil
    CATransaction.commit()
    typedText = line == nil ? nil : text
    setAccessibilityValue(accessibilityText)
  }
  private var typedText: String?

  /// Why the picture isn't live, or nil. `shown`: whether the note shows, or the scene for no tinySA in its place and the
  /// picture's, or neither yet (`ConnectSceneRule`).
  func say(_ note: String?, shown: ConnectSceneRule.Shown = .picture) {
    let before = spokenNote
    statusNote = note
    connect = shown
    if let spoken = spokenNote, spoken != before { announce(spoken) }
    updateNote()
  }

  /// What the note says, or the scene's words in its place.
  private var spokenNote: String? {
    switch connect {
    case .picture: statusNote
    case .nothing: nil
    case .scene: ConnectSceneStory.spoken
    }
  }

  /// The scene for no tinySA (`ConnectSceneView`), in the view while it shows and as it fades away.
  private(set) var connectScene: ConnectSceneView?
  private var connect = ConnectSceneRule.Shown.picture {
    didSet {
      guard connect != oldValue, (connect == .scene) != (oldValue == .scene) else { return }
      if connect == .scene { showConnectScene() } else { hideConnectScene() }
    }
  }
  /// How long the scene takes to come, and to go as the first picture comes.
  private static let connectFade = (comes: 0.5, goes: 0.35)

  private func showConnectScene() {
    let scene = connectScene ?? ConnectSceneView(frame: bounds)
    if connectScene == nil {
      scene.autoresizingMask = [.width, .height]
      addSubview(scene, positioned: .below, relativeTo: noteBox)
      connectScene = scene
      scene.alphaValue = 0
    }
    scene.labelColor = peakLabelColor
    scene.area = sides.area(in: bounds.size)
    scene.plays = !drawingPaused
    fadeConnectScene(to: 1, Self.connectFade.comes)
  }

  private func hideConnectScene() { fadeConnectScene(to: 0, Self.connectFade.goes) }

  /// The scene comes as the picture there was goes, with its peaks, or the other way round.
  private func fadeConnectScene(to alpha: CGFloat, _ seconds: TimeInterval) {
    guard let scene = connectScene else { return }
    let seconds = window?.isVisible == true && !drawingPaused ? seconds : 0
    CATransaction.begin()
    CATransaction.setAnimationDuration(seconds)
    CATransaction.setDisableActions(seconds == 0)
    for layer in [picture, typed, peaks.layer] { layer.opacity = Float(1 - alpha) }
    CATransaction.commit()
    let gone = { [weak self, weak scene] in
      guard let self, let scene, self.connect != .scene, self.connectScene === scene else { return }
      scene.removeFromSuperview()
      self.connectScene = nil
    }
    guard seconds > 0 else {
      scene.alphaValue = alpha
      return gone()
    }
    NSAnimationContext.runAnimationGroup({ context in
      context.duration = seconds
      scene.animator().alphaValue = alpha
    }, completionHandler: { MainActor.assumeIsolated(gone) })
  }

  /// A screenshot taken: the picture goes white for a moment and fades back, like a camera's flash (gentler with Reduce
  /// Motion on).
  func flashShutter() {
    let flash = CALayer()
    flash.backgroundColor = NSColor.white.cgColor
    flash.frame = pictureRect.rect
    flash.zPosition = Self.wordsOnTop + 10  // over everything on the picture
    flash.opacity = 0
    layer?.addSublayer(flash)
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.35 : 0.9
    fade.toValue = 0
    fade.duration = Self.shutterFade
    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
    CATransaction.begin()
    CATransaction.setCompletionBlock { flash.removeFromSuperlayer() }
    flash.add(fade, forKey: "shutter")
    CATransaction.commit()
  }

  /// How long the flash takes to fade.
  static let shutterFade: CFTimeInterval = 0.45

  /// A note for a moment (a screenshot saved; `seconds` for a longer one), unless the picture isn't live.
  func flash(_ note: String, for seconds: TimeInterval = 2.5) {
    flashNote = note
    updateNote()
    announce(note)
    flashTimer?.invalidate()
    let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.flashNote = nil
        self?.updateNote()
      }
    }
    RunLoop.main.add(timer, forMode: .common)  // also while a menu is open
    flashTimer = timer
  }

  /// `note`, flashed, taken away now if it still shows (a wait it said is over).
  func unflash(_ note: String) {
    guard flashNote == note else { return }
    flashTimer?.invalidate()
    flashNote = nil
    updateNote()
  }

  /// A note that stays until it's taken back (nil), or for `seconds`, shown while the picture is live and no other
  /// note is, with a button (`fix`) that puts right what it says. Said by VoiceOver as it comes.
  func advise(_ note: String?, fix: String? = nil, for seconds: TimeInterval? = nil, _ action: (() -> Void)? = nil) {
    if let note, note != adviceNote { announce(note) }
    adviceNote = note
    adviceAction = note == nil ? nil : action
    if adviceButton.title != fix ?? "" { adviceButton.title = fix ?? "" }
    adviceTimer?.invalidate()
    adviceTimer = nil
    if note != nil, let seconds {
      let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in
        MainActor.assumeIsolated { self?.advise(nil) }
      }
      RunLoop.main.add(timer, forMode: .common)
      adviceTimer = timer
    }
    updateNote()
  }
  private var adviceTimer: Timer?

  @objc private func adviceClicked(_ sender: NSButton) {
    adviceAction?()
  }

  /// The note shown now: why the picture isn't live, a note for a moment, or advice; and whether advice's button shows.
  private var shownNote: (text: String?, advice: Bool) {
    if connect != .picture { return (flashNote, false) }  // the scene has words of its own in the session's note's place
    if let note = statusNote ?? flashNote { return (note, false) }
    return (adviceNote, adviceNote != nil && adviceAction != nil && !adviceButton.title.isEmpty)
  }

  /// VoiceOver says the note too: it's shown only for a moment.
  private func announce(_ text: String) {
    NSAccessibility.post(
      element: self, notification: .announcementRequested,
      userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }

  private func updateNote() {
    let (text, advice) = shownNote
    // Where it was, as it goes or changes (a shorter note in its place, its button gone): a click meant for it, a
    // moment late, is still the window's.
    if !noteBox.isHidden, text == nil || text != noteLabel.stringValue || advice == adviceButton.isHidden {
      noteGone = (noteBox.frame, Date())
    }
    if noteLabel.stringValue != text ?? "" { noteLabel.stringValue = text ?? "" }
    noteBox.isHidden = text == nil
    placeBadge()
    if adviceButton.isHidden == advice {
      adviceButton.isHidden = !advice
      // One of the two at a time: deactivated first, so the two are never both active.
      let (off, on) = advice ? (labelToEdge!, labelToButton!) : (labelToButton!, labelToEdge!)
      off.isActive = false
      on.isActive = true
    }
    setAccessibilityValue(accessibilityText)
  }

  private var accessibilityText: String {
    if connect == .scene { return ConnectSceneStory.spoken }
    var text = statusNote ?? adviceNote ?? "Live"
    if let typedText { text += ", \(typedText) typed on the tinySA's keypad" }
    switch tool {
    case .pointer: text += ", pointer on"
    case .pen: text += ", pen on"
    case .none: break
    }
    if let state = peakState, state.scale != nil {
      let readouts = state.readouts()
      let peaks = readouts.count < 2 ? "no peaks" : readouts.dropFirst().joined(separator: "; ")
      text += ". " + state.title + ": " + peaks
    }
    return text
  }

  // MARK: Taps

  /// Where the picture is drawn in the view, and how many points a pixel of it takes.
  private var pictureRect: (rect: CGRect, scale: CGFloat) {
    var wanted = PeakOverlay.roomAbove ? labelRoom.wanted : 0
    #if DEBUG
      // The showcase's pictures of each step (TINYSA_SCREEN_SHOWCASE_LABEL_ROOM=2): the room held at that step.
      if let step = Self.roomStepShown { wanted = CGFloat(step) * LabelRoom.step }
    #endif
    let area = sides.area(in: bounds.size)
    let (rect, scale) = LabelRoom.place(pictureSize, in: area.size, wanted: wanted)
    return (rect.offsetBy(dx: area.minX, dy: 0), scale)
  }
  #if DEBUG
    static let roomStepShown = ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_LABEL_ROOM"].flatMap(Int.init)
  #endif

  /// The labels' room above the picture: the window's empty space there first, then more a step at a time where the
  /// labels want it (`LabelRoom.wants`), never the analyzer's range.
  private var labelRoom = LabelRoom()
  /// The live screen's, while a replay shows.
  private var liveRoom: LabelRoom?
  /// How many times the labels' room changed the picture's place or size (the tests).
  private(set) var labelRoomChanges = 0
  /// How much room above the picture the window's labels take now, in the screen's pixels: a screenshot has as much.
  private(set) var labelsAbove = 0
  var labelRoomLevel: Int { labelRoom.level }
  private var roomSince: Date?

  /// The room above the picture at each level of the labels' room, from none, in the screen's pixels.
  private var rooms: [CGFloat] {
    let area = sides.area(in: bounds.size).size
    return (0...LabelRoom.steps).map { LabelRoom.above(pictureSize, in: area, wanted: CGFloat($0) * LabelRoom.step) }
  }

  /// The room above the picture each further step of the labels' room would give, the next first, in the screen's
  /// pixels: none at the last step, or where the room is held for a picture.
  private var roomsAbove: [CGFloat] {
    #if DEBUG
      if Self.roomStepShown != nil { return [] }
    #endif
    return Array(rooms.dropFirst(labelRoom.level + 1))
  }

  /// The further step (by its place in `roomsAbove`) the labels may take only to spare one drawn smaller: the last step
  /// where the picture must be scaled down for its room (`LabelRoom.lastResort`). Its room free, the picture centred or
  /// slid down unscaled, it's as any other step.
  private var lastResort: Int? {
    let area = sides.area(in: bounds.size).size
    let scaled = LabelRoom.place(pictureSize, in: area, wanted: CGFloat(LabelRoom.steps) * LabelRoom.step).scale
    let fit = LabelRoom.place(pictureSize, in: area, wanted: 0).scale
    return LabelRoom.lastResort(level: labelRoom.level, scales: Double(scaled) < Double(fit) - 1e-9)
  }

  /// After each layout of the labels (`PeakOverlay.roomAtTop`): the steps the labels want at once, in one move; back
  /// in one move once the room has gone unused a while, on the peaks' clock.
  private func noteRoom(more: Int, used: CGFloat) {
    labelsAbove = Int(used.rounded(.up))
    guard PeakOverlay.roomAbove else { return }
    let since = peakState?.since
    if since != roomSince {
      roomSince = since
      if labelRoom.level > 0 {
        labelRoom.reset()
        roomChanged()
        return
      }
    }
    let now = Date(timeIntervalSinceReferenceDate: peaks.clock())
    let level = labelRoom.level
    guard labelRoom.laidOut(more: more, used: used, rooms: rooms, at: now) else { return }
    LabelFlight.log.notice(
      "\(level < self.labelRoom.level ? "more" : "less", privacy: .public) room for the labels above the picture: step \(self.labelRoom.level, privacy: .public) of \(LabelRoom.steps, privacy: .public)")
    roomChanged()
  }

  /// Allow label overflow turned on or off (Settings › Peaks): no room asked for, the picture as it fits, its
  /// labels laid out again.
  func labelRoomTurned() {
    labelRoom.reset()
    roomChanged()
  }

  private func roomChanged() {
    labelRoomChanges += 1
    // Laid out again with the picture where it goes now, after this drawing.
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.needsLayout = true
      self.layoutSubtreeIfNeeded()
    }
  }

  /// Where the picture is in the view: the rest of the view is the empty space around it.
  var pictureArea: CGRect { pictureRect.rect }

  /// The analyzer's pixel under a point of the view (its screen counts from the top left).
  private func pixel(at event: NSEvent) -> (x: Int, y: Int)? {
    pixel(atPoint: convert(event.locationInWindow, from: nil))
  }

  /// The analyzer's pixel under a point of the view.
  func pixel(atPoint point: NSPoint) -> (x: Int, y: Int)? {
    let (rect, scale) = pictureRect
    guard scale > 0, rect.contains(point) else { return nil }
    let x = Int((point.x - rect.minX) / scale)
    let y = Int((rect.maxY - point.y) / scale)
    return (min(max(x, 0), Int(pictureSize.width) - 1), min(max(y, 0), Int(pictureSize.height) - 1))
  }

  override func resetCursorRects() {
    let rect = pointerRect
    switch tool {
    case .pointer: addCursorRect(rect, cursor: Self.blankCursor)  // the red dot is the pointer
    case .pen: addCursorRect(rect, cursor: .crosshair)
    case .none: if controllable { addCursorRect(rect, cursor: .pointingHand) }
    }
  }

  /// How far the window's resize band reaches inside its edges, and a little more: 2 to 3 points on macOS 26 and 27.
  static let resizeBand: CGFloat = 4

  /// The picture less the window's resize band. AppKit shows its two-headed arrow there, and a cursor rect that reached
  /// into it lost to it: a pointer coming back from the next screen that landed in the last point before the window's
  /// edge (a mouse moves in fractions of a point) got AppKit's arrow, and since it was already inside the rect, the hand
  /// never came back. A rect clear of the band is entered only past the band, where nothing else sets the pointer.
  var pointerRect: CGRect { clearOfResizeBand(pictureRect.rect) }

  /// The whole view less the window's resize band: where a press off the picture moves the window (`holdOffPicture`).
  var dragArea: CGRect { clearOfResizeBand(bounds) }

  /// `rect` short of the window's resize band along its left, right and bottom edges (the toolbar is above the view).
  private func clearOfResizeBand(_ rect: CGRect) -> CGRect {
    guard let window else { return rect }
    // The window's frame edges in this view's coordinates (the window's own coordinates start at its bottom left).
    let bottomLeft = convert(NSPoint.zero, from: nil)
    let right = convert(NSPoint(x: window.frame.width, y: 0), from: nil).x
    let band = Self.resizeBand
    let minX = max(rect.minX, bottomLeft.x + band)
    let maxX = min(rect.maxX, right - band)
    let minY = max(rect.minY, bottomLeft.y + band)
    return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, rect.maxY - minY))
  }

  /// The click that brings the window forward (another app in front, or another of the app's windows) is the view's,
  /// so a drag from it can act at once, as in the window in front; the view keeps the rest of it back
  /// (`activatingPress`). Let go without moving past `dragDistance`, held still, or a right-click, it only brings the
  /// window forward: people click anywhere to bring an app forward, and a tap there opened the tinySA's menu. AppKit asks
  /// this only for such a click, the mouse-down it's about to give the view, and it's noted by that mouse-down's time.
  /// By then the app is active already (macOS made it so as the button went down), so whether the app or the window is
  /// in front says nothing here: being asked is what tells.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    if let event {
      activatingDown = event.timestamp
      Self.log.notice("the click that brings the window forward (asked as the first mouse)")
    }
    return true
  }

  /// The mouse-down of the click that brings the window forward, by its time (`acceptsFirstMouse`).
  private var activatingDown: TimeInterval?

  /// Whether a right-click on the picture is for it: the app in front and the window the key one. A right-click doesn't
  /// bring the app forward, and AppKit gives the view it all the same. A left click is told by `acceptsFirstMouse`.
  static func clickIsForThePicture(appActive: Bool, windowKey: Bool) -> Bool { appActive && windowKey }

  /// The window in front for a click, or not; nil: as the app and the window say (tests, whose windows are never shown,
  /// say it themselves).
  var inFront: Bool?
  private var clickIsForThePicture: Bool {
    inFront ?? Self.clickIsForThePicture(appActive: NSApp.isActive, windowKey: window?.isKeyWindow == true)
  }

  // MARK: What a click will do

  /// The pointer over the picture where a click would add or take away a custom label: a crosshair, else the hand.
  /// Worked out again only when the pointer's pixel, ⌘ or the held peaks changed (`labelsShown`); nil off the picture
  /// (short of the window's resize band, where AppKit's cursor rects decide), with clicks off, or with a tool on.
  func labelCursor(at point: NSPoint, command: Bool) -> NSCursor? {
    guard tool == .none, controllable, let clickLabels else { return nil }
    // On a label's box: its peak, as a click there is, above the picture too.
    drawPeaksNow()  // the labels where they're drawn
    guard pointerRect.contains(point) || peaks.peak(at: point) != nil else { return nil }
    guard let at = peaks.peak(at: point).map({ (x: $0.column, y: $0.row) }) ?? pixel(atPoint: point) else { return nil }
    let key = LabelCursorKey(x: at.x, y: at.y, command: command, shown: labelsShown)
    if key != labelCursorKey {
      labelCursorKey = key
      labelCursorLabels = clickLabels(at.x, at.y, command)
    }
    return labelCursorLabels ? .crosshair : .pointingHand
  }

  private struct LabelCursorKey: Equatable {
    var x: Int, y: Int, command: Bool, shown: Int
  }
  private var labelCursorKey: LabelCursorKey?
  private var labelCursorLabels = false
  /// Counts the held peaks shown, for the pointer to look again when they change.
  private var labelsShown = 0

  private func showLabelCursor(at locationInWindow: NSPoint, command: Bool) {
    labelCursor(at: convert(locationInWindow, from: nil), command: command)?.set()
  }

  /// ⌘ pressed or let go: the pointer as a click would be now, the mouse unmoved.
  private var flagsWatch: Any?

  private func watchFlags() {
    if let flagsWatch { NSEvent.removeMonitor(flagsWatch) }
    flagsWatch = nil
    guard window != nil else { return }
    flagsWatch = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
      let command = event.modifierFlags.contains(.command)
      let from = event.window
      MainActor.assumeIsolated {
        guard let self, let window = self.window, from === window, self.tool == .none else { return }
        self.showLabelCursor(at: window.mouseLocationOutsideOfEventStream, command: command)
      }
      return event
    }
  }

  // MARK: Pointer and pen

  override func mouseMoved(with event: NSEvent) {
    if tool == .none { showLabelCursor(at: event.locationInWindow, command: event.modifierFlags.contains(.command)) }
    guard tool == .pointer else { return }
    let point = convert(event.locationInWindow, from: nil)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    pointer.position = point
    pointer.isHidden = !pictureRect.rect.contains(point)
    CATransaction.commit()
  }

  override func mouseExited(with event: NSEvent) {
    pointer.isHidden = true
  }

  /// A ring that grows and fades where the pointer clicks (look here), or smaller where a tap went.
  private func ripple(at point: CGPoint, radius: CGFloat = 30, color: NSColor = .systemRed, width: CGFloat = 3) {
    ringsDrawn += 1
    let ring = CAShapeLayer()
    ring.path = CGPath(
      ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius), transform: nil)
    ring.position = point
    ring.fillColor = nil
    ring.strokeColor = color.cgColor
    ring.lineWidth = width
    ring.opacity = 0
    layer?.addSublayer(ring)
    let grow = CABasicAnimation(keyPath: "transform.scale")
    grow.fromValue = 0.3
    grow.toValue = 1.2
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1
    fade.toValue = 0
    let both = CAAnimationGroup()
    both.animations = [grow, fade]
    both.duration = 0.6
    CATransaction.begin()
    CATransaction.setCompletionBlock { ring.removeFromSuperlayer() }
    ring.add(both, forKey: "ripple")
    CATransaction.commit()
  }

  /// A point of the view as a fraction of the picture.
  private func fraction(_ point: CGPoint) -> CGPoint {
    let rect = pictureRect.rect
    return CGPoint(x: (point.x - rect.minX) / rect.width, y: (rect.maxY - point.y) / rect.height)
  }

  private func path(_ fractions: [CGPoint]) -> CGPath {
    let rect = pictureRect.rect
    let path = CGMutablePath()
    for (i, f) in fractions.enumerated() {
      let point = CGPoint(x: rect.minX + f.x * rect.width, y: rect.maxY - f.y * rect.height)
      if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
    }
    return path
  }

  private func startStroke(at point: CGPoint) {
    strokesBegun += 1
    // One still being drawn (its release never came: the Mac's events for it lost): ended now, so it fades too.
    if drawing != nil { endStroke() }
    let stroke = CAShapeLayer()
    stroke.fillColor = nil
    stroke.strokeColor = NSColor.systemRed.cgColor
    stroke.lineWidth = 3.5
    stroke.lineCap = .round
    stroke.lineJoin = .round
    stroke.shadowColor = look.halo.cgColor
    stroke.shadowOpacity = 0.7
    stroke.shadowRadius = 1.5
    stroke.shadowOffset = .zero
    let points = [fraction(point)]
    stroke.path = path(points)
    ink.addSublayer(stroke)
    strokes.append((stroke, points))
    drawing = stroke
  }

  private func continueStroke(to point: CGPoint) {
    guard let drawing, let i = strokes.firstIndex(where: { $0.layer === drawing }) else { return }
    strokes[i].points.append(fraction(point))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    drawing.path = path(strokes[i].points)
    CATransaction.commit()
  }

  /// The stroke stays for `inkSeconds`, then fades away.
  private func endStroke() {
    guard let layer = drawing else { return }
    drawing = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + inkSeconds) { [weak self] in
      CATransaction.begin()
      CATransaction.setAnimationDuration(0.8)
      CATransaction.setCompletionBlock {
        layer.removeFromSuperlayer()
        self?.strokes.removeAll { $0.layer === layer }
      }
      layer.opacity = 0
      CATransaction.commit()
    }
  }

  /// Every stroke gone at once.
  func clearInk() {
    for stroke in strokes { stroke.layer.removeFromSuperlayer() }
    strokes.removeAll()
    drawing = nil
  }

  /// Where the button went down or last moved to, while it is down: a release always follows a touch, even when the
  /// pointer comes up off the picture.
  private var touching: (x: Int, y: Int)?
  /// A long press: the tinySA acts on a touch held half a second (on its keypad the erase key clears the entry; a
  /// value in a form slides while held). Holding the button is one; a right-click (a two-finger click, Control-click)
  /// is one without holding it, its touch released no sooner than this after it went down.
  static let longPress: TimeInterval = 0.6
  private var pressedAt = Date.distantPast
  private var longPressing = false
  /// Counts presses, so a long press's late release is for its own press only.
  private var pressID = 0

  // MARK: A press that waits

  /// Where a press on the picture goes: to the tinySA at once (a marker or the trigger line it picks up, a menu, a
  /// keypad), or held until it's a click, sent as a tap as it's let go, or a drag, which moves
  /// the window and sends nothing (`DragPickup`). `asks`: held, the tinySA asked meanwhile whether a marker is under it
  /// (`pressAnswered`), and the window not moved before the answer, so a marker's drag never moves the window.
  /// `picksUp`: at once too, a marker or the trigger line under it, which the click that brings the window forward
  /// drags as well. `waitsAsking`: held and asked about as `asks`, but beyond every marker point last known, so a drag
  /// moves the window at once; a marker found under it before it's moved is touched all the same.
  enum PressRoute: Equatable { case now, picksUp, waits, asks, waitsAsking }
  /// The route of a press at the screen's pixel `x`, `y`, `activating` for the click that brings the window forward
  /// (picking up only where the tinySA is the window's own: no feeder, no program holding it); nil: at once, as before.
  var routePress: ((_ x: Int, _ y: Int, _ activating: Bool) -> PressRoute)?
  /// Whether a replay shows in the picture: the click that brings the window forward leaves it be.
  var replaying: () -> Bool = { false }
  /// A ⌘-click on the picture at the screen's pixel `x`, `y`: a label added by hand to the peak there. Never a tap nor
  /// the window's drag; with the pointer or the pen on, what the tool does.
  var onLabelClick: ((_ x: Int, _ y: Int) -> Void)?
  /// A plain click let go on the picture at the screen's pixel `x`, `y` (on a label's box: its peak's), before it's the
  /// tinySA's tap: true when it added or took away a custom label there, and isn't tapped. Only a click held and let go
  /// (`held`): never a drag, a long press, a Control-click, a right-click, the click that brings the window forward, or
  /// a press the tinySA takes at once (a marker, the trigger line, its menus, forms and keypads).
  var onPlainClick: ((_ x: Int, _ y: Int) -> Bool)?
  /// Whether a click at the screen's pixel `x`, `y` would add or take away a custom label (`command`: with ⌘), as the
  /// click decides it: the pointer is a crosshair there (`labelCursor`).
  var clickLabels: ((_ x: Int, _ y: Int, _ command: Bool) -> Bool)?
  /// Told a press's mouse-down in place of the window's drag from it (`SystemDrag`): tests watch it.
  var dragWindow: ((NSEvent) -> Void)?
  /// How far the mouse goes, in points, before a held press is a drag.
  static let dragDistance: CGFloat = 5
  /// How long a held press stays still before it's a touch held, as before (the tinySA times a long press from then).
  static let holdStill: TimeInterval = 0.5

  /// A press held: its mouse-down, where (in the view and on the screen), whether an answer is still to come
  /// (`answerDue`) and the window's drag waits for it (`asking`), whether it moved past `dragDistance` meanwhile, and
  /// whether it only says why a click can't tap (clicks off). `activating`: the click that brings the window forward,
  /// which sends nothing unless it's a drag the tinySA takes (`picksUp`: on a marker or the trigger line, a menu, a
  /// form, a keypad, as a press in the window in front would).
  private struct Held {
    var down: NSEvent
    var point: NSPoint
    var x: Int
    var y: Int
    var asking: Bool
    var answerDue = false
    var moved = false
    var untappable = false
    var activating = false
    var picksUp = false
    /// Off the picture, in the empty space around it: nothing of the tinySA's there, so its drag is the window's and a
    /// click does nothing.
    var offPicture = false
    var id: Int
  }
  private var held: Held?

  /// A press off the picture (the space beside or above and below it, as the window's shape differs from the
  /// picture's), with any tool: held, sending nothing, drawing nothing and with no half second to become a touch. Past
  /// `dragDistance` it moves the window, as a drag on the graph does; let go, it does nothing. Not in the window's resize
  /// band, which stays macOS's.
  private func holdOffPicture(_ event: NSEvent, activating: Bool) {
    let point = convert(event.locationInWindow, from: nil)
    guard dragArea.contains(point) else { return }
    pressNumber += 1
    held = Held(
      down: event, point: point, x: -1, y: -1, asking: false, activating: activating, offPicture: true, id: pressNumber)
    Self.log.notice(
      "press off the picture, at \(Int(point.x), privacy: .public) \(Int(point.y), privacy: .public) of the view's \(Int(self.bounds.width), privacy: .public) × \(Int(self.bounds.height), privacy: .public): held, its drag the window's")
  }
  /// The number of the latest press routed (`routePress`), which it keeps once held: an answer about markers names it
  /// (`pressAnswered`), so one for an earlier press, let go meanwhile, finds nothing to act on.
  private(set) var pressNumber = 0

  /// Whether the press numbered `id` is held still, waiting for an answer about markers.
  func awaitsAnswer(_ id: Int) -> Bool { held.map { $0.id == id && $0.answerDue } ?? false }

  private func hold(_ event: NSEvent, x: Int, y: Int, asking: Bool, answerDue: Bool, untappable: Bool = false) {
    let id = pressNumber
    held = Held(
      down: event, point: convert(event.locationInWindow, from: nil), x: x, y: y, asking: asking,
      answerDue: answerDue, untappable: untappable, id: id)
    let asked =
      asking
      ? ", the tinySA asked for its markers" : answerDue ? ", the tinySA asked for its markers, its drag the window's" : ""
    Self.log.notice("press at \(x, privacy: .public) \(y, privacy: .public): held\(asked, privacy: .public)")
    guard !untappable else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.holdStill) { [weak self] in
      guard let self, let held = self.held, held.id == id, !held.moved else { return }
      Self.log.notice("press held still: touched")
      self.touchHeld(held)
    }
  }

  /// The held press goes to the tinySA as a touch now, at its place, and on as any touch does.
  private func touchHeld(_ press: Held) {
    held = nil
    letGoOfTouchStillDown()
    touching = (press.x, press.y)
    longPressing = false
    pressedAt = Date()
    onTap?(press.x, press.y, false)
  }

  /// The answer to a held press's question (`PressRoute.asks` or `waitsAsking`): a marker under it (`marker`), whose
  /// drag is the tinySA's, so it's touched now; else it waits on, and a drag that came meanwhile moves the window at
  /// the next move. One whose drag already moved the window isn't held any more; an answer about an earlier press
  /// (`id`, `pressNumber` as it was asked) is dropped.
  func pressAnswered(marker: Bool, press id: Int) {
    guard var press = held, press.id == id, press.answerDue else {
      Self.log.notice("an answer about an earlier press: dropped")
      return
    }
    Self.log.notice("held press answered: \(marker ? "a marker" : "no marker", privacy: .public)")
    press.asking = false
    press.answerDue = false
    // The click that brings the window forward touches a marker only once it's dragged.
    if marker, press.activating, !press.moved {
      press.picksUp = true
      held = press
      return
    }
    guard !marker else { return touchHeld(press) }
    held = press
  }

  /// The pen's stroke or the pointer, waiting for the click that brought the window forward to move past
  /// `dragDistance`: where it went down.
  private var toolWaits: NSPoint?

  /// The click that brings the window forward: nothing sent, drawn or pointed as it comes. Let go, held still, or with
  /// Control (a long press), that's all. Dragged past `dragDistance`, it's the same drag as in the window in front:
  /// where the tinySA takes a press at once (`PressRoute.now` or `picksUp`: a marker or the trigger line, its menus,
  /// forms and keypads; over USB with nothing else holding it), the tinySA's drag, touched where it went down (it
  /// slides a value, moves a marker); with the pen or the pointer, a stroke or the pointer; elsewhere on the graph's
  /// screen (the panel, the readouts, the frequencies and the waterfall too), and off the picture, the window's drag.
  /// On a note or the replay, nothing at all.
  private func activatingPress(_ event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    guard !event.modifierFlags.contains(.control) else { return }
    guard pictureRect.rect.contains(point) else { return holdOffPicture(event, activating: true) }
    switch tool {
    case .pointer, .pen:
      toolWaits = point
      return
    case .none:
      break
    }
    guard !replaying(), !pressIsTheNotes(at: point), let p = pixel(at: event) else { return }
    pressNumber += 1
    let route = controllable ? routePress?(p.x, p.y, true) ?? .now : .waits
    held = Held(
      down: event, point: point, x: p.x, y: p.y, asking: route == .asks,
      answerDue: route == .asks || route == .waitsAsking, activating: true,
      picksUp: route == .picksUp || route == .now, id: pressNumber)
    Self.log.notice(
      "the click that brings the window forward, at \(p.x, privacy: .public) \(p.y, privacy: .public): held\(route == .picksUp ? ", on what the tinySA picks up" : "", privacy: .public)")
  }

  /// The window moved with the mouse, from the press's own mouse-down.
  private func moveWindow(_ press: Held) {
    held = nil
    Self.log.notice("press moved: the window's drag, nothing sent")
    if let dragWindow { return dragWindow(press.down) }
    SystemDrag.begin(window, from: press.down, in: press.offPicture ? .band : .graph)
  }

  override func mouseDown(with event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    forgetPressesKept()  // one before may not have had its mouse-up (the window's drag, a sheet, takes it)
    endStroke()
    let activating = activatingDown == event.timestamp
    activatingDown = nil
    // A ⌘-click labels the peak there, the one that brings the window forward too; with the pointer or the pen, theirs.
    if tool == .none, connect == .scene {
      Self.log.notice("press on the scene for no tinySA: its drag the window's")
      return holdOffPicture(event, activating: activating)
    }
    if tool == .none, event.modifierFlags.contains(.command), let onLabelClick {
      Self.log.notice("⌘-click: a label by hand")
      // On a label's box: its peak (one added by hand is taken away there, another plays the error sound).
      if let peak = peaks.peak(at: point) {
        onLabelClick(peak.column, peak.row)
      } else if let p = pixel(at: event) {
        onLabelClick(p.x, p.y)
      } else {
        NSSound.beep()
      }
      return
    }
    if activating { return activatingPress(event) }
    switch tool {
    case .pointer:
      if pictureRect.rect.contains(point) { ripple(at: point) } else { holdOffPicture(event, activating: false) }
      return
    case .pen:
      if pictureRect.rect.contains(point) { startStroke(at: point) } else { holdOffPicture(event, activating: false) }
      return
    case .none:
      break
    }
    press(event, long: event.modifierFlags.contains(.control))
  }

  override func rightMouseDown(with event: NSEvent) {
    guard clickIsForThePicture else {
      Self.log.notice("right-click: the window isn't in front, nothing sent")
      return
    }
    // ⌘ is for labels by hand, never a touch: with a right-click it's neither.
    guard !event.modifierFlags.contains(.command) else {
      Self.log.notice("⌘ with a right-click: nothing sent")
      return
    }
    forgetPressesKept()
    if tool == .none, connect != .scene { press(event, long: true) }
  }

  override func rightMouseDragged(with event: NSEvent) { mouseDragged(with: event) }
  override func rightMouseUp(with event: NSEvent) { mouseUp(with: event) }

  /// Whether a press at `point` is the note's, not the analyzer's: on the note (its words; its button takes its own
  /// clicks), or where it was until a moment ago.
  func pressIsTheNotes(at point: NSPoint, now: Date = Date()) -> Bool {
    if !noteBox.isHidden, noteBox.frame.insetBy(dx: -6, dy: -6).contains(point) { return true }
    guard let gone = noteGone, now.timeIntervalSince(gone.at) < Self.noteGrace else { return false }
    return gone.frame.insetBy(dx: -6, dy: -6).contains(point)
  }

  private static let log = Logger(subsystem: "io.github.tolgabalci.tinysa-screen", category: "clicks")

  /// A touch down where the button went down, held at least `longPress` when `long`.
  private func press(_ event: NSEvent, long: Bool) {
    if stopsReplay?() == true {
      Self.log.notice("press: ends the replay")
      replayPress = true
      return
    }
    let point = convert(event.locationInWindow, from: nil)
    if pressIsTheNotes(at: point) {
      Self.log.notice("press: the note's")
      notePress = true
      return
    }
    // Off the picture, with clicks on or off: the window's drag (a right-click or a Control-click there does nothing).
    // On a label in the room above the picture: a click on its peak, as on a label over the picture, never a tap.
    if !long, pixel(at: event) == nil {
      drawPeaksNow()  // the labels where they're drawn
      if let peak = peaks.peak(at: point) {
        pressNumber += 1
        return hold(event, x: peak.column, y: peak.row, asking: false, answerDue: false, untappable: true)
      }
      return holdOffPicture(event, activating: false)
    }
    guard controllable, let p = pixel(at: event) else {
      Self.log.notice("press: not on the picture, or clicks off (controllable \(self.controllable, privacy: .public))")
      // Clicks off: a drag on the picture moves the window, and a click says why it doesn't tap.
      if !long, let p = pixel(at: event) {
        pressNumber += 1
        return hold(event, x: p.x, y: p.y, asking: false, answerDue: false, untappable: true)
      }
      if pictureRect.rect.contains(point) { onUntappable?() }
      return
    }
    if let owner = claimsPress?(p.x, p.y) {
      Self.log.notice(
        "press at \(p.x, privacy: .public) \(p.y, privacy: .public): the window's (\(owner, privacy: .public))")
      claimed = (event, false)
      return
    }
    // On the tinySA's graph, a press that picks nothing up waits to be a click or a drag (a long press goes at once).
    pressNumber += 1
    if !long, let route = routePress?(p.x, p.y, false), [.waits, .asks, .waitsAsking].contains(route) {
      return hold(event, x: p.x, y: p.y, asking: route == .asks, answerDue: route != .waits)
    }
    Self.log.notice("press at \(p.x, privacy: .public) \(p.y, privacy: .public)\(long ? " (long)" : "", privacy: .public)")
    letGoOfTouchStillDown()
    touching = p
    longPressing = long
    pressedAt = Date()
    if tapEcho { ripple(at: point, radius: 14, color: look.words, width: 2) }
    onTap?(p.x, p.y, false)
  }

  /// The window stopped being the one the mouse works in (another window in front of it, a sheet over it), so no
  /// mouse-up may come: a press waiting to be a click or a drag is dropped, sending nothing, one the window kept (a
  /// note's, the replay's, claimed) is forgotten, the pen's stroke ends, and a touch still down is let go.
  func pressesEnd(_ why: String) {
    guard held != nil || touching != nil || claimed != nil || toolWaits != nil || notePress || replayPress
      || drawing != nil
    else { return }
    Self.log.notice("\(why, privacy: .public): the press under way ends")
    forgetPressesKept()
    endStroke()
    letGoOfTouchStillDown()
  }

  /// The presses the window kept or was waiting on, forgotten: a new press begins (one before it may not have had its
  /// mouse-up), or the mouse went elsewhere (`pressesEnd`).
  private func forgetPressesKept() {
    held = nil
    claimed = nil
    toolWaits = nil
    notePress = false
    replayPress = false
  }

  private var windowWatch: [NSObjectProtocol] = []

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    windowWatch.forEach(NotificationCenter.default.removeObserver)
    windowWatch = []
    watchFlags()
    watchColours()
    guard let window else { return }
    for (name, why) in [
      (NSWindow.didResignKeyNotification, "the window isn't the key one now"),
      (NSWindow.willBeginSheetNotification, "a sheet over the window"),
    ] {
      windowWatch.append(
        NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.pressesEnd(why) }
        })
    }
  }

  /// A touch still down (a right-click's long press, let go before its half second): let go of it now, before another
  /// touch goes down, and its release due later called off.
  private func letGoOfTouchStillDown() {
    guard let down = touching else { return }
    pressID += 1
    touching = nil
    onTap?(down.x, down.y, true)
  }

  override func mouseDragged(with event: NSEvent) {
    // A press off the picture, whatever the tool: the window's drag once it's moved past `dragDistance`.
    if let press = held, press.offPicture {
      let point = convert(event.locationInWindow, from: nil)
      guard hypot(point.x - press.point.x, point.y - press.point.y) > Self.dragDistance else { return }
      return moveWindow(press)
    }
    // The click that brought the window forward, with the pen or the pointer: theirs once it's moved past
    // `dragDistance`, the stroke from where it went down.
    if let start = toolWaits {
      let point = convert(event.locationInWindow, from: nil)
      guard hypot(point.x - start.x, point.y - start.y) > Self.dragDistance else { return }
      toolWaits = nil
      if tool == .pen { startStroke(at: start) }
    }
    if tool == .pen {
      continueStroke(to: convert(event.locationInWindow, from: nil))
      return
    }
    if tool == .pointer {
      mouseMoved(with: event)
      return
    }
    // A press held: past `dragDistance` it moves the window, unless an answer is still to come; the click that brought
    // the window forward drags what the tinySA picks up there, touched where it went down.
    if var press = held {
      let point = convert(event.locationInWindow, from: nil)
      guard press.moved || hypot(point.x - press.point.x, point.y - press.point.y) > Self.dragDistance else { return }
      press.moved = true
      held = press
      if press.activating, press.picksUp {
        Self.log.notice("the click that brought the window forward dragged: touched where it went down")
        return touchHeld(press)
      }
      if !press.asking { moveWindow(press) }
      return
    }
    // A press the window claimed (Custom Span's start frequency, a key of a typed value) dragged past `dragDistance`:
    // the window's drag, and not its click.
    if var press = claimed {
      guard !press.moved else { return }
      let (point, start) = (convert(event.locationInWindow, from: nil), convert(press.down.locationInWindow, from: nil))
      guard hypot(point.x - start.x, point.y - start.y) > Self.dragDistance else { return }
      press.moved = true
      claimed = press
      Self.log.notice("claimed press moved: the window's drag, no click")
      if let dragWindow { return dragWindow(press.down) }
      SystemDrag.begin(window, from: press.down, in: .claimed)
      return
    }
    // A press the window kept (on a note, stopping a replay): nothing for the tinySA, even while a right-click's touch
    // is still to be let go.
    guard !notePress, !replayPress else { return }
    guard touching != nil, Date().timeIntervalSince(lastDrag) > 0.04, let p = pixel(at: event) else { return }
    lastDrag = Date()
    touching = p
    onTap?(p.x, p.y, false)
  }

  override func mouseUp(with event: NSEvent) {
    toolWaits = nil
    if tool == .pen { endStroke() }
    if replayPress {
      replayPress = false
      return
    }
    if notePress {
      notePress = false
      return
    }
    if let press = claimed {
      claimed = nil
      if !press.moved { onClaimedClick?() }
      return
    }
    // A press held and let go: a click, tapped now (the tinySA acts on the release there anyway), or why it can't tap;
    // nothing for one that moved (the window's drag).
    if let press = held {
      held = nil
      // A drag, only the click that brought it forward, or a click off the picture: nothing more.
      guard !press.moved, !press.activating, !press.offPicture else { return }
      // A custom label added or taken away there, in place of the tap; not after a long press (with clicks off, a
      // press held still isn't touched).
      drawPeaksNow()  // the labels where they're drawn
      let at = peaks.peak(at: press.point).map { ($0.column, $0.row) } ?? (press.x, press.y)
      if event.timestamp - press.down.timestamp < Self.holdStill, let onPlainClick, onPlainClick(at.0, at.1) {
        Self.log.notice("held press let go: a custom label at \(at.0, privacy: .public) \(at.1, privacy: .public)")
        return
      }
      if press.untappable {
        onUntappable?()
        return
      }
      Self.log.notice("held press let go: tapped at \(press.x, privacy: .public) \(press.y, privacy: .public)")
      letGoOfTouchStillDown()
      onTap?(press.x, press.y, false)
      onTap?(press.x, press.y, true)
      return
    }
    guard let last = touching else { return }  // a touch is always released, whatever the tool now
    let p = pixel(at: event) ?? last
    let held = Date().timeIntervalSince(pressedAt)
    if longPressing, held < Self.longPress {
      // A right-click: the analyzer lets go once it has held the touch long enough.
      pressID += 1
      let id = pressID
      touching = p
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.longPress - held) { [weak self] in
        guard let self, self.pressID == id, self.touching != nil else { return }
        self.touching = nil
        self.onTap?(p.x, p.y, true)
      }
      return
    }
    touching = nil
    onTap?(p.x, p.y, true)
  }
}

/// The button of a note over the picture ("Make Trace 1 Live"): the click that brings the window forward doesn't press it,
/// as it doesn't tap the picture. AppKit's buttons take that click.
final class NoteButton: NSButton {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }
}

/// Words shown over the picture for a moment (Replay's title and badge) that never take a click: one that hasn't gone
/// yet, faded to nothing, can't keep the pen or a tap from the picture under it.
final class PassingView: NSView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The Mac's own screenshot sound, the one ⌘⇧3 and ⌘⇧4 make, played as a sound effect: through the Mac's sound effects
/// output at their volume, and not at all while System Settings › Sound › Play user interface sound effects is off.
@MainActor
enum Shutter {
  static let file = URL(
    fileURLWithPath: "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/"
      + "Screen Capture.aif")
  private static let sound: SystemSoundID? = {
    var id: SystemSoundID = 0
    guard FileManager.default.fileExists(atPath: file.path),
      AudioServicesCreateSystemSoundID(file as CFURL, &id) == noErr
    else { return nil }
    return id
  }()

  /// Whether the Mac plays its interface's sounds (on unless turned off in System Settings › Sound).
  static var effectsOn: Bool {
    UserDefaults(suiteName: "com.apple.systemsound")?.object(forKey: "com.apple.sound.uiaudio.enabled") as? Bool ?? true
  }

  static func play() {
    guard effectsOn, let sound else { return }
    AudioServicesPlaySystemSound(sound)
  }
}
