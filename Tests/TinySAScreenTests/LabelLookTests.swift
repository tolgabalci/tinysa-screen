import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The peaks' labels in the app's own look while the window is light: black words on white (`LabelLook`), readable in
/// every theme colour, changed live with the theme, and never in the dark look, Liquid Glass or a recording. No window
/// is shown.
@MainActor
final class LabelLookTests: XCTestCase {
  private let light = NSAppearance(named: .aqua)!
  private let dark = NSAppearance(named: .darkAqua)!

  private var glass = false

  override func setUp() async throws {
    glass = ToolbarLook.glass
    ToolbarLook.glass = false
  }

  override func tearDown() async throws {
    ToolbarLook.glass = glass
    Preferences.themeColor = .macOS
  }

  /// A hold with five peaks close enough that some labels have arrows, the third added by hand.
  private func state() -> PeakHold.State {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 250, count: 450)
    let peaks = [200, 214, 228, 242, 256].enumerated().map { i, column in
      for d in -6...6 { rows[column - 30 + d] = 150 + abs(d) * 8 }
      var peak = PeakHold.Peak(column: column, row: 150, time: start.addingTimeInterval(Double(i) * 2))
      peak.number = i + 1
      peak.frequency = scale.frequency(column: column, of: graph)
      peak.level = scale.level(atRow: 150)
      peak.byHand = i == 2
      return peak
    }
    var state = PeakHold.State(
      graph: graph, rows: rows, times: Array(repeating: start, count: 450), scale: scale, peaks: peaks, since: start,
      window: 60)
    state.peaks = peaks
    return state
  }

  private func layers(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }

  private func color(_ color: CGColor?) -> NSColor? { color.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) } }

  /// `color` over `under`, as the screen shows it.
  private func over(_ color: CGColor, _ under: NSColor) throws -> NSColor {
    let c = try XCTUnwrap(self.color(color))
    return try XCTUnwrap(under.usingColorSpace(.sRGB)?.blended(withFraction: c.alphaComponent, of: c.withAlphaComponent(1)))
  }

  private let sheets = [
    LabelLook.light.sheet, NSColor(srgbRed: 125 / 255, green: 125 / 255, blue: 125 / 255, alpha: 1),  // Reduce transparency
  ]

  /// Light only in the app's own look, in a light window, over its frosted sheet.
  func testWhichWindowsHaveLightLabels() {
    XCTAssertEqual(LabelLook.of(light, blackIsClear: true, glass: false), .light)
    XCTAssertEqual(LabelLook.of(dark, blackIsClear: true, glass: false), .dark)
    XCTAssertEqual(LabelLook.of(light, blackIsClear: true, glass: true), .dark, "Liquid Glass is always dark")
    XCTAssertEqual(LabelLook.of(light, blackIsClear: false, glass: false), .dark, "on the picture's own black")
  }

  /// Black words stand 4.5 to 1 on a label at rest, at every step of its wash and over anything it may cover, in
  /// every theme colour, and the wash at its fullest is far from a label at rest.
  func testTheWordsReadOnTheLightLabelsInEveryThemeColour() throws {
    let under = sheets + [.black, .white, .systemYellow, .systemBlue]
    for theme in ThemeColor.allCases {
      var theme = theme.fixed ?? .controlAccentColor
      light.performAsCurrentDrawingAppearance { theme = theme.usingColorSpace(.sRGB) ?? theme }
      for step in 0...20 {
        let ground = LabelLook.light.background(washed: Double(step) / 20, in: theme)
        for sheet in under {
          XCTAssertGreaterThanOrEqual(
            Look.contrast(try over(ground, sheet), LabelLook.light.words), 4.5, "\(theme) at \(step) of 20")
        }
      }
      XCTAssertEqual(LabelLook.light.background(washed: 1, in: theme).alpha, 1, accuracy: 0.001)
    }
  }

  /// An edge and an arrow's colour stand 3 to 1 against the grey sheet or against the white beside them, in every
  /// colour the labels can have. On a white sheet, where the edge alone gives a label its shape, against white.
  func testEdgesAndArrowsReadOnTheSheet() throws {
    for sheet in [LabelLook.light.sheet, .white, NSColor(srgbRed: 0.93, green: 0.93, blue: 0.93, alpha: 1)] {
      let look = LabelLook.light(on: sheet)
      for named in ThemeColor.allCases.compactMap(\.fixed) + PeakColor.fixed.map(\.color) {
        var mark = look.mark(.white)
        light.performAsCurrentDrawingAppearance { mark = look.mark(named) }
        let seen = try over(mark.color.withAlphaComponent(mark.opacity).cgColor, sheet)
        let best = max(Look.contrast(seen, sheet), Look.contrast(seen, .white))
        XCTAssertGreaterThanOrEqual(best, 2.99, "\(named) on \(sheet)")
        if sheet != LabelLook.light.sheet {
          XCTAssertGreaterThanOrEqual(Look.contrast(seen, .white), 2.99, "\(named) on \(sheet)")
        }
        XCTAssertGreaterThanOrEqual(mark.opacity, 0.8)
        // The arrow on the sheet is the colour of the edge it starts at, its glow not seen through it.
        let arrow = try over(mark.arrow.color.withAlphaComponent(mark.arrow.opacity).cgColor, sheet)
        XCTAssertLessThan(Look.contrast(arrow, seen), 1.02, "\(named)")
        if mark.halo == .white { XCTAssertEqual(mark.arrow.opacity, 1) }
      }
    }
  }

  /// The dark labels' colours to the digit, as they were before the light ones came.
  func testTheDarkLabelsAreAsTheyWere() throws {
    let blue = NSColor(srgbRed: 0, green: 122 / 255, blue: 1, alpha: 1)
    let rest = try XCTUnwrap(color(LabelLook.dark.background(washed: 0, in: blue)))
    XCTAssertEqual([rest.redComponent, rest.alphaComponent], [0, 0.72])
    let full = try XCTUnwrap(color(LabelLook.dark.background(washed: 1, in: blue)))
    XCTAssertEqual(full.alphaComponent, 0.72 + 0.28 * 0.55, accuracy: 0.0001)
    XCTAssertEqual(full.blueComponent, 0.55 / (0.72 + 0.28 * 0.55), accuracy: 0.0001)
    XCTAssertEqual(LabelLook.dark.words, .white)
    XCTAssertEqual(LabelLook.dark.mark(blue), LabelLook.Mark(color: blue, opacity: 0.8, halo: .black))
  }

  /// The theme changed with labels on the screen, one of them washing: the next drawing has them all in the other
  /// look, at the same places with the same words, the wash going on from where it was, and back again as it was.
  func testTheLabelsChangeWithTheThemeMidWash() throws {
    Preferences.themeColor = .blue
    for readouts in [PeakLook.Readouts.labels, .box] {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.titled], backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      window.appearance = dark
      let view = ScreenView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
      view.blackIsClear = true
      view.peakReadouts = readouts
      window.contentView = view
      let state = state()
      var before = state
      before.peaks.removeFirst()
      view.showPeaks(before, continuing: false)
      let new = view.showPeaks(state).entered
      XCTAssertEqual(new.count, 1)
      func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
      settle()
      func drawn() throws -> (frames: [CGRect], words: [NSColor], grounds: [CALayer]) {
        let all = layers(try XCTUnwrap(view.layer?.sublayers?.first { $0.name == "peaks" }))
        let words = all.compactMap { $0 as? CATextLayer }.compactMap {
          ($0.string as? NSAttributedString)?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        }
        return (all.map(\.frame), words, all.filter { $0.name == "label background" })
      }
      let first = try drawn()
      window.appearance = light
      settle()
      let second = try drawn()
      XCTAssertEqual(second.frames, first.frames, "nothing moved")
      XCTAssertFalse(second.words.contains(.white), "no white words left (\(readouts))")
      XCTAssertTrue(first.words.contains(.white))
      if readouts == .labels {
        XCTAssertEqual(first.grounds.count, 4, "the one by hand is filled")
        let washing = second.grounds.compactMap { $0.animation(forKey: "wash") as? CAKeyframeAnimation }
        let was = first.grounds.compactMap { $0.animation(forKey: "wash") as? CAKeyframeAnimation }
        XCTAssertEqual(washing.count, 1)
        XCTAssertEqual(washing.map(\.beginTime), was.map(\.beginTime), "the same wash, not one begun again")
        for ground in second.grounds where ground.animation(forKey: "wash") == nil {
          XCTAssertEqual(color(ground.backgroundColor)?.redComponent ?? 0, 1, accuracy: 0.001)
        }
      }
      window.appearance = dark
      settle()
      let third = try drawn()
      XCTAssertEqual(third.frames, first.frames)
      XCTAssertEqual(third.words, first.words)
    }
  }

  /// A recording, a GIF and a screenshot have the dark labels whatever the window has. TinySAKit draws them, which
  /// knows nothing of `LabelLook`, and what the app gives it is the same in a light window: the colours, and the wash
  /// at the dark labels' strength.
  func testRecordingsAreAskedForTheSameInALightWindow() throws {
    Preferences.themeColor = .blue
    var looks: [PeakLook] = []
    for appearance in [dark, light] {
      appearance.performAsCurrentDrawingAppearance { looks.append(Preferences.gifLook(.labels)) }
    }
    XCTAssertEqual(looks[0], looks[1])
    XCTAssertEqual(looks[1].wash?.strength ?? 0, 0.55, accuracy: 0.0001)
  }
}
