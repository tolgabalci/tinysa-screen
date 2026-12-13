import SwiftUI

/// How the side list is drawn in each of the app's looks. The list itself is one (`PeakListView`): its parts, their
/// order, their words and what they do. Here is what differs: colours, weights, sizes and where the pictures come
/// from. A new part of the list reads what it needs from `SideListLook.current`, and a value that should differ gets a
/// field here with one value for each look.
@MainActor
struct SideListLook {
  /// The look the app has.
  static var current: SideListLook { ToolbarLook.glass ? glass : lighterWindow ? ownLighter : own }

  /// The app's own look in its lighter form (`Frost.lighter`), as the list's model has it (`PeakList.lighterWindow`).
  static var lighterWindow = false

  // MARK: Words

  /// Words, and words that say less.
  var text: Color
  var secondary: Color
  var titleWeight: Font.Weight
  /// The column heads' weight, and the ink of one the list isn't sorted by.
  var headWeight: Font.Weight
  var headInk: Color
  /// The rows' words at medium weight, or regular.
  var rowsMedium = false
  /// A row's words: highlighted by a drag, lit for the moment after a copy, or showing a peak still held.
  var rowInk: (_ highlighted: Bool, _ flashing: Bool, _ held: Bool) -> Color

  // MARK: The header

  /// The Paused tag: its words' weight and colour, its fill, the room inside it and its corner.
  var pausedWeight: Font.Weight
  var pausedInk: Color
  var pausedFill: Color
  var pausedPadding: (across: CGFloat, upDown: CGFloat)
  var pausedCorner: CGFloat
  /// The room between two of the header's controls, and before Save.
  var controlSpacing: CGFloat
  var beforeSave: CGFloat
  /// The controls reach out past the header's margins by their own padding, so their words line up with the title's
  /// and the rows': where they have no fill at rest.
  var controlsHang: Bool

  // MARK: The header's controls

  /// Their height at Small, the room either side of their words, their corner at a scale, their fill and their font.
  var controlHeight: CGFloat
  var controlPadding: CGFloat
  var controlCorner: (_ scale: CGFloat) -> CGFloat
  var controlFill: (_ pressed: Bool, _ hovering: Bool) -> Color
  var controlFont: (_ scale: CGFloat) -> Font
  /// Pause's width at Small.
  var pauseWidth: CGFloat
  /// A pop-up's chevron, where it isn't in the control's own ink.
  var chevronInk: Color?

  // MARK: The column heads and the rows

  var headCorner: CGFloat
  var headFill: (_ pressed: Bool, _ hovering: Bool) -> Color
  /// A row's fill: highlighted, lit for the moment after a copy, or under the pointer.
  var rowFill: (_ highlighted: Bool, _ flashing: Bool, _ hovered: Bool) -> Color
  /// The rows' fill a little in from the list's edges with round corners, or from edge to edge and square (0).
  /// How strong a row's words are while its signal is seen without a label on the screen, of the full ink.
  var unlabelledInk: Double = 0.8
  var rowInset: CGFloat
  var rowCorner: CGFloat

  // MARK: Pictures

  /// The system's symbols, or the app's own line icons (`LineIcon`).
  var systemSymbols: Bool

  /// The app's own look (`Look`): its greys and inks, no fill on a control at rest, line icons, the accent for a
  /// highlighted row.
  static let own = SideListLook(
    text: Color(nsColor: Look.text), secondary: Color(nsColor: Look.secondary), titleWeight: .semibold,
    headWeight: .medium, headInk: Color(nsColor: Look.secondary),
    rowInk: { highlighted, flashing, held in
      highlighted && !flashing
        ? (held ? Color(nsColor: Look.onSelection) : Color(nsColor: Look.onSelection).opacity(goneOnAccent))
        : Color(nsColor: held ? Look.text : Look.secondary)
    },
    pausedWeight: .medium, pausedInk: Color(nsColor: Look.warning),
    pausedFill: Color(nsColor: Look.warning).opacity(0.16), pausedPadding: (6, 2), pausedCorner: 5,
    controlSpacing: 2, beforeSave: 4, controlsHang: true,
    controlHeight: 24, controlPadding: 7, controlCorner: { 6 * $0 },
    controlFill: { pressed, hovering in Color(nsColor: pressed ? Look.pressed : hovering ? Look.hover : .clear) },
    controlFont: { .system(size: 12 * $0) }, pauseWidth: 24, chevronInk: Color(nsColor: Look.secondary),
    headCorner: 5,
    headFill: { pressed, hovering in Color(nsColor: pressed ? Look.pressed : hovering ? Look.hover : .clear) },
    rowFill: { highlighted, flashing, hovered in
      Color(nsColor: flashing ? Look.pressed : highlighted ? Look.selectionFill() : hovered ? Look.hover : .clear)
    },
    rowInset: 4, rowCorner: 6, systemSymbols: false)

