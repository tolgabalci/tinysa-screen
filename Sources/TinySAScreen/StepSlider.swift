import AppKit
import SwiftUI

/// A slider of whole steps, filled in the theme colour up to its knob in both looks, as System Settings' sliders are.
/// SwiftUI's slider with a step draws tick marks and never fills in the app's own look (macOS 13's SDK), so it looked
/// disabled beside a switch that's on, and a continuous one rounded in its binding moved 0.45 a press of an arrow key
/// over ten steps, which rounded back to where it was (1.8.1). In macOS 26's look it keeps the system's dots under
/// it, as the system draws a slider of steps.
struct StepSlider: NSViewRepresentable {
  @Binding var value: Int
  let range: ClosedRange<Int>
  /// What VoiceOver names it, and what it says for its value.
  let label: String
  var spoken: (Int) -> String = { "\($0)" }
  /// Taken with the mouse (true) and let go (false), as SwiftUI's `onEditingChanged`.
  var editing: (Bool) -> Void = { _ in }

  @AppStorage(Preferences.Key.themeColor, store: Preferences.defaults)
    private var themeColor = ThemeColor.macOS.rawValue

  func makeNSView(context: Context) -> Control {
    let slider = Control(value: Double(value), minValue: Double(range.lowerBound), maxValue: Double(range.upperBound),
      target: context.coordinator, action: #selector(Coordinator.moved(_:)))
    slider.isContinuous = true
    slider.coordinator = context.coordinator
    slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
    return slider
  }

  func updateNSView(_ slider: Control, context: Context) {
    context.coordinator.owner = self
    slider.minValue = Double(range.lowerBound)
    slider.maxValue = Double(range.upperBound)
    slider.ticks = ToolbarLook.glass ? range.count : 0
    if slider.doubleValue != Double(value) { slider.doubleValue = Double(value) }
    slider.isEnabled = context.environment.isEnabled
    slider.controlSize = Self.size(context.environment.controlSize)
    // The theme colour chosen, else the Mac's accent as the slider has it. Disabled, the system's own grey.
    slider.trackFillColor = slider.isEnabled ? (ThemeColor(rawValue: themeColor) ?? .macOS).fixed : nil
    slider.cell?.setAccessibilityLabel(label)
    slider.cell?.setAccessibilityValueDescription(spoken(value))
  }

  func makeCoordinator() -> Coordinator { Coordinator(owner: self) }

  private static func size(_ size: ControlSize) -> NSControl.ControlSize {
    switch size {
    case .mini: .mini
    case .small: .small
    case .large: .large
    default: .regular
    }
  }

  /// Takes the slider's moves to the binding, a whole step at a time.
  final class Coordinator: NSObject {
    var owner: StepSlider
    init(owner: StepSlider) { self.owner = owner }

    @objc func moved(_ slider: Control) {
      let level = min(max(Int(slider.doubleValue.rounded()), owner.range.lowerBound), owner.range.upperBound)
      if slider.doubleValue != Double(level) { slider.doubleValue = Double(level) }  // the knob on its step
      guard level != owner.value else { return }
      owner.value = level
      slider.cell?.setAccessibilityValueDescription(owner.spoken(level))
    }

    func editing(_ taken: Bool) { owner.editing(taken) }
  }

  /// The slider itself: a step a press of an arrow key, whatever its width, and Home and End to its ends.
  final class Control: NSSlider {
    weak var coordinator: Coordinator?

    override class var cellClass: AnyClass? {
      get { Cell.self }
      set { super.cellClass = newValue }
    }

    /// Its tick marks, a step each and only their values allowed, or none.
    var ticks: Int {
      get { numberOfTickMarks }
      set {
        guard newValue != numberOfTickMarks else { return }
        numberOfTickMarks = newValue
        allowsTickMarkValuesOnly = newValue > 0
      }
    }

    override func mouseDown(with event: NSEvent) {
      coordinator?.editing(true)
      super.mouseDown(with: event)  // tracks the mouse till it's let go
      coordinator?.editing(false)
    }

    override func keyDown(with event: NSEvent) {
      switch event.specialKey {
      case .rightArrow?, .upArrow?: step(by: 1)
      case .leftArrow?, .downArrow?: step(by: -1)
      case .home?: step(to: minValue)
      case .end?: step(to: maxValue)
      default: super.keyDown(with: event)
      }
    }

    /// Moves `steps` whole steps from where it is, as far as its ends.
    func step(by steps: Int) { step(to: doubleValue.rounded() + Double(steps)) }

    private func step(to place: Double) {
      let place = min(max(place.rounded(), minValue), maxValue)
      guard place != doubleValue else { return }
      doubleValue = place
      sendAction(action, to: target)
    }
  }
}

extension StepSlider {
  /// Moves its knob to whole steps, and by the drag alone, never by the trackpad's pressure. A Force Touch trackpad sends pressure events
  /// during a drag, and AppKit moves the knob to each one's place too. Past the window's edge that place can be wrong,
  /// in an event for the slider's own window as in one for the window under the pointer. The knob jumped to the
  /// slider's start and back at the next movement, and could be let go there (1.8.2, macOS 27.2: 472 jumps in 25 drags
  /// recorded, each at a pressure event). A drag's own events carry every movement.
  final class Cell: NSSliderCell {
    /// The event being tracked. A test's own, as AppKit has no way to make a pressure event current.
    var event: () -> NSEvent? = { NSApp.currentEvent }

