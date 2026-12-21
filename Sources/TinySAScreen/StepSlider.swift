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
    slider.setAccessibilityLabel(label)
    slider.setAccessibilityValueDescription(spoken(value))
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
      slider.setAccessibilityValueDescription(owner.spoken(level))
    }

    func editing(_ taken: Bool) { owner.editing(taken) }
  }

  /// The slider itself: a step a press of an arrow key and a step for VoiceOver's increment and decrement, whatever
  /// its width, and Home and End to its ends.
  final class Control: NSSlider {
    weak var coordinator: Coordinator?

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

    override func accessibilityPerformIncrement() -> Bool {
      step(by: 1)
      return true
    }

    override func accessibilityPerformDecrement() -> Bool {
      step(by: -1)
      return true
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

/// Words that go with a control, dimmed as it is while it's disabled, as Settings dims a row's label: a slider's
/// value and its title. SwiftUI leaves words at full strength in a disabled group, so a disabled slider at Full read as
/// one turned on.
struct DimmedWhenDisabled: ViewModifier {
  @Environment(\.isEnabled) private var enabled

  func body(content: Content) -> some View { content.opacity(enabled ? 1 : Double(Look.dimmed) + 0.15) }
}