  /// The app's own look in the light appearance, where the sheet under the list is lighter and shows more of what's
  /// behind the window: the same list with stronger ink. A row's words are at medium weight, white for a peak still
  /// held and white at 65% for one that's gone (`goneRowInk`), and the column heads white at 85%. The rest is `own`.
  static let ownLighter: SideListLook = {
    var look = own
    look.rowInk = { highlighted, flashing, held in
      highlighted && !flashing
        ? (held ? Color(nsColor: Look.onSelection) : Color(nsColor: Look.onSelection).opacity(goneOnAccent))
        : held ? .white : Color.white.opacity(goneRowInk)
    }
    look.rowsMedium = true
    look.headInk = Color.white.opacity(0.85)
    return look
  }()

  /// How much of white the words of a row whose peak is gone are in `ownLighter`: plainly dimmer than a held row's,
  /// and still 3 to 1 against the sheet's 55% wash over the lightest material (3.0 over white itself).
  nonisolated static let goneRowInk = 0.65
  /// How much of its ink a highlighted row whose peak is gone keeps: dimmer than a held one's on the highlight too,
  /// so a gone row looks gone whether it's highlighted or not (1.8.0: highlighted, it looked held).
  nonisolated static let goneOnAccent = 0.6

  /// macOS 26's look: the system's colours, weights and symbols. The controls are capsules, as its buttons and
  /// pop-ups are, with a fill at rest too and no glass: the list is on the window's glass, and glass belongs to what
  /// floats over content. A highlighted row has the system's selection colour from edge to edge.
  static let glass = SideListLook(
    text: .primary, secondary: .secondary, titleWeight: .bold, headWeight: .semibold, headInk: .secondary,
    rowInk: { highlighted, flashing, held in
      highlighted || flashing ? (held ? .white : Color.white.opacity(goneOnAccent)) : held ? .primary : .secondary
    },
    pausedWeight: .semibold, pausedInk: .black, pausedFill: .orange, pausedPadding: (5, 1),
    pausedCorner: 9, controlSpacing: 6, beforeSave: 6, controlsHang: false,
    controlHeight: 22, controlPadding: 9, controlCorner: { 22 * $0 / 2 },
    controlFill: { pressed, hovering in Color.primary.opacity(pressed ? 0.26 : hovering ? 0.19 : 0.12) },
    controlFont: { .system(size: 11 * $0, weight: .medium) }, pauseWidth: 26, chevronInk: nil,
    headCorner: 4,
    headFill: { pressed, hovering in Color.primary.opacity(pressed ? 0.16 : hovering ? 0.08 : 0) },
    rowFill: { highlighted, flashing, hovered in
      flashing
        ? Color(nsColor: ThemeColor.selection).opacity(0.55)
        : highlighted
          ? Color(nsColor: ThemeColor.selection) : hovered ? Color(nsColor: ThemeColor.color).opacity(0.25) : .clear
    },
    rowInset: 0, rowCorner: 0, systemSymbols: true)
}

/// A picture in the side list: the system's symbol in macOS 26's look, at a font's size and weight, or the app's own
/// line icon in its own look, at its size and stroke.
struct ListIcon: View {
  var symbol: String
  var points: CGFloat
  var weight: Font.Weight
  var line: LineIcon
  var lineSize: CGFloat
  var stroke = Look.stroke

  var body: some View {
    if SideListLook.current.systemSymbols {
      Image(systemName: symbol).font(.system(size: points, weight: weight))
    } else {
      Image(line, size: lineSize, weight: stroke)
    }
  }
}