    // VoiceOver works with a slider's cell, never the slider. A cell's own move is a tenth of the range, which over ten
    // steps rounded back to where it was.
    override func accessibilityPerformIncrement() -> Bool { step(by: 1) }
    override func accessibilityPerformDecrement() -> Bool { step(by: -1) }

    private func step(by steps: Int) -> Bool {
      guard isEnabled, let slider = controlView as? Control else { return false }
      slider.step(by: steps)
      return true
    }

    /// Where the knob's middle is at its first and last steps, while a press off the knob is tracked.
    private var ends: ClosedRange<CGFloat>?

    /// A press off the knob goes to the step nearest it. AppKit glides the knob there for a moment, on past a quick
    /// click's end, so pressed between steps the knob came to rest up to half a step off its value (1.8.1). With tick
    /// marks, in macOS 26's look, AppKit goes to a step by itself.
    override func startTracking(at startPoint: NSPoint, in controlView: NSView) -> Bool {
      ends = numberOfTickMarks == 0 && !knobRect(flipped: controlView.isFlipped).contains(startPoint)
        ? knobEnds(in: controlView) : nil
      return super.startTracking(at: onStep(startPoint), in: controlView)
    }

    override func continueTracking(last lastPoint: NSPoint, current currentPoint: NSPoint, in controlView: NSView) -> Bool {
      if event()?.type == .pressure { return true }
      return super.continueTracking(last: onStep(lastPoint), current: onStep(currentPoint), in: controlView)
    }

    private func knobEnds(in view: NSView) -> ClosedRange<CGFloat>? {
      let value = doubleValue
      defer { doubleValue = value }
      doubleValue = minValue
      let first = knobRect(flipped: view.isFlipped).midX
      doubleValue = maxValue
      let last = knobRect(flipped: view.isFlipped).midX
      return first < last ? first...last : nil
    }

    private func onStep(_ point: NSPoint) -> NSPoint {
      guard let ends else { return point }
      return NSPoint(x: Self.step(nearest: point.x, ends: ends, steps: Int(maxValue - minValue)), y: point.y)
    }

    /// The place of the step nearest `x`, of `steps` from one end to the other.
    static func step(nearest x: CGFloat, ends: ClosedRange<CGFloat>, steps: Int) -> CGFloat {
      let length = ends.upperBound - ends.lowerBound
      guard steps > 0, length > 0 else { return x }
      let part = min(max((x - ends.lowerBound) / length, 0), 1)
      return ends.lowerBound + length * (part * CGFloat(steps)).rounded() / CGFloat(steps)
    }
  }
}

/// Words that go with a control, dimmed as it is while it's disabled, as Settings dims a row's label: a slider's
/// value and its title. SwiftUI leaves words at full strength in a disabled group, so a disabled slider at Full read as
/// one turned on.
struct DimmedWhenDisabled: ViewModifier {
  @Environment(\.isEnabled) private var enabled

  func body(content: Content) -> some View { content.opacity(enabled ? 1 : Double(Look.dimmed) + 0.15) }
}
