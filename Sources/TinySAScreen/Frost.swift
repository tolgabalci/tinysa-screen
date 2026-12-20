import AppKit
import SwiftUI
import TinySAKit

/// The Mac's own frosted material, as a Finder sidebar has it: what's behind the window shows through, blurred, while
/// the window is in front, and it's a plain grey while the window is behind or the Mac reduces transparency. In the
/// app's own look the whole window is on it (`ScreenAndList`), and Settings' list of sections on a sheet of its own.
///
/// The window server draws what shows through, so a window that is never shown has none of it: there AppKit draws the
/// material as a plain grey (58 of 255 in the dark look in front, 228 in the light one), and the showcase's pictures
/// have that.
final class Frost: NSVisualEffectView {
  override init(frame: NSRect) {
    super.init(frame: frame)
    material = .sidebar
    blendingMode = .behindWindow
    state = .followsWindowActiveState
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// The material the window is on: the sidebar's, or in the light look the one of the Mac's floating panels. The light
  /// sidebar material is nearly all its own white: teal and red behind it came out (200, 229, 232) and (226, 205, 208)
  /// on the screen (macOS 27.2), where this one gives (114, 198, 225) and (239, 124, 130). With Reduce Transparency on
  /// both are plain, and it stays the sidebar's.
  static func material(light: Bool, reducesTransparency: Bool) -> NSVisualEffectView.Material {
    light && !reducesTransparency ? .hudWindow : .sidebar
  }

  /// The wash over the sheet under the picture and the list: black at 45%, or in the light look a very light grey at
  /// 70%, which lets as much colour through as the dark look does. Over a white page the sheet is 236 of 255, so the
  /// white labels stand out from it, and over a nearly black one 204, which the traces are made for (`LightPicture`).
  /// With Reduce Transparency on the light sheet is plain (`lightSheet`).
  static func wash(light: Bool, reducesTransparency: Bool) -> NSColor {
    guard light else { return NSColor.black.withAlphaComponent(0.45) }
    return reducesTransparency ? lightSheet : grey(234, 0.7)
  }

  /// The wash behind the toolbar: none, or in the light look a thinner one than the sheet's, so the bar is as much
  /// stronger in colour than the sheet as it is in the dark look.
  static func barWash(light: Bool, reducesTransparency: Bool) -> NSColor {
    light && !reducesTransparency ? grey(233, 0.55) : .clear
  }

  private static func grey(_ level: CGFloat, _ alpha: CGFloat) -> NSColor {
    NSColor(srgbRed: level / 255, green: level / 255, blue: level / 255, alpha: alpha)
  }

  /// The light look's sheet with nothing showing through: what the labels' edges and the list's words are judged
  /// against, and what a light GIF lies on.
  static let lightSheet = LightPicture.nsColor(LightPicture.sheet)

  /// Whether the Mac reduces transparency (System Settings › Accessibility › Display). Tests say.
  static var reducesTransparency: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
  /// The picture's pixels darker than this in red, green and blue are drawn clear over the sheet.
  static let blackFloor = LightPicture.blackFloor

  /// `image` with its black see-through: every pixel darker than `floor` in red, green and blue is cleared, the rest
  /// kept as they are, so the analyzer's pixels stay sharp.
  static func withoutBlack(_ image: CGImage, floor: UInt8 = Frost.blackFloor) -> CGImage? {
    let width = image.width
    let height = image.height
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.interpolationQuality = .none
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let data = context.data else { return nil }
    let pixels = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
    for i in stride(from: 0, to: width * height * 4, by: 4)
    where pixels[i] < floor && pixels[i + 1] < floor && pixels[i + 2] < floor {
      pixels[i] = 0
      pixels[i + 1] = 0
      pixels[i + 2] = 0
      pixels[i + 3] = 0
    }
    return context.makeImage()
  }
}

/// `Frost` behind SwiftUI's views.
struct FrostBehind: NSViewRepresentable {
  func makeNSView(context: Context) -> Frost { Frost() }
  func updateNSView(_ view: Frost, context: Context) {}
}

extension NSWindow {
  /// How tall the title bar is, the toolbar in it. A window whose content runs under its title bar
  /// (`.fullSizeContentView`) counts the bar as content, so its sizes add this.
  var barHeight: CGFloat { frame.height - contentLayoutRect.height }

  /// The window sized to have `size` below its title bar, whether its content runs under the bar or not.
  func setSizeBelowBar(_ size: NSSize) {
    let under = styleMask.contains(.fullSizeContentView) ? barHeight : 0
    setContentSize(NSSize(width: size.width, height: size.height + under))
  }
}
