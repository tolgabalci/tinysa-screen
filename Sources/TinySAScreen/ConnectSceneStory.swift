import CoreGraphics
import Foundation

/// The scene shown while no tinySA is connected, in numbers: a USB cable goes from a tinySA into the left side of a
/// MacBook Pro, the tinySA is switched on, and its picture comes on both screens. Every size, place and time is here,
/// so a change of the story is a change of this file. `ConnectSceneArt` has the colours and draws the parts, and
/// `ConnectSceneView` puts them in layers and moves them.
///
/// Sizes are the scene's own units, from the top left of a stage 960 wide, and times are seconds from the start of a
/// turn. What moves is a function of the time, with the span it moves in, so the layers' animations and a picture of
/// any moment come from the same functions.
enum ConnectSceneStory {
  /// One turn, after which it starts over.
  static let turn = 7.2
  /// What's drawn, without the soft ends of the shadows: what's fitted into the picture's place, over the words.
  static let stage = CGRect(x: 30, y: 32, width: 900, height: 400)

  // MARK: Places

  /// The tinySA, an Ultra's case seen from the front, and where things are on it: shares of its width, and of its height
  /// for the connectors at its left.
  static let body = CGRect(x: 52, y: 152, width: 260, height: 161)
  static let onBody = (
    port: CGFloat(0.6), slide: CGFloat(0.62), slot: CGFloat(0.062), wheel: CGFloat(0.81), wheelWidth: CGFloat(0.13),
    connectors: [(at: CGFloat(0.22), name: "CAL"), (at: CGFloat(0.78), name: "RF")],
    screen: (x: CGFloat(0.112), y: CGFloat(0.105), width: CGFloat(0.738))
  )
  static let bodyScreen = CGRect(
    x: body.minX + body.width * onBody.screen.x, y: body.minY + body.height * onBody.screen.y,
    width: body.width * onBody.screen.width, height: body.width * onBody.screen.width * 2 / 3)
  /// Where the cable leaves the tinySA: the middle of its USB port, on the body's bottom edge.
  static let bodyPort = body.minX + body.width * onBody.port
  /// Where the switch is, on the body's top edge, left for off and right for on; and the middle of the circle that shows
  /// it large, whose line begins this far over the edge.
  static let bodySwitch = body.minX + body.width * onBody.slide
  static let circle = (y: CGFloat(80), radius: CGFloat(47), over: CGFloat(8))
  /// How far the switch's knob slides, in the circle and on the tinySA.
  static let knobTravel: CGFloat = 26
  static let slideTravel = body.width * onBody.slot / 2

  /// The MacBook Pro: its lid, the display in it, its base, and the port on the base's left side.
  static let lid = CGRect(x: 463, y: 90, width: 424, height: 287)
  static let display = CGRect(x: 471, y: 98.5, width: 408, height: 265)
  static let base = CGRect(x: 431, y: 378, width: 489, height: 14.5)
  static let port = CGPoint(x: 431, y: 384.5)
  /// The app's window on its display: this wide, this far under the display's top, the picture this much narrower.
  static let window = (width: CGFloat(336), top: CGFloat(20), margin: CGFloat(6.5))

  /// The plug's length from its face to the cable, and how far from the port it starts.
  static let plug: CGFloat = 46
  static let gap: CGFloat = 62

  /// The cable, from the plug to the tinySA, with the plug's face `gap` away from the port: a curve of four points.
  static func cable(gap: CGFloat) -> [CGPoint] {
    let end = port.x - gap - plug
    return [
      CGPoint(x: end, y: port.y), CGPoint(x: end - 105, y: port.y), CGPoint(x: bodyPort, y: 452),
      CGPoint(x: bodyPort, y: 346),
    ]
  }

  /// A place on the cable, from 0 at the tinySA to 1 at the plug.
  static func onCable(_ along: Double, gap: CGFloat = 0) -> CGPoint {
    let points = cable(gap: gap)
    let q = CGFloat(1 - along)
    let u = 1 - q
    let parts = [u * u * u, 3 * u * u * q, 3 * u * q * q, q * q * q]
    return zip(points, parts).reduce(.zero) { CGPoint(x: $0.x + $1.0.x * $1.1, y: $0.y + $1.0.y * $1.1) }
  }

  // MARK: Times

