import AppKit
import SwiftUI
import TinySAKit

/// Peaks › Custom Labels…: how to add a custom label, a picture of one beside a label Peak hold picked, and Settings'
/// Custom labels need ⌘-click. With Peaks › None or tinySA Markers it says custom labels need the app's peaks, and Turn
/// On Labels chooses Peaks › Labels.
struct CustomLabelsView: View {
  @AppStorage(Preferences.Key.peakHold, store: Preferences.defaults) private var peakHold = true
  @AppStorage(Preferences.Key.analyzerMarkers, store: Preferences.defaults) private var analyzerMarkers = false
  @AppStorage(Preferences.Key.customLabelsNeedCommand, store: Preferences.defaults) private var needCommand = false
  /// Peaks › Labels chosen.
  var turnOnLabels: () -> Void = {}
  /// The picture, made once (`CustomLabels.picture`).
  var picture: NSImage? = CustomLabels.picture()

  static let width: CGFloat = 400

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      if let picture {
        Image(nsImage: picture)
          .resizable()
          .interpolation(.high)
          .aspectRatio(contentMode: .fit)
          .clipShape(RoundedRectangle(cornerRadius: 6))
          .accessibilityLabel("A peak with a custom label, beside a peak labeled by Peak hold")
      }
      VStack(alignment: .leading, spacing: 8) {
        ForEach(CustomLabels.lines(needCommand: needCommand), id: \.self) { line in
          Text(line).fixedSize(horizontal: false, vertical: true)
        }
      }
      if !peakHold || analyzerMarkers {
        HStack(spacing: 10) {
          Text(CustomLabels.unavailable(markers: analyzerMarkers))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 8)
          Button("Turn On Labels", action: turnOnLabels)
        }
      }
      Toggle(CustomLabels.needCommandTitle, isOn: $needCommand)
        .help(CustomLabels.needCommandTip)
    }
    .font(.system(size: 13))
    .padding(20)
    .frame(width: Self.width)
  }
}

/// The words and the picture of Peaks › Custom Labels…, and its window: one at a time, closed with ⌘W.
@MainActor
final class CustomLabels: NSObject, NSWindowDelegate {
  static let shared = CustomLabels()
  private(set) var window: NSWindow?
  /// Peaks › Labels chosen (`AppDelegate.choosePeaks`).
  var turnOnLabels: () -> Void = {}

  static let needCommandTitle = "Custom labels need ⌘-click"
  static let needCommandTip =
    "Only ⌘-click adds and removes custom labels, and every plain click on the screen goes to the tinySA"

  /// What the window says, a line each. `flat`: Settings › Peaks › Line at peak minimum, under which a label goes only on
  /// a peak over the line.
  static func lines(needCommand: Bool, flat: Bool = PeakHold.flatLine) -> [String] {
    (needCommand
      ? [
        "⌘-click a peak to add a custom label. ⌘-click the label or its peak to remove it."
      ]
      : [
        "Click a peak to add a custom label. Click the label or its peak again to remove it.",
        "⌘-click labels a peak even where a plain click goes to the tinySA.",
      ])
      + (flat ? ["A peak stands over the held line. Under the line there's nothing to label."] : [])
      + [
        "A custom label goes when its peak's hold time ends, and with Clear Peaks.",
        "Custom labels work with Peaks › Labels and Box, and show in the Side List.",
      ]
  }

  /// Why there are no custom labels now, with Peaks › None or tinySA Markers.
  static func unavailable(markers: Bool) -> String {
    markers ? "Peaks shows tinySA Markers now." : "Peaks is set to None now."
  }

  func show() {
    if let window {
      window.makeKeyAndOrderFront(nil)
      return
    }
    let host = NSHostingController(rootView: CustomLabelsView(turnOnLabels: { [weak self] in self?.turnOnLabels() }))
    let window = ThemedWindow(contentViewController: host)
    window.styleMask = [.titled, .closable]
    window.title = "Custom Labels"
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.center()
    window.delegate = self
    self.window = window
    window.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    window = nil
  }

  // MARK: The picture

  /// A part of a tinySA's graph, drawn as the window draws it: two peaks on the held line, the higher with the label
  /// Peak hold gave it, the lower with a custom label, filled, and the pointer on it. Twice the screen's size.
  static func picture() -> NSImage? {
    let (state, scene, pointer) = CustomLabelExample.scene()
    // The screen at 3 points a pixel, the part with the peaks kept: columns 100 to 400, rows 30 to 215.
    let k: CGFloat = 3
    let full = CGSize(width: 480 * k, height: 320 * k)
    let part = CGRect(x: 100 * k, y: 30 * k, width: 300 * k, height: 185 * k)  // from the screen's top left
    let size = part.size
    guard
      let context = CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let screen = scene.image()
    else { return nil }
    context.interpolationQuality = .none
    context.translateBy(x: -part.minX, y: -(full.height - part.maxY))
    context.draw(screen, in: CGRect(origin: .zero, size: full))
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    overlay.labelColor = Preferences.peakLabelColor.color
    let container = CALayer()
    container.frame = CGRect(origin: .zero, size: full)
    container.addSublayer(overlay.layer)
    overlay.show(state, in: container.frame, scale: k, contentsScale: k)
    container.render(in: context)
    // The pointer, its tip on the custom label's peak a little under its top.
    let tip = CGPoint(x: (CGFloat(pointer.column) + 1.5) * k, y: full.height - (CGFloat(pointer.row) + 6) * k)
    context.addPath(Self.arrow(at: tip, size: 22 * k / 2))
    context.setFillColor(NSColor.black.cgColor)
    context.setStrokeColor(NSColor.white.cgColor)
    context.setLineWidth(k * 0.8)
    context.setLineJoin(.round)
    context.drawPath(using: .fillStroke)
    guard let image = context.makeImage() else { return nil }
    return NSImage(cgImage: image, size: NSSize(width: size.width / 2.5, height: size.height / 2.5))
  }

  /// The Mac's pointer arrow as a path, `size` tall, its tip at `tip` (y up).
  private static func arrow(at tip: CGPoint, size: CGFloat) -> CGPath {
    let points: [(CGFloat, CGFloat)] = [
      (0, 0), (0, -1), (0.27, -0.75), (0.45, -1.13), (0.6, -1.06), (0.43, -0.69), (0.75, -0.69),
    ]
    let path = CGMutablePath()
    path.addLines(between: points.map { CGPoint(x: tip.x + $0.0 * size * 0.8, y: tip.y + $0.1 * size * 0.8) })
    path.closeSubpath()
    return path
  }
}
