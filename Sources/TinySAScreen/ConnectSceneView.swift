import AppKit
import TinySAKit

/// The connect scene in the picture's place, with its words under it (`ConnectSceneStory`, `ConnectSceneArt`).
///
/// Each part is drawn once, at the pixels it's shown at, into a layer of its own. Core Animation moves the layers, so
/// once the scene is under way the app itself does nothing for it, and the window server nothing while the window
/// can't be seen. Hidden (`plays` false) and with Reduce Motion on, there's no animation at all: the layers stand as at
/// the moment `still`.
final class ConnectSceneView: NSView {
  typealias Story = ConnectSceneStory

  /// Room the scene leaves at the view's top and bottom, in points.
  static let margin: CGFloat = 18
  /// The most points a unit of the scene takes: on a large screen the scene stays an illustration, not a wall of it.
  static let largest: CGFloat = 1.5
  /// The words' sizes at one point a unit, and the least and most they have at any other.
  static let titleSize = (size: CGFloat(23), range: CGFloat(16)...CGFloat(30))
  static let lineSize = (size: CGFloat(17), range: CGFloat(13)...CGFloat(22))

  /// Where the scene goes in the view: the picture's place.
  var area = CGRect.zero {
    didSet { if area != oldValue { needsLayout = true } }
  }
  /// The colour of the labels' edges on the Mac's screen, the window's own.
  var labelColor = NSColor.systemOrange {
    didSet { if labelColor != oldValue { redraw() } }
  }
  /// Whether it moves: not while the window can't be seen.
  var plays = false {
    didSet { if plays != oldValue { run() } }
  }
  /// A moment to stand at, for a picture of the scene; nil in the app, which has the Reduce Motion one.
  var standsAt: Double? {
    didSet { run() }
  }
  /// Whether the Mac asks for less motion (System Settings › Accessibility › Motion). Tests say.
  static var reducesMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  /// A layer's property as a function of the time, and when it changes.
  private struct Moving {
    let layer: CALayer
    let key: String
    let spans: [ClosedRange<Double>]
    let at: (Double) -> Any
  }
  private var moving: [Moving] = []
  private let stage = CALayer()
  private var art: ConnectSceneArt?
  /// What the layers are drawn for: another scale or another look, and they're drawn again.
  private struct Drawn: Equatable {
    var scale: CGFloat
    var pixels: CGFloat
    var size: CGSize
  }
  private var drawn: Drawn?
  /// Whether a new size only scales what's drawn at first, and draws it again once the size has stood still for a moment:
  /// while the window is in sight, so dragging its edge stays smooth. Tests say.
  lazy var scalesFirst: () -> Bool = { [weak self] in self?.plays == true && self?.window?.isVisible == true }
  /// How long the size stands still before the parts are drawn again.
  static let settles: TimeInterval = 0.2
  private var settling: Timer?
  /// When the turn under way began, kept as the layers are made again for another size.
  private var began: CFTimeInterval?
  private var watching: [(NotificationCenter, NSObjectProtocol)] = []

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.addSublayer(stage)
    stage.name = "connect scene"
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// Clicks are the picture's view's (`ScreenView`).
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    for (center, token) in watching { center.removeObserver(token) }
    watching = []
    guard window != nil else { return }
    func watch(_ center: NotificationCenter, _ name: Notification.Name, _ then: @escaping @MainActor () -> Void) {
      watching.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated(then) }))
    }
    // The theme colour, the app's or the Mac's; and Reduce Motion.
    watch(.default, ThemeColor.didChange) { [weak self] in self?.redraw() }
    watch(.default, NSColor.systemColorsDidChangeNotification) { [weak self] in self?.redraw() }
    watch(NSWorkspace.shared.notificationCenter, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) {
      [weak self] in self?.run()
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    redraw()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    needsLayout = true
  }

  /// Drawn again in the colours of now.
  private func redraw() {
    art = nil
    drawn = nil
    needsLayout = true
  }

  override func layout() {
    super.layout()
    place()
  }

  // MARK: Layout

  /// How large the scene and its words are in `size`: points a unit, the words' two sizes, and the height of it all.
  struct Fit: Equatable {
    var scale: CGFloat
    var title: CGFloat
    var line: CGFloat

    /// From the scene to the title's top, and the two lines' heights with the room between them.
    var gap: CGFloat { max(12, 26 * scale) }
    var words: CGFloat { (title * 1.25).rounded(.up) + (line * 0.45).rounded(.up) + (line * 1.3).rounded(.up) }
    var height: CGFloat { Story.stage.height * scale + gap + words }

    /// The largest that fits: the words keep a size that can be read, and the scene has the rest.
    init(in size: CGSize) {
      func fit(_ scale: CGFloat) -> Fit { Fit(scale: scale) }
      var (low, high) = (CGFloat(0.05), ConnectSceneView.largest)
      let room = size.height - 2 * ConnectSceneView.margin
      func fits(_ scale: CGFloat) -> Bool { Story.stage.width * scale <= size.width && fit(scale).height <= room }
      if fits(high) { low = high }
      for _ in 0..<24 where low < high {
        let middle = (low + high) / 2
        if fits(middle) { low = middle } else { high = middle }
      }
      self = fit(low)
    }

    private init(scale: CGFloat) {
      func size(_ of: (size: CGFloat, range: ClosedRange<CGFloat>)) -> CGFloat {
        min(max(of.size * scale, of.range.lowerBound), of.range.upperBound)
      }
      self.scale = scale
      title = size(ConnectSceneView.titleSize)
      line = size(ConnectSceneView.lineSize)
    }
  }

  private var pixelsAPoint: CGFloat { window?.backingScaleFactor ?? 2 }

  private func place() {
    guard area.width > 1, area.height > 1 else { return }
    let fit = Fit(in: area.size)
    let pixels = pixelsAPoint
    let size = CGSize(width: (Story.stage.width * fit.scale).rounded(.up), height: fit.height.rounded(.up))
    let now = Drawn(scale: fit.scale, pixels: pixels, size: size)
    settling?.invalidate()
    settling = nil
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    if let drawn, now != drawn, drawn.pixels == pixels, scalesFirst() {
      let k = min(size.width / drawn.size.width, size.height / drawn.size.height)
      stage.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
      stage.position = CGPoint(x: area.midX, y: area.midY)
      let timer = Timer(timeInterval: Self.settles, repeats: false) { [weak self] _ in
        MainActor.assumeIsolated { self?.settle() }
      }
      RunLoop.main.add(timer, forMode: .common)
      settling = timer
      return
    }
    stage.setAffineTransform(.identity)
    // On whole pixels, so what's drawn at them stays sharp.
    stage.frame = CGRect(
      x: ((area.midX - size.width / 2) * pixels).rounded() / pixels,
      y: ((area.midY - size.height / 2) * pixels).rounded() / pixels, width: size.width, height: size.height)
    if now != drawn {
      drawn = now
      wasStill = isStill
      effectiveAppearance.performAsCurrentDrawingAppearance { build(fit) }
      run()
    }
  }

  /// Drawn sharp at the size it was scaled to.
  private func settle() {
    drawn = nil
    place()
  }

  // MARK: Layers

  /// A point of the scene in the stage's points, from its bottom left.
  private func point(_ p: CGPoint) -> CGPoint {
    let k = drawn?.scale ?? 1
    return CGPoint(x: (p.x - Story.stage.minX) * k, y: stage.bounds.height - (p.y - Story.stage.minY) * k)
  }

  /// A path of the scene in the stage's points.
  private func path(_ path: CGPath) -> CGPath {
    let k = drawn?.scale ?? 1
    var to = CGAffineTransform(
      a: k, b: 0, c: 0, d: -k, tx: -Story.stage.minX * k, ty: stage.bounds.height + Story.stage.minY * k)
    return path.copy(using: &to) ?? path
  }

  /// A layer with `draw` on it, over `room` of the scene, on whole pixels of the stage.
  private func part(_ room: CGRect, _ draw: (ConnectSceneArt.Pen) -> Void) -> CALayer {
    let k = drawn?.scale ?? 1
    let corner = point(CGPoint(x: room.minX, y: room.maxY))
    let frame = wholePixels(CGRect(x: corner.x, y: corner.y, width: room.width * k, height: room.height * k))
    // The scene's units from the layer's bottom left, up to down.
    let to = CGAffineTransform(
      a: k, b: 0, c: 0, d: -k, tx: -Story.stage.minX * k - frame.minX,
      ty: stage.bounds.height + Story.stage.minY * k - frame.minY)
    return drawn(in: frame, to, unit: k, draw)
  }

  private func wholePixels(_ rect: CGRect) -> CGRect {
    let pixels = drawn?.pixels ?? 2
    let (x, y) = ((rect.minX * pixels).rounded(.down), (rect.minY * pixels).rounded(.down))
    return CGRect(
      x: x / pixels, y: y / pixels, width: max(1, (rect.maxX * pixels).rounded(.up) - x) / pixels,
      height: max(1, (rect.maxY * pixels).rounded(.up) - y) / pixels)
  }

  private func drawn(
    in frame: CGRect, _ to: CGAffineTransform, unit: CGFloat, _ draw: (ConnectSceneArt.Pen) -> Void
  ) -> CALayer {
    let layer = CALayer()
    let pixels = drawn?.pixels ?? 2
    layer.frame = frame
    layer.contentsScale = pixels
    guard
      let context = CGContext(
        data: nil, width: Int((frame.width * pixels).rounded()), height: Int((frame.height * pixels).rounded()),
        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return layer }
    context.scaleBy(x: pixels, y: pixels)
    context.concatenate(to)
    draw(.init(context: context, pixels: unit * pixels))
    layer.contents = context.makeImage()
    return layer
  }

  /// `layer`'s `key` as `track` has it.
  private func move(_ layer: CALayer, _ key: String, _ track: Story.Track, _ value: @escaping (Double) -> Any = { $0 }) {
    moving.append(Moving(layer: layer, key: key, spans: track.spans) { value(track.at($0)) })
  }

  /// `layer` scaled from a point of the scene.
  private func hold(_ layer: CALayer, at p: CGPoint) {
    let place = point(p)
    let frame = layer.frame
    layer.anchorPoint = CGPoint(x: (place.x - frame.minX) / frame.width, y: (place.y - frame.minY) / frame.height)
    layer.position = place
  }

  private func line(_ path: CGPath, _ color: CGColor, _ width: CGFloat) -> CAShapeLayer {
    let layer = CAShapeLayer()
    layer.path = path
    layer.strokeColor = color
    layer.fillColor = nil
    layer.lineWidth = width * (drawn?.scale ?? 1)
    layer.contentsScale = drawn?.pixels ?? 2
    return layer
  }

  /// Every layer, in the order they lie over one another.
  private func build(_ fit: Fit) {
    let glass = ToolbarLook.glass
    let art =
      self.art
      ?? ConnectSceneArt(
        look: glass ? .glass : Look.isDark(effectiveAppearance) ? .dark : .light, theme: ThemeColor.color.cgColor,
        labels: labelColor.cgColor, ink: Look.text.cgColor, dim: Look.secondary.cgColor,
        pictures: .init(
          look: glass ? .glass : Look.isDark(effectiveAppearance) ? .dark : .light, colour: ThemeArtwork.nearestColour))
    self.art = art
    moving = []
    stage.sublayers = nil

    addCable(art)
    stage.addSublayer(part(ConnectSceneArt.macRoom, art.mac))
    if let window = art.pictures.window {
      addPicture(window, in: art.window.picture, on: Story.windowOn, drawn: Story.windowDrawn)
      for i in art.pictures.labels.indices { addLabel(art, i) }
    }
    stage.addSublayer(part(Story.display.insetBy(dx: -2, dy: -2), art.macFront))
    addRing(art)
    stage.addSublayer(part(ConnectSceneArt.bodyRoom, art.bodyEdges))
    addSlide(art)
    stage.addSublayer(part(ConnectSceneArt.bodyRoom, art.body))
    if let device = art.pictures.device {
      addPicture(device, in: Story.bodyScreen, on: Story.screenOn, drawn: Story.screenDrawn)
    }
    stage.addSublayer(part(Story.bodyScreen, art.bodyFront))
    addSwitch(art)
    addWords(art, fit)
  }

  private func addCable(_ art: ConnectSceneArt) {
    let k = drawn?.scale ?? 1
    let cable = CALayer()
    cable.frame = stage.bounds
    move(cable, "opacity", Story.cableIn)
    func path(_ gap: Double) -> CGPath { self.path(ConnectSceneArt.cablePath(gap: CGFloat(gap))) }
    let widths = ConnectSceneArt.cableWidths
    let edge = line(path(0), art.cable.edge, widths.edge)
    edge.lineCap = .round
    edge.shadowOpacity = Float(art.shadow * ConnectSceneArt.cableShadow.strength)
    edge.shadowRadius = ConnectSceneArt.cableShadow.blur * k
    edge.shadowOffset = CGSize(width: 0, height: -ConnectSceneArt.cableShadow.down * k)
    let body = line(path(0), art.cable.body, widths.body)
    let light = line(path(0), art.cable.light, widths.light)
    light.position = CGPoint(x: ConnectSceneArt.cableLight.width * k, y: -ConnectSceneArt.cableLight.height * k)
    for layer in [edge, body, light] {
      cable.addSublayer(layer)
      move(layer, "path", Story.plugGap) { path($0) }
    }
    for signal in Story.signals { addSignal(signal, art, to: cable) }
    let plug = part(ConnectSceneArt.plugRoom(gap: 0)) { art.plug($0, gap: 0) }
    let place = plug.position
    cable.addSublayer(plug)
    move(plug, "position.x", Story.plugGap) { place.x - CGFloat($0) * k }
    stage.addSublayer(cable)

    let next = part(CGRect(x: 160, y: 330, width: 230, height: 110)) { art.cable($0, gap: Story.gap) }
    move(next, "opacity", Story.cableOut)
    stage.addSublayer(next)
  }

  /// A signal on its way along the cable: a glow, and dots behind it, each smaller and fainter.
  private func addSignal(_ along: Story.Track, _ art: ConnectSceneArt, to cable: CALayer) {
    let k = drawn?.scale ?? 1
    func ending(_ t: Double) -> Double { t <= 0 || t >= 1 ? 0 : min(1, (1 - t) * 9) }
    func add(_ layer: CALayer, behind: Double, _ opacity: Double) {
      cable.addSublayer(layer)
      move(layer, "position", along) { self.point(Story.onCable(max(0, $0 - behind))) }
      move(layer, "opacity", along) { $0 < behind ? 0 : ending($0) * opacity }
    }
    let dots = 15
    for i in (0..<dots).reversed() {
      let radius = (3.6 - CGFloat(i) * 0.14) * k
      let dot = CALayer()
      dot.bounds = CGRect(x: 0, y: 0, width: 2 * radius, height: 2 * radius)
      dot.cornerRadius = radius
      dot.backgroundColor = art.theme
      add(dot, behind: Double(i) * 0.012, (1 - Double(i) / Double(dots)) * 0.9)
    }
    let glow = part(CGRect(x: Story.port.x - 15, y: Story.port.y - 15, width: 30, height: 30)) { pen in
      pen.glow(
        Story.port, CGSize(width: 15, height: 15),
        [(0, art.theme.copy(alpha: 0.65) ?? art.theme), (1, art.theme.copy(alpha: 0) ?? art.theme)])
    }
    add(glow, behind: 0, 1)
  }

  /// The analyzer's picture in `place`: it comes on with no trace, then the trace is drawn from the left and the
  /// waterfall comes down.
  private func addPicture(_ pictures: ConnectSceneArt.Pictures.Pair, in place: CGRect, on: Story.Track, drawn: Story.Track) {
    let k = place.width / 480
    func rect(_ r: CGRect) -> CGRect {
      CGRect(x: place.minX + r.minX * k, y: place.minY + r.minY * k, width: r.width * k, height: r.height * k)
    }
    let picture = CALayer()
    picture.frame = stage.bounds
    move(picture, "opacity", on)
    picture.addSublayer(part(place) { $0.image(pictures.bare, in: place) })
    func window(_ of: CGRect) -> (shown: CALayer, inner: CALayer) {
      let inner = part(rect(of)) { $0.image(pictures.whole, in: place) }
      let shown = CALayer()
      shown.frame = inner.frame
      shown.masksToBounds = true
      inner.frame = shown.bounds
      shown.addSublayer(inner)
      picture.addSublayer(shown)
      return (shown, inner)
    }
    let graph = window(ConnectSceneArt.Pictures.graph).shown
    let (width, corner) = (graph.bounds.width, graph.frame.origin)
    graph.anchorPoint = .zero
    graph.position = corner
    move(graph, "bounds.size.width", drawn) { width * CGFloat($0) }
    let waterfall = window(ConnectSceneArt.Pictures.waterfall).inner
    let (middle, height) = (waterfall.position.y, waterfall.bounds.height)
    move(waterfall, "position.y", drawn) { middle + height * CGFloat(1 - $0) }
    stage.addSublayer(picture)
  }

  private func addLabel(_ art: ConnectSceneArt, _ i: Int) {
    let (box, tip) = art.label(i)
    let label = part(box.union(CGRect(origin: tip, size: .zero)).insetBy(dx: -4, dy: -3)) { art.label($0, i) }
    hold(label, at: tip)
    let track = Story.label(i)
    move(label, "transform.scale", track) { max(0.001, $0) }
    moving.append(
      Moving(layer: label, key: "opacity", spans: track.spans) { min(1, max(0, track.at($0))) * Story.leaving($0) })
    stage.addSublayer(label)
  }

  private func addRing(_ art: ConnectSceneArt) {
    func circle(_ r: Double) -> CGPath {
      let radius = 6 + 24 * CGFloat(r)
      return path(
        CGPath(
          ellipseIn: CGRect(x: Story.port.x - radius, y: Story.port.y - radius, width: 2 * radius, height: 2 * radius),
          transform: nil))
    }
    let k = drawn?.scale ?? 1
    let ring = line(circle(0), art.theme, 3.2)
    move(ring, "path", Story.ring) { circle($0) }
    move(ring, "lineWidth", Story.ring) { (0.6 + 2.6 * (1 - CGFloat($0))) * k }
    move(ring, "opacity", Story.ring) { $0 <= 0 || $0 >= 1 ? 0 : 1 - $0 }
    stage.addSublayer(ring)
  }

  /// The switch on the tinySA's edge, which goes with the one in the circle, and the next turn's at OFF.
  private func addSlide(_ art: ConnectSceneArt) {
    let k = drawn?.scale ?? 1
    let slide = part(ConnectSceneArt.slideRoom, art.slide)
    let place = slide.position
    move(slide, "position.x", Story.switched) { place.x + CGFloat($0) * Story.slideTravel * k }
    move(slide, "opacity", Story.cableIn)
    stage.addSublayer(slide)
    let next = part(ConnectSceneArt.slideRoom, art.slide)
    move(next, "opacity", Story.cableOut)
    stage.addSublayer(next)
  }

  private func addSwitch(_ art: ConnectSceneArt) {
    let k = drawn?.scale ?? 1
    let foot = CGPoint(x: Story.bodySwitch, y: Story.body.minY - Story.circle.over)
    let still = isStill
    let size = Story.Track(spans: Story.circleSize.spans) { still ? 1 : Story.circleSize.at($0) }
    let all = CALayer()
    all.frame = stage.bounds
    move(all, "opacity", size) { min(1, max(0, $0 * 1.4)) }
    let stem = CGMutablePath()
    stem.move(to: foot)
    stem.addLine(to: CGPoint(x: foot.x, y: Story.circle.y + Story.circle.radius))
    let stemLine = line(path(stem), art.circle.line, 1.4)
    move(stemLine, "strokeEnd", size) { min(1, max(0, $0)) }
    all.addSublayer(stemLine)
    // The circle grows from the switch's place on the tinySA, all in it with it.
    let circle = CALayer()
    circle.frame = all.bounds
    hold(circle, at: foot)
    move(circle, "transform.scale", size) { max(0.001, $0) }
    circle.addSublayer(part(ConnectSceneArt.circleRoom, art.circle))
    let knob = part(ConnectSceneArt.knobRoom, art.knob)
    let place = knob.position
    move(knob, "position.x", Story.switched) { place.x + CGFloat($0) * Story.knobTravel * k }
    circle.addSublayer(knob)
    for isOn in [false, true] {
      let words = part(CGRect(x: Story.bodySwitch - 40, y: Story.circle.y + 8, width: 80, height: 20)) {
        art.switchWords($0, on: isOn)
      }
      move(words, "opacity", Story.switched) { ($0 > 0.5) == isOn ? 1 : 0 }
      circle.addSublayer(words)
    }
    all.addSublayer(circle)
    stage.addSublayer(all)
  }

  private func addWords(_ art: ConnectSceneArt, _ fit: Fit) {
    let title = NSFont.systemFont(ofSize: fit.title, weight: .semibold)
    let font = NSFont.systemFont(ofSize: fit.line, weight: .medium)
    let under = (fit.line * 1.3).rounded(.up)
    /// A line of text on its baseline, that far from the stage's bottom.
    func words(_ text: String, _ font: NSFont, _ color: CGColor, left: CGFloat?, baseline: CGFloat) -> (CALayer, CGFloat) {
      let line = ConnectSceneArt.line(text, font, color)
      let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
      let x = left ?? stage.bounds.midX - width / 2
      let frame = wholePixels(
        CGRect(x: x - 2, y: baseline + font.descender - 2, width: width + 4, height: font.ascender - font.descender + 4))
      let layer = drawn(in: frame, CGAffineTransform(translationX: -frame.minX, y: -frame.minY), unit: 1) { pen in
        pen.context.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, pen.context)
      }
      return (layer, width)
    }
    let low = (under * 0.27).rounded()
    let above = under + (fit.line * 0.45).rounded(.up) + (fit.title * 0.3).rounded()
    stage.addSublayer(words(Story.title, title, art.ink, left: nil, baseline: above).0)
    let whole = words(Story.parts.joined(), font, art.dim, left: nil, baseline: low)
    stage.addSublayer(whole.0)
    // The part being shown, bright over the same words.
    let start = stage.bounds.midX - whole.1 / 2
    let still = isStill
    for (i, track) in [(0, Story.cableWords), (2, Story.switchWords)] {
      let before = ConnectSceneArt.line(Story.parts[..<i].joined(), font, art.dim)
      let left = start + (i == 0 ? 0 : CGFloat(CTLineGetTypographicBounds(before, nil, nil, nil)))
      let bright = words(Story.parts[i], font, art.ink, left: left, baseline: low).0
      move(bright, "opacity", track) { still ? 1 : $0 }
      stage.addSublayer(bright)
    }
  }

  // MARK: Time

  /// Whether the one picture for Reduce Motion is shown, not a moment of the scene.
  private var isStill: Bool { standsAt == nil && Self.reducesMotion() }
  /// Whether the layers were made for it.
  private var wasStill = false

  /// The layers as they are at a moment of the turn, or moving through it.
  private func run() {
    guard !moving.isEmpty else { return }
    if isStill != wasStill {
      drawn = nil  // the still picture has the circle and the words of its own
      return place()
    }
    let animated = plays && standsAt == nil && !isStill
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if !animated { began = nil }
    let start = began ?? CACurrentMediaTime()
    if animated { began = start }
    let moment = standsAt ?? (isStill ? Story.still : 0)
    for part in moving {
      part.layer.removeAnimation(forKey: part.key)
      part.layer.setValue(part.at(moment), forKeyPath: part.key)
      if animated { part.layer.add(animation(part, from: start), forKey: part.key) }
    }
    CATransaction.commit()
  }

  /// `part` through a turn, again and again: its values 60 a second while it changes, and none between.
  private func animation(_ part: Moving, from start: CFTimeInterval) -> CAAnimation {
    var times: [Double] = [0]
    for span in part.spans {
      let steps = max(1, Int(((span.upperBound - span.lowerBound) * 60).rounded(.up)))
      for i in 0...steps {
        let t = span.lowerBound + (span.upperBound - span.lowerBound) * Double(i) / Double(steps)
        if t > times[times.count - 1] { times.append(t) }
      }
    }
    if times[times.count - 1] < Story.turn { times.append(Story.turn) }
    let animation = CAKeyframeAnimation(keyPath: part.key)
    animation.values = times.map(part.at)
    animation.keyTimes = times.map { NSNumber(value: $0 / Story.turn) }
    animation.duration = Story.turn
    animation.repeatCount = .infinity
    animation.beginTime = start
    animation.isRemovedOnCompletion = false
    animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)  // not a display's 120
    return animation
  }

  #if DEBUG
    /// How many layers move, and how many animations are on them (the tests).
    var movingLayers: Int { Set(moving.map { ObjectIdentifier($0.layer) }).count }
    var animationsRunning: Int { moving.reduce(0) { $0 + ($1.layer.animation(forKey: $1.key) == nil ? 0 : 1) } }
    /// The scene's own layer, to draw it apart from the window.
    var stageLayer: CALayer { stage }
  #endif
}
