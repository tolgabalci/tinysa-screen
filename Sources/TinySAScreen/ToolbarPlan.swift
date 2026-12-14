import AppKit

/// The window's toolbar, said once for both looks: its buttons, their order, and how they're grouped. Each look only
/// draws it. In the app's own look every button is an item of its own, with room between them that tells the sections
/// apart. In macOS 26's look every platter is an item, its buttons the segments of one of the system's controls
/// (`GlassSegments`). How the buttons give way as the window narrows is `AppDelegate.ToolbarFit`'s, the same for both.
///
/// A new button is one `Member` here, its entry in `AppDelegate.toolbarEntry` (its name, its button, its menu item),
/// and a shorter form among `ToolbarFit`'s steps if it has words.
enum ToolbarPlan {
  /// One button's place in the toolbar.
  struct Member: Equatable {
    let id: NSToolbarItem.Identifier
    /// In the toolbar only while it has something to do: Clear Peaks while peaks are held, Last recording once
    /// there's a recording.
    var optional = false
  }

  /// Buttons that belong together. In the app's own look they're `apart` points from each other, and the sections
  /// 8 points apart. In macOS 26's look each of its platters is one glass platter: buttons that hold a state apart
  /// from those that act, as the Human Interface Guidelines ask of a segmented control.
  struct Section {
    let platters: [[Member]]
    var apart: CGFloat = 2

    var members: [Member] { platters.flatMap { $0 } }
  }

  static let sections: [Section] = [
    Section(platters: [[Member(id: .pointer), Member(id: .pen)]], apart: 0),
    Section(platters: [[Member(id: .reset)], [Member(id: .maxDecay), Member(id: .waterfall)]]),
    Section(platters: [[Member(id: .traces)]]),
    // Peak Sounds, a speaker alone, on Peaks' platter: the peaks' own section, as little room as a button takes.
    Section(platters: [[Member(id: .peaks), Member(id: .peakSounds), Member(id: .clearPeaks, optional: true)]]),
    Section(platters: [[Member(id: .band)]]),
    Section(platters: [[Member(id: .replay), Member(id: .record), Member(id: .lastGIF, optional: true)]]),
    Section(platters: [[Member(id: .sideList)]]),
  ]

  /// Every button, in order.
  static let members: [Member] = sections.flatMap(\.members)

  // MARK: The room between buttons, in the app's own look

  /// The room before a button: an item of nothing, as wide as `gapWidth` says.
  static func gap(before id: NSToolbarItem.Identifier) -> NSToolbarItem.Identifier {
    NSToolbarItem.Identifier("gap." + id.rawValue)
  }

  /// The room between the last button and the window's edge.
  static let edgeGap = NSToolbarItem.Identifier("gap.edge")

  static func isGap(_ id: NSToolbarItem.Identifier) -> Bool { id.rawValue.hasPrefix("gap.") }

  /// Every gap there can be.
  static let gaps: [NSToolbarItem.Identifier] = members.map { gap(before: $0.id) } + [edgeGap]

  /// A gap's width: 8 points between two sections, a section's own room between two of its buttons, 4 before the
  /// window's edge. 1 point everywhere in the narrowest title bars (`narrow`).
  static func gapWidth(_ gap: NSToolbarItem.Identifier, narrow: Bool) -> CGFloat {
    if narrow { return 1 }
    if gap == edgeGap { return 4 }
    for section in sections {
      guard let at = section.members.firstIndex(where: { self.gap(before: $0.id) == gap }) else { continue }
      return at == 0 ? 8 : section.apart
    }
    return 0
  }

  // MARK: The toolbar's items

  /// The toolbar's items in a look, in order, with those of the optional buttons in `showing`.
  ///
  /// The app's own look: every button an item, a gap before each but the first (none where a section's buttons
  /// touch), and one before the window's edge. macOS 26's look: every platter an item, named by its first button.
  /// The toolbar keeps its own room between them there.
  /// With the window's title in `showing`, its item first, at the toolbar's leading edge (`WindowTitleView`).
  static func items(glass: Bool, showing: Set<NSToolbarItem.Identifier> = []) -> [NSToolbarItem.Identifier] {
    var items: [NSToolbarItem.Identifier] = (showing.contains(.windowTitle) ? [.windowTitle] : []) + [.flexibleSpace]
    func shown(_ member: Member) -> Bool { !member.optional || showing.contains(member.id) }
    if glass {
      for platter in sections.flatMap(\.platters) {
        // A platter is there for its buttons that always are. One that's all optional comes and goes with them.
        guard let first = platter.first, platter.contains(where: shown) else { continue }
        items.append(first.id)
      }
      return items
    }
    var any = false
    for section in sections {
      var firstOfSection = true
      for member in section.members where shown(member) {
        if any, firstOfSection || section.apart > 0 { items.append(gap(before: member.id)) }
        items.append(member.id)
        any = true
        firstOfSection = false
      }
    }
    return items + [edgeGap]
  }

  /// Every item the toolbar may hold, in either look.
  static let allowed: [NSToolbarItem.Identifier] = [.windowTitle, .flexibleSpace] + members.map(\.id) + gaps

  /// In macOS 26's look, the buttons on the platter that `id` names (its first button's), or nil where `id` isn't a
  /// platter's: a gap, a button further along a platter.
  static func platter(named id: NSToolbarItem.Identifier) -> [Member]? {
    sections.flatMap(\.platters).first { $0.first?.id == id }
  }

  /// A platter's name, from the names of its buttons that are always there: "Pointer and Pen", "Peaks".
  static func name(of platter: [Member], names: (NSToolbarItem.Identifier) -> String) -> String {
    let always = platter.filter { !$0.optional }.map { names($0.id) }
    guard let last = always.last else { return platter.first.map { names($0.id) } ?? "" }
    return always.count == 1 ? last : always.dropLast().joined(separator: ", ") + " and " + last
  }
}
