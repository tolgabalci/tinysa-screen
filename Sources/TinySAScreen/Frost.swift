import AppKit
import SwiftUI

/// The Mac's own frosted material, as a Finder sidebar has it: what's behind the window shows through, blurred, while
/// the window is in front, and it's a plain grey while the window is behind or the Mac reduces transparency. The
/// window's toolbar and side list sit on one sheet of it (`ScreenAndList`), Settings' list of sections on another.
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

  /// A trial, off in the app: the whole window frosted. The material is under the picture too, the picture's black is
  /// see-through and its traces, grid and words stay opaque over a wash of black that keeps them readable. Turned on by
  /// the showcase alone (TINYSA_SCREEN_SHOWCASE_FROST=whole, in debug builds).
  static let whole: Bool = {
    #if DEBUG
      return ["whole", "one"].contains(ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_FROST"] ?? "")
    #else
      return false
    #endif
  }()

  /// A second trial, off in the app too: the whole window frosted as `whole` has it, and the side list on the very
  /// sheet the picture is on, the same material under the same wash, with no line between them. The list wears the
  /// dark look whatever the window's, as the picture does (TINYSA_SCREEN_SHOWCASE_FROST=one, in debug builds).
  static let one: Bool = {
    #if DEBUG
      return ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_FROST"] == "one"
    #else
      return false
    #endif
  }()

  /// How dark the wash under the picture is while the whole window is frosted.
  static let washUnderPicture: CGFloat = 0.45

  /// `image` with its black see-through: every pixel darker than `floor` in red, green and blue is cleared, the rest
  /// kept as they are, so the analyzer's pixels stay sharp.
  static func withoutBlack(_ image: CGImage, floor: UInt8 = 20) -> CGImage? {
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
