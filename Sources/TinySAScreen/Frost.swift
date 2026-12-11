import AppKit
import SwiftUI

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

  /// How dark the wash of black is over the sheet under the picture and the list: 45%, and 55% in the lighter look
  /// (`lighter`), where more of what's behind the window would otherwise show through the traces and the list.
  static func wash(lighter: Bool) -> CGFloat { lighter ? 0.55 : 0.45 }

  /// Whether the app's own look is in its lighter form: the window in the light appearance, the frost showing what's
  /// behind it. With Reduce Transparency on the material is a plain grey, and the look stays as it was.
  static func lighter(_ appearance: NSAppearance, reducesTransparency: Bool) -> Bool {
    !reducesTransparency && appearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua
  }

  /// Whether the Mac reduces transparency (System Settings › Accessibility › Display). Tests say.
  static var reducesTransparency: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
  /// The picture's pixels darker than this in red, green and blue are drawn clear over the sheet.
  static let blackFloor: UInt8 = 20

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
