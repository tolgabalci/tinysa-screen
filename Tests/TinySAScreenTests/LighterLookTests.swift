#if DEBUG
  import AppKit
  import Combine
  import SwiftUI
  import XCTest

  @testable import TinySAKit
  @testable import TinySAScreen

  /// The app's own look in the light appearance: the wash over the frost under the picture and the side list is
  /// black at 55% (45% in the dark appearance, as before), and the list's ink is stronger, its rows white at medium
  /// weight and its column heads white at 85%, so the list is a few points wider. The dark appearance is as it was,
  /// and so is the light one with Reduce Transparency on. The window is never shown: it's pictured as the showcase
  /// pictures one, where the material draws as a plain grey (58 of 255 dark, 228 light).
  @MainActor
  final class LighterLookTests: XCTestCase {
    private var keptGlass = false
    private var keptReduces: (() -> Bool)!
    private var keptSize: Any?
    private var columnsWatch: AnyCancellable?

    override func setUp() async throws {
      await MainActor.run {
        _ = NSApplication.shared
        keptGlass = ToolbarLook.glass
        keptReduces = Frost.reducesTransparency
        keptSize = Preferences.defaults.object(forKey: Preferences.Key.sideListTextSize)
        ToolbarLook.glass = false
        Frost.reducesTransparency = { false }
        SideListLook.lighterWindow = false
      }
    }

    override func tearDown() async throws {
      await MainActor.run {
        ToolbarLook.glass = keptGlass
        Frost.reducesTransparency = keptReduces
        SideListLook.lighterWindow = false
        if let keptSize {
          Preferences.defaults.set(keptSize, forKey: Preferences.Key.sideListTextSize)
        } else {
          Preferences.defaults.removeObject(forKey: Preferences.Key.sideListTextSize)
        }
      }
    }

    private func settle(_ window: NSWindow) {
      for _ in 0..<5 {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
      }
    }

    /// The window's content with the list shown, wired to the list's model as the app wires it.
    private func content(_ list: PeakList) -> (NSWindow, ScreenAndList) {
      let content = ScreenAndList(
        screen: NSView(), list: NSHostingView(rootView: PeakListView(list: list)), listWidth: list.width)
      content.onLighter = { [weak list] lighter in list?.lighterWindow = lighter }
      // The list's width follows its columns, as the app has it.
      columnsWatch = list.$columns.sink { [weak list, weak content] _ in
        DispatchQueue.main.async { if let list { content?.listWidth = list.width } }
      }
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

    func testTheWashIs55PercentInTheLighterLookOnly() {
      XCTAssertEqual(Frost.wash(lighter: false), 0.45)
      XCTAssertEqual(Frost.wash(lighter: true), 0.55)
      let light = NSAppearance(named: .aqua)!
      let dark = NSAppearance(named: .darkAqua)!
      XCTAssertTrue(Frost.lighter(light, reducesTransparency: false))
      XCTAssertFalse(Frost.lighter(dark, reducesTransparency: false))
      XCTAssertFalse(Frost.lighter(light, reducesTransparency: true), "Reduce Transparency: as it was")
      XCTAssertFalse(Frost.lighter(dark, reducesTransparency: true))
    }

    /// Dark, then light, then dark again, pictured: dark is 45% over the dark material both times, with the list as
    /// it was; light is 55% over the light material, with the stronger ink and a list a few points wider. The picture
    /// and the list are one surface either way.
    func testDarkAndLightPictured() throws {
      let list = PeakList()
      list.textSize = .medium
      let (window, content) = content(list)
      var pictured: [String: (surface: Double, underList: Double, width: CGFloat)] = [:]
      for (step, name) in [(0, NSAppearance.Name.darkAqua), (1, .aqua), (2, .darkAqua)] {
        window.appearance = NSAppearance(named: name)
        settle(window)
        let light = name == .aqua
        XCTAssertEqual(content.lighter, light, "step \(step)")
        XCTAssertEqual(list.lighterWindow, light, "step \(step): the list's model is told")
        XCTAssertEqual(
          content.wash.layer?.backgroundColor?.alpha ?? 0, light ? 0.55 : 0.45, accuracy: 0.001, "step \(step)")
        let look = SideListLook.current
        XCTAssertEqual(look.rowsMedium, light, "step \(step)")
        XCTAssertEqual(
          look.rowInk(false, false, false), light ? Color.white.opacity(0.65) : Color(nsColor: Look.secondary),
          "step \(step): a row no longer held")
        XCTAssertNotEqual(look.rowInk(false, false, false), look.rowInk(false, false, true), "step \(step): gone and held differ")
        XCTAssertEqual(look.rowInk(false, false, true), light ? .white : Color(nsColor: Look.text), "step \(step): a held row")
        XCTAssertEqual(look.rowInk(true, false, true), Color(nsColor: Look.onSelection), "step \(step): highlighted, white on the darker shade")
        XCTAssertNotEqual(look.rowInk(true, false, false), look.rowInk(true, false, true), "step \(step): highlighted, gone looks gone")
        XCTAssertEqual(look.headInk, light ? Color.white.opacity(0.85) : Color(nsColor: Look.secondary), "step \(step)")
        XCTAssertEqual(look.text, SideListLook.own.text, "step \(step): the title and the controls as they were")
        XCTAssertEqual(list.columns.medium, light, "step \(step): the columns measured for the rows' weight")
        // As the app does when it shows the list.
        if step == 0 { content.listWidth = list.width }
        XCTAssertEqual(content.listWidth, list.width, "step \(step): the list's width follows its columns")
        let picture = try XCTUnwrap(Showcase.picture(of: window))
        let bar = window.barOverContent
        let surface = try grey(picture, 300, bar + 300)
        let underList = try grey(picture, 1000 - list.width / 2, bar + 520)
        // The material alone: the same place pictured with the wash taken away.
        content.wash.isHidden = true
        let material = try grey(try XCTUnwrap(Showcase.picture(of: window)), 300, bar + 300)
        content.wash.isHidden = false
        pictured["\(step)"] = (surface, underList, list.width)
        print("lighter look step \(step) \(light ? "light" : "dark"): material \(material), surface \(surface), under the list \(underList), list \(list.width) wide")
        XCTAssertEqual(surface, underList, accuracy: 2, "step \(step): one surface under the picture and the list")
        XCTAssertEqual(
          surface, material * (light ? 0.45 : 0.55), accuracy: 3,
          "step \(step): black at \(light ? 55 : 45)% over the material (\(material))")
        XCTAssertEqual(material > 128, light, "step \(step): the material is the appearance's")
      }
      let (dark, light, again) = (try XCTUnwrap(pictured["0"]), try XCTUnwrap(pictured["1"]), try XCTUnwrap(pictured["2"]))
      XCTAssertLessThan(dark.surface, 40, "dark: a dark surface")
      XCTAssertEqual(light.surface, 105, accuracy: 12, "light: a mid grey, darker than the 45% wash gave (about 130)")
      XCTAssertEqual(again.surface, dark.surface, accuracy: 0.5, "dark again: the same")
      XCTAssertEqual(again.width, dark.width, "dark again: the list as wide as it was")
      XCTAssertGreaterThan(light.width, dark.width, "light: heavier rows, a wider list")
      XCTAssertLessThanOrEqual(light.width - dark.width, 16, "by a few points")
      // The dark list is as it was before this look came: its columns measured at regular weight.
      let regular = SideListColumns.measure(
        scale: list.textSize.scale, numbered: list.numbered, hours24: list.hours24, unit: list.shown.unit, numbers: [],
        lasted: [], frequencies: [], levels: [])
      XCTAssertEqual(list.columns, regular)
    }

    /// The contrast of two greys (0 to 255), as WCAG has it: the lighter's luminance over the darker's.
    private func contrast(_ a: Double, _ b: Double) -> Double {
      func luminance(_ grey: Double) -> Double {
        let c = grey / 255
        return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
      }
      let (high, low) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
      return (high + 0.05) / (low + 0.05)
    }

    /// In the lighter look a row whose peak is gone is dimmer than a held one, as in the dark look, and still reads:
    /// white at 65% is at least 3 to 1 against the sheet, as pictured (the light material under the 55% wash) and
    /// over the lightest the material can be. A held row is white.
    func testAGoneRowIsDimmerThanAHeldOneAndStillReads() throws {
      let look = SideListLook.ownLighter
      XCTAssertEqual(look.rowInk(false, false, true), .white, "held")
      XCTAssertEqual(look.rowInk(false, false, false), Color.white.opacity(SideListLook.goneRowInk), "gone")
      XCTAssertNotEqual(look.rowInk(false, false, false), look.rowInk(false, false, true))
      XCTAssertEqual(look.rowInk(false, true, false), Color.white.opacity(SideListLook.goneRowInk), "lit after a copy, still gone")
      XCTAssertEqual(
        look.rowInk(true, false, false), Color(nsColor: Look.onSelection).opacity(SideListLook.goneOnAccent),
        "highlighted, gone looks gone")
      XCTAssertTrue(look.rowsMedium, "both at medium weight")
      XCTAssertEqual(SideListLook.goneRowInk, 0.65)
      // The sheet as pictured, and over a material of pure white.
      let list = PeakList()
      let (window, content) = content(list)
      window.appearance = NSAppearance(named: .aqua)
      settle(window)
      XCTAssertTrue(content.lighter)
      let pictured = try grey(try XCTUnwrap(Showcase.picture(of: window)), 300, window.barOverContent + 300)
      for (name, sheet) in [("as pictured", pictured), ("over white", 255 * (1 - Frost.wash(lighter: true)))] {
        let gone = 255 * SideListLook.goneRowInk + sheet * (1 - SideListLook.goneRowInk)
        let ratio = contrast(gone, sheet)
        print("lighter look gone row \(name): sheet \(Int(sheet)), words \(Int(gone)), contrast \(String(format: "%.2f", ratio)), held \(String(format: "%.2f", contrast(255, sheet)))")
        XCTAssertGreaterThanOrEqual(ratio, 3, "\(name): a gone row's words against the sheet (\(sheet))")
        XCTAssertGreaterThan(contrast(255, sheet), ratio + 1, "\(name): a held row stands out from a gone one")
      }
    }

    /// With Reduce Transparency on, the light appearance keeps the 45% wash and the list's ink as it was.
    func testReduceTransparencyKeepsItAsItWas() throws {
      Frost.reducesTransparency = { true }
      let list = PeakList()
      let (window, content) = content(list)
      window.appearance = NSAppearance(named: .aqua)
      settle(window)
      XCTAssertFalse(content.lighter)
      XCTAssertFalse(list.lighterWindow)
      XCTAssertEqual(content.wash.layer?.backgroundColor?.alpha ?? 0, 0.45, accuracy: 0.001)
      XCTAssertFalse(SideListLook.current.rowsMedium)
      // Turned off, the lighter look comes.
      Frost.reducesTransparency = { false }
      content.updateLighter()
      XCTAssertTrue(content.lighter)
      XCTAssertTrue(list.lighterWindow)
      XCTAssertEqual(content.wash.layer?.backgroundColor?.alpha ?? 0, 0.55, accuracy: 0.001)
    }

    /// The list is wider in the lighter look at every text size, numbered or not, and its header's one row fits it,
    /// at the narrowest too (Labels, with no numbers' column).
    func testTheHeaderFitsTheWiderList() {
      for size in SideListTextSize.allCases {
        for numbered in [false, true] {
          func list(lighter: Bool) -> PeakList {
            let list = PeakList()
            list.textSize = size
            list.numbered = numbered
            list.lighterWindow = lighter
            list.fitColumns(afresh: true)
            return list
          }
          let dark = list(lighter: false)
          let darkWidth = dark.width
          let light = list(lighter: true)
          let name = "\(size) \(numbered ? "numbered" : "labels")"
          XCTAssertGreaterThanOrEqual(light.width, darkWidth, name)
          XCTAssertLessThanOrEqual(light.width - darkWidth, 20, "\(name): a few points wider")
          let needed = PeakListView.headerWidth(size, markers: false)
          XCTAssertGreaterThanOrEqual(light.width, needed, "\(name): room for the header's row")
          let header = NSHostingView(rootView: PeakListView(list: light).header.frame(width: light.width))
          XCTAssertEqual(
            header.fittingSize.height, (HeaderControlStyle.height + 16) * size.scale, accuracy: 0.5,
            "\(name): one row, \(Int(light.width)) wide (dark \(Int(darkWidth)))")
          print("lighter look list \(name): dark \(Int(darkWidth)), light \(Int(light.width))")
          light.lighterWindow = false
        }
      }
    }
  }
#endif
