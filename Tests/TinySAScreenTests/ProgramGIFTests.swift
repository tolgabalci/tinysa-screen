import CoreGraphics
import Foundation
import ImageIO
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// Programs' GIFs (`tinysa-screen record`, MCP) draw the peaks as the app's own GIFs do. Theirs had no wash, so a label
/// leaving, its hold run out or pushed out at the Number of peaks, went in one frame where the app's dissolved
/// (1.8.0).
final class ProgramGIFTests: XCTestCase {
  private let keys = [Preferences.Key.peakDisplay, Preferences.Key.peakTimes24]

  override func tearDown() {
    for key in keys { Preferences.defaults.removeObject(forKey: key) }
  }

  /// Programs' GIFs and screenshots take the app's GIFs' look: Labels or a Box as the window shows them, the clock
  /// Settings has, and the wash that washes new labels and dissolves those leaving.
  func testProgramsPeaksLookAsTheAppsGIFs() {
    for (display, peaks) in [(PeakDisplay.labels, GIFPeaks.labels), (.box, .box)] {
      for hours24 in [false, true] {
        Preferences.defaults.set(display.rawValue, forKey: Preferences.Key.peakDisplay)
        Preferences.defaults.set(hours24, forKey: Preferences.Key.peakTimes24)
        let look = Preferences.programPeaks.look
        XCTAssertEqual(look, Preferences.gifPeakLook(peaks), "\(display), 24-hour \(hours24)")
        XCTAssertNotNil(look.wash, "\(display): a label leaving dissolves")
        XCTAssertEqual(look.hours24, hours24)
      }
    }
  }

  /// A GIF made as a program makes it, at 1×: five labels, then a stronger signal in at the Number of peaks pushes
  /// out the weakest. Its label dissolves over seconds, never going in one frame.
  func testALabelPushedOutAtTheLimitFadesInAProgramsGIF() throws {
    try XCTSkipUnless(
      ProcessInfo.processInfo.environment["TINYSA_SCREEN_SCENARIOS"] != nil, "scripts/scenarios.sh recording")
    Preferences.defaults.set(PeakDisplay.labels.rawValue, forKey: Preferences.Key.peakDisplay)
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    // A real tinySA's screen (TinySAKitTests' fixture), as the GIF draws peaks only over the graph.
    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../TinySAKitTests/Fixtures/screen-915.png")
    let file = try XCTUnwrap(CGImageSourceCreateWithURL(fixture as CFURL, nil))
    let screen = try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(file, 0, nil))))
    let graph = try XCTUnwrap(Graph.find(on: screen))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    func peak(_ number: Int, column: Int, row: Int, at seconds: TimeInterval) -> PeakHold.Peak {
      var peak = PeakHold.Peak(column: column, row: row, time: t0 + seconds)
      peak.number = number
      peak.frequency = scale.frequency(column: column, of: graph)
      peak.level = scale.level(atRow: Double(row))
      return peak
    }
    func state(_ peaks: [PeakHold.Peak]) -> PeakHold.State {
      PeakHold.State(
        graph: graph, rows: Array(repeating: nil, count: graph.right - graph.left), scale: scale, peaks: peaks,
        since: t0, window: nil)
    }
    let five = [(60, 200), (140, 190), (220, 180), (300, 200), (380, 230)].enumerated().map {
      peak($0.offset + 1, column: $0.element.0, row: $0.element.1, at: 0)
    }
    // The weakest, at 380, gives way at 5 s to a stronger one far from it.
    let after = Array(five.prefix(4)) + [peak(5, column: 100, row: 80, at: 5)]
    let moments = [PeakMoment(time: t0, state: state(five)), PeakMoment(time: t0 + 5, state: state(after))]
    let frames = stride(from: 0.0, through: 12, by: 0.5).map { RecordedFrame(screen, at: t0 + $0) }
    let clip = try XCTUnwrap(Clip(frames: frames, from: t0, to: t0 + 12, arrivals: frames.map(\.time), peaks: moments))

    // Where the weakest's label is drawn.
    let look = Preferences.programPeaks.look
    let drawn = PeakPicture.DrawnLabels()
    _ = PeakPicture(width: 480, height: 320, scale: 1, look: look).pixels(for: state(five), drawn: drawn)
    let box = try XCTUnwrap(drawn.byNumber[5]?.rect)

    // How many of its box's pixels each frame shows, by the frame's time in the GIF.
    func shown(with look: PeakLook) throws -> [(time: TimeInterval, lit: Int)] {
      let options = GIFOptions(
        scale: 1, showsDate: false, showsTime: false, speed: 1, framesPerSecond: 10, peaks: look)
      let made = try XCTUnwrap(GIF.make(clip, options: options))
      let source = try XCTUnwrap(CGImageSourceCreateWithData(made.data as CFData, nil))
      let count = CGImageSourceGetCount(source)
      func image(_ i: Int) throws -> Snapshot {
        try XCTUnwrap(Snapshot(try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, i, nil))))
      }
      // Its label long gone by the last frame: the box as the screen has it.
      let end = try image(count - 1)
      var time = 0.0
      var out: [(TimeInterval, Int)] = []
      for i in 0..<count {
        let image = try image(i)
        var lit = 0
        for y in Int(box.minY)..<Int(box.maxY) {
          for x in Int(box.minX)..<Int(box.maxX) where image.pixels[y * image.width + x] != end.pixels[y * end.width + x] {
            lit += 1
          }
        }
        out.append((time, lit))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any]
        let info = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        time += (info?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? 0.1
      }
      return out
    }
    func lit(_ frames: [(time: TimeInterval, lit: Int)], at time: TimeInterval) -> Int {
      frames.last { $0.time <= time + 0.001 }?.lit ?? 0
    }

    let program = try shown(with: look)
    let whole = lit(program, at: 4.5)
    XCTAssertGreaterThan(whole, 100, "its label, before it's pushed out")
    let soon = lit(program, at: 5.6)
    XCTAssertGreaterThan(soon, whole / 4, "still showing after it went")
    XCTAssertLessThan(soon, whole, "dissolving")
    XCTAssertGreaterThan(lit(program, at: 7), 0, "still dissolving 2 s on")
    XCTAssertLessThan(lit(program, at: 7), soon)
    XCTAssertEqual(lit(program, at: 9.5), 0, "gone after its 4 s at 1×")

    // Without the wash, as programs' GIFs had it: gone in one frame.
    var plain = look
    plain.wash = nil
    let before = try shown(with: plain)
    XCTAssertGreaterThan(lit(before, at: 4.5), 100)
    XCTAssertEqual(lit(before, at: 5.2), 0, "cut")
  }
}
