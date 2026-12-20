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

    /// The sheet over any material, from black to the white a white page could make it: light enough for the dark words
    /// and traces on it, and never so near white that the labels' white is lost on it.
    func testTheLightSheetIsAVeryLightGreyWhateverIsBehind() throws {
      let wash = Frost.wash(light: true, reducesTransparency: false)
      func sheet(over material: CGFloat) -> CGFloat { material * (1 - wash.alphaComponent) + wash.redComponent * 255 * wash.alphaComponent }
      XCTAssertEqual(sheet(over: 228), 237, accuracy: 0.5, "as the pictures have it")
      XCTAssertEqual(sheet(over: 255), 241, accuracy: 0.5, "over a white page")
      XCTAssertGreaterThan(sheet(over: 0), 200)
      XCTAssertEqual(Frost.wash(light: true, reducesTransparency: true), Frost.lightSheet, "plain, the same grey")
      XCTAssertEqual(Frost.lightSheet.redComponent * 255, 237, accuracy: 0.5)
      for reduces in [false, true] {
        XCTAssertEqual(Frost.wash(light: false, reducesTransparency: reduces), NSColor.black.withAlphaComponent(0.45))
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
          XCTAssertEqual(surface, 237, accuracy: 3, "step \(step)")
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
