import Foundation

/// What becomes of a click on the picture: typed on the tinySA as a touch and a release, or kept from it, with what
/// the window says then.
///
/// While the tinySA shows its touch calibration screen, nothing is typed. The firmware stores the next release there
/// as a calibration point, and a touch typed over USB carries the screen's own coordinates, so a click would save a
/// wrong calibration. A press is refused with a note. A release whose press went out before the screen came up (a
/// long press on CONFIG › TOUCH CAL) is kept back until the screen is gone, when it no longer counts as a point.
struct ClickGate: Equatable {
  /// What to do with a press or a release.
  enum Verdict: Equatable {
    /// Typed on the tinySA.
    case send
    /// Not typed, and the window says why.
    case refuse(String)
    /// Not typed, and nothing to say (the release of a press that was refused).
    case drop
  }

  static let calibratingNote =
    "Clicks aren't sent while the tinySA calibrates its touch screen. Touch the marks on the tinySA itself."

  /// The latest picture shows the tinySA's touch calibration screen.
  private(set) var calibrating = false
  /// The press under way was refused: its release isn't typed either.
  private var refused = false
  /// A release kept back while the calibration screen shows.
  private(set) var keptBack: Point?

  struct Point: Equatable {
    var x: Int
    var y: Int
  }

  mutating func press() -> Verdict {
    refused = calibrating
    return calibrating ? .refuse(Self.calibratingNote) : .send
  }

  mutating func release(x: Int, y: Int) -> Verdict {
    if refused {
      refused = false
      return .drop
    }
    guard calibrating else { return .send }
    keptBack = Point(x: x, y: y)
    return .refuse(Self.calibratingNote)
  }

  /// A new picture: whether it shows the calibration screen. Returns a release kept back to type now, once it's gone.
  mutating func picture(calibrating now: Bool) -> Point? {
    calibrating = now
    guard !now, let late = keptBack else { return nil }
    keptBack = nil
    return late
  }

  /// Said as Send Clicks to the tinySA is turned on or off: from its menu item, its shortcut or Settings.
  static func turned(on: Bool, shortcut: String) -> String {
    on ? "Send Clicks to the tinySA is on." : "Send Clicks to the tinySA is off. Press \(shortcut) to turn it on."
  }

  /// Why a click on the picture can't reach the tinySA, to say in the window. Nil when a note over the picture says
  /// it already, or the click could go.
  static func untappable(clicksOn: Bool, controllable: Bool, noteShown: Bool, feeder: String?, shortcut: String) -> String? {
    guard !noteShown else { return nil }
    if !clicksOn {
      // Said only where turning clicks on would help.
      return controllable ? turned(on: false, shortcut: shortcut) : nil
    }
    guard !controllable, let feeder else { return nil }
    return "\(feeder) is using the tinySA and doesn't pass clicks on."
  }
}
