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
