#if DEBUG
  import AppKit
  import SwiftUI
  import XCTest

  @testable import TinySAKit
  @testable import TinySAScreen

  /// The app's own look in the light appearance: the sheet under the picture and the side list is a very light grey,
  /// whatever is behind the window, and the list is in the light look's ink. The dark appearance is black at 45% over the
  /// dark material, as it was. The window is never shown: it's pictured as the showcase pictures one, where the
  /// material draws as a plain grey (58 of 255 dark, 228 light).
  @MainActor
  final class LightLookTests: XCTestCase {
    private var keptGlass = false
    private var keptReduces: (() -> Bool)!

    override func setUp() async throws {
      await MainActor.run {
        _ = NSApplication.shared
        keptGlass = ToolbarLook.glass
        keptReduces = Frost.reducesTransparency
        ToolbarLook.glass = false
        Frost.reducesTransparency = { false }
      }
    }

    override func tearDown() async throws {
      await MainActor.run {
        ToolbarLook.glass = keptGlass
        Frost.reducesTransparency = keptReduces
      }
    }

    private func settle(_ window: NSWindow) {
      for _ in 0..<3 {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
      }
    }

    private func content(_ list: PeakList) -> (NSWindow, ScreenAndList) {
      let content = ScreenAndList(
        screen: NSView(), list: NSHostingView(rootView: PeakListView(list: list)), listWidth: list.width)
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600), styleMask: [.titled, .resizable],
        backing: .buffered, defer: true)
      window.isReleasedWhenClosed = false
      window.contentView = content
      content.listShown = true
      return (window, content)
    }

    /// The grey of the picture at a point from its top left (red, green and blue alike there).
    private func grey(_ image: CGImage, _ x: CGFloat, _ y: CGFloat) throws -> Double {
      let data = try XCTUnwrap(image.dataProvider?.data as Data?)
      let scale = CGFloat(image.width) / 1000
      let at = Int(y * scale) * image.bytesPerRow + Int(x * scale) * 4
      return (Double(data[at]) + Double(data[at + 1]) + Double(data[at + 2])) / 3
    }

    /// What the materials came out as on the screen over teal, red, white, a nearly black page and grey (macOS 27.2).
    private static let seenLight: [[CGFloat]] = [
      [114, 198, 225], [239, 124, 130], [236, 240, 243], [131, 134, 139], [179, 183, 186],
    ]
    private static let seenDark: [[CGFloat]] = [[39, 70, 86], [82, 40, 42]]

    /// `material` under `wash`.
    private func washed(_ material: [CGFloat], _ wash: NSColor) throws -> NSColor {
      let wash = try XCTUnwrap(wash.usingColorSpace(.sRGB))
      let over = [wash.redComponent, wash.greenComponent, wash.blueComponent]
      let mixed = zip(material, over).map { $0 / 255 * (1 - wash.alphaComponent) + $1 * wash.alphaComponent }
      return NSColor(srgbRed: mixed[0], green: mixed[1], blue: mixed[2], alpha: 1)
    }

    /// What's behind the window shows in the light look as it does in the dark one: teal and red behind it are at
    /// least as far apart on the sheet, and on the toolbar's.
    func testWhatsBehindShowsAsMuchAsInTheDarkLook() throws {
      func apart(_ one: NSColor, _ other: NSColor) -> CGFloat {
        abs(one.redComponent - other.redComponent) + abs(one.greenComponent - other.greenComponent)
          + abs(one.blueComponent - other.blueComponent)
      }
      for wash in [Frost.wash, Frost.barWash] {
        let dark = try Self.seenDark.map { try washed($0, wash(false, false)) }
        let light = try Self.seenLight.prefix(2).map { try washed($0, wash(true, false)) }
        XCTAssertGreaterThanOrEqual(apart(light[0], light[1]), apart(dark[0], dark[1]))
      }
    }

    /// Over any of them the traces, the words and the held line read, and the labels' white is plainly whiter than the
    /// sheet. With Reduce Transparency on the sheet is plain. The dark look is as it was.
    func testThePictureAndTheLabelsReadOverAnything() throws {
      for material in Self.seenLight {
        let sheet = try washed(material, Frost.wash(light: true, reducesTransparency: false))
        for (n, trace) in LightPicture.traces.enumerated() {
          XCTAssertGreaterThanOrEqual(Look.contrast(LightPicture.nsColor(trace), sheet), 3, "Trace \(n + 1), \(material)")
        }
        for color in PeakColor.fixed {
          XCTAssertGreaterThanOrEqual(Look.contrast(LightPicture.ink(color.color), sheet), 3, "\(color) line, \(material)")
        }
        XCTAssertGreaterThanOrEqual(Look.contrast(LightPicture.nsColor(LightPicture.ink((1, 1, 1))), sheet), 7)
        XCTAssertGreaterThanOrEqual(Look.contrast(.white, sheet), 1.17, "a label's white, \(material)")
      }
      XCTAssertEqual(Frost.wash(light: true, reducesTransparency: true), Frost.lightSheet)
      XCTAssertEqual(Frost.material(light: true, reducesTransparency: true), .sidebar)
      for reduces in [false, true] {
        XCTAssertEqual(Frost.wash(light: false, reducesTransparency: reduces), NSColor.black.withAlphaComponent(0.45))
        XCTAssertEqual(Frost.barWash(light: false, reducesTransparency: reduces), .clear)
        XCTAssertEqual(Frost.material(light: false, reducesTransparency: reduces), .sidebar)
      }
    }

    /// Dark, then light, then light with Reduce Transparency turned on, then dark again: the sheet changes with each at
    /// once, one surface under the picture and the list, and the list follows the window.
    func testDarkAndLightPictured() throws {
      let list = PeakList()
      let (window, content) = content(list)
      settle(window)
      let width = list.width
      for (step, name, reduces) in [
        (0, NSAppearance.Name.darkAqua, false), (1, .aqua, false), (2, .aqua, true), (3, .darkAqua, false),
      ] {
        Frost.reducesTransparency = { reduces }
        window.appearance = NSAppearance(named: name)
        content.updateWash()
        settle(window)
        let picture = try XCTUnwrap(Showcase.picture(of: window))
        let bar = window.barOverContent
        let surface = try grey(picture, 300, bar + 300)
        if name == .aqua {
          XCTAssertEqual(surface, 237, accuracy: 4, "step \(step)")
        } else {
          XCTAssertLessThan(surface, 40, "step \(step)")
        }
        XCTAssertEqual(try grey(picture, 1000 - width / 2, bar + 520), surface, accuracy: 2, "step \(step): one surface")
        XCTAssertEqual(Look.isDark(content.list.effectiveAppearance), name == .darkAqua, "step \(step): the list's ink")
        XCTAssertEqual(list.width, width, "step \(step): the list as wide in either")
      }
    }

    /// The list's words on the light sheet: a held row's, a gone one's and the column heads', and a level's warning.
    func testTheListsWordsReadOnTheLightSheet() throws {
      let light = try XCTUnwrap(NSAppearance(named: .aqua))
      light.performAsCurrentDrawingAppearance {
        func seen(_ color: Color) -> NSColor {
          // Over the sheet as Core Animation composites it (`blended` mixes in another colour space).
          let ink = NSColor(color).usingColorSpace(.sRGB)!
          func part(_ value: CGFloat) -> CGFloat { value * ink.alphaComponent + 237 / 255 * (1 - ink.alphaComponent) }
          return NSColor(
            srgbRed: part(ink.redComponent), green: part(ink.greenComponent), blue: part(ink.blueComponent), alpha: 1)
        }
        let look = SideListLook.own
        for (name, color) in [
          ("held", look.rowInk(false, false, true)), ("gone", look.rowInk(false, false, false)), ("head", look.headInk),
          ("near the limit", PeakListView.warningInk(.near)), ("over the limit", PeakListView.warningInk(.overLimit)),
        ] {
          XCTAssertGreaterThanOrEqual(Look.contrast(seen(color), Frost.lightSheet), 4.45, name)
        }
      }
    }
  }
#endif