  /// A value that changes with the time: `spans` are when it does.
  struct Track {
    var spans: [ClosedRange<Double>]
    var at: (Double) -> Double
  }

  /// The end of a turn, where what's there gives way to the start of the next one.
  static let over = (turn - 0.5)...turn
  /// From 1 to 0 over the end of a turn.
  static func leaving(_ t: Double) -> Double { 1 - smooth(t, over) }

  /// How far the plug is from the port.
  static let plugGap = Track(spans: [0.9...1.75]) { Double(gap) * (1 - smooth($0, 0.9...1.75)) }
  /// The cable plugged in, and the tinySA's switch at ON, give way to those of the next turn's start: that one comes over it in the first half of
  /// the end, then the other goes, so what both have never dims.
  static let cableIn = Track(spans: [(turn - 0.25)...turn]) { 1 - smooth($0, (turn - 0.25)...turn) }
  static let cableOut = Track(spans: [(turn - 0.5)...(turn - 0.25)]) { smooth($0, (turn - 0.5)...(turn - 0.25)) }
  /// The ring round the port as the plug is in, from 0 to 1.
  static let ring = Track(spans: [1.72...2.25]) { linear($0, 1.72...2.25) }
  /// The circle with the switch: a line grows from the tinySA, the circle a little past its size and back.
  static let circleSize = Track(spans: [2.2...2.55, 3.6...3.85]) {
    $0 < 3.6 ? past(linear($0, 2.2...2.55)) : 1 - smooth($0, 3.6...3.85)
  }
  /// The switch, from OFF (0) to ON (1).
  static let switched = Track(spans: [2.85...3.1]) { smooth($0, 2.85...3.1) }
  /// The tinySA's screen comes on, and its trace and waterfall are drawn.
  static let screenOn = Track(spans: [3.15...3.4, over]) { linear($0, 3.15...3.4) * leaving($0) }
  static let screenDrawn = Track(spans: [3.4...4.6]) { smooth($0, 3.4...4.6) }
  /// What runs along the cable, each from the tinySA (0) to the Mac (1).
  static let signals = [3.55...4.15, 3.95...4.55, 4.35...4.95].map { span in Track(spans: [span]) { linear($0, span) } }
  /// The picture in the app's window.
  static let windowOn = Track(spans: [4.05...4.3, over]) { linear($0, 4.05...4.3) * leaving($0) }
  static let windowDrawn = Track(spans: [4.15...5]) { smooth($0, 4.15...5) }
  /// The peaks' labels, one after another.
  static func label(_ i: Int) -> Track {
    let span = (5 + Double(i) * 0.13)...(5.3 + Double(i) * 0.13)
    return Track(spans: [span, over]) { past(linear($0, span)) }
  }
  /// The words for the part being shown, from plain (0) to bright (1): the cable's, the switch's.
  static let cableWords = Track(spans: [0.7...1, 2...2.3]) { smooth($0, 0.7...1) * (1 - smooth($0, 2...2.3)) }
  static let switchWords = Track(spans: [2.2...2.5, 3.5...3.9]) { smooth($0, 2.2...2.5) * (1 - smooth($0, 3.5...3.9)) }

  /// The moment of the one picture shown with Reduce Motion on: everything connected and drawn. The switch's circle is
  /// there too, ON, and the words are all bright (`ConnectSceneView`).
  static let still = 6.2

  // MARK: Words

  static let title = "No tinySA connected"
  /// The line under it, in parts: which part is bright with the cable, and which with the switch.
  static let parts = ["Connect it by USB", " and ", "switch it on", "."]
  /// The words in one, for VoiceOver.
  static let spoken = title + ". " + parts.joined()

  // MARK: Easing

  static func linear(_ t: Double, _ span: ClosedRange<Double>) -> Double {
    min(1, max(0, (t - span.lowerBound) / (span.upperBound - span.lowerBound)))
  }
  static func smooth(_ t: Double, _ span: ClosedRange<Double>) -> Double {
    let x = linear(t, span)
    return x * x * (3 - 2 * x)
  }
  /// From 0 a little past 1 and back to it.
  static func past(_ x: Double) -> Double {
    let c = 1.4
    return 1 + (c + 1) * pow(x - 1, 3) + c * pow(x - 1, 2)
  }
}
