import AppKit
import XCTest

@testable import TinySAScreen

/// The toolbar is said once (`ToolbarPlan`), and each look's items come from it.
@MainActor
final class ToolbarPlanTests: XCTestCase {
  private typealias ID = NSToolbarItem.Identifier

  func testEveryButtonIsThereOnceInItsOrder() {
    XCTAssertEqual(
      ToolbarPlan.members.map(\.id),
      [
        .pointer, .pen, .reset, .maxDecay, .waterfall, .traces, .peaks, .peakSounds, .clearPeaks, .band, .replay, .record,
        .lastGIF, .sideList,
      ])
    XCTAssertEqual(Set(ToolbarPlan.members.map(\.id)).count, ToolbarPlan.members.count)
    XCTAssertEqual(ToolbarPlan.members.filter(\.optional).map(\.id), [.clearPeaks, .lastGIF])
    // A section starts with a button that's always there, so the room before a section never comes and goes.
    for section in ToolbarPlan.sections { XCTAssertEqual(section.members.first?.optional, false) }
  }

  /// The app's own look: a button an item, 8 points between sections, 2 between a section's buttons (Pointer and Pen
  /// touch), 4 before the window's edge. Clear Peaks and the link come with the room before them.
  func testTheAppsOwnLooksItems() {
    func gap(_ id: ID) -> ID { ToolbarPlan.gap(before: id) }
    XCTAssertEqual(
      ToolbarPlan.items(glass: false),
      [
        .flexibleSpace, .pointer, .pen, gap(.reset), .reset, gap(.maxDecay), .maxDecay, gap(.waterfall), .waterfall,
        gap(.traces), .traces, gap(.peaks), .peaks, gap(.peakSounds), .peakSounds, gap(.band), .band, gap(.replay), .replay, gap(.record), .record,
        gap(.sideList), .sideList, ToolbarPlan.edgeGap,
      ])
    let all = ToolbarPlan.items(glass: false, showing: [.clearPeaks, .lastGIF])
    XCTAssertEqual(all.filter { !ToolbarPlan.isGap($0) }, [.flexibleSpace] + ToolbarPlan.members.map(\.id))
    XCTAssertEqual(all.firstIndex(of: gap(.clearPeaks)), all.firstIndex(of: .clearPeaks).map { $0 - 1 })
    XCTAssertEqual(all.firstIndex(of: gap(.lastGIF)), all.firstIndex(of: .lastGIF).map { $0 - 1 })
    XCTAssertFalse(all.contains(gap(.pen)), "Pointer and Pen touch")
    for id in all { XCTAssertTrue(ToolbarPlan.allowed.contains(id), id.rawValue) }

    XCTAssertEqual(ToolbarPlan.gapWidth(gap(.reset), narrow: false), 8, "between two sections")
    XCTAssertEqual(ToolbarPlan.gapWidth(gap(.traces), narrow: false), 8)
    XCTAssertEqual(ToolbarPlan.gapWidth(gap(.peaks), narrow: false), 8)
    XCTAssertEqual(ToolbarPlan.gapWidth(gap(.sideList), narrow: false), 8)
    XCTAssertEqual(ToolbarPlan.gapWidth(gap(.maxDecay), narrow: false), 2, "within a section")
    XCTAssertEqual(ToolbarPlan.gapWidth(gap(.clearPeaks), narrow: false), 2)
    XCTAssertEqual(ToolbarPlan.gapWidth(gap(.peakSounds), narrow: false), 2, "the speaker in Peaks' section")
    XCTAssertEqual(ToolbarPlan.gapWidth(gap(.lastGIF), narrow: false), 2)
    XCTAssertEqual(ToolbarPlan.gapWidth(ToolbarPlan.edgeGap, narrow: false), 4)
    for gap in ToolbarPlan.gaps {
      XCTAssertTrue(ToolbarPlan.isGap(gap))
      XCTAssertEqual(ToolbarPlan.gapWidth(gap, narrow: true), 1, "1 point everywhere in the narrowest title bars")
    }
    XCTAssertFalse(ToolbarPlan.isGap(.peaks))
  }

  /// macOS 26's look: a platter an item, named by its first button. Clear Peaks is a segment of Peaks' platter, so no
  /// item of its own, and Last recording a segment of Replay and Record's platter.
  func testLiquidGlasssItems() {
    XCTAssertEqual(
      ToolbarPlan.items(glass: true),
      [.flexibleSpace, .pointer, .reset, .maxDecay, .traces, .peaks, .band, .replay, .sideList])
    XCTAssertEqual(ToolbarPlan.items(glass: true, showing: [.clearPeaks]), ToolbarPlan.items(glass: true))
    XCTAssertEqual(
      ToolbarPlan.items(glass: true, showing: [.clearPeaks, .lastGIF]), ToolbarPlan.items(glass: true),
      "Last recording is a segment of Replay and Record's platter, not an item")
    XCTAssertEqual(ToolbarPlan.platter(named: .pointer)?.map(\.id), [.pointer, .pen])
    XCTAssertEqual(ToolbarPlan.platter(named: .reset)?.map(\.id), [.reset], "Reset acts: apart from what holds a state")
    XCTAssertEqual(ToolbarPlan.platter(named: .maxDecay)?.map(\.id), [.maxDecay, .waterfall])
    XCTAssertEqual(ToolbarPlan.platter(named: .peaks)?.map(\.id), [.peaks, .peakSounds, .clearPeaks])
    XCTAssertNil(ToolbarPlan.platter(named: .peakSounds), "a segment of Peaks' platter")
    XCTAssertNil(ToolbarPlan.platter(named: .pen), "not a platter's first button")
    XCTAssertNil(ToolbarPlan.platter(named: .lastGIF), "not a platter's first button")
    XCTAssertEqual(ToolbarPlan.platter(named: .replay)?.map(\.id), [.replay, .record, .lastGIF])
    let names: [ID: String] = [
      .pointer: "Pointer", .pen: "Pen", .peaks: "Peaks", .peakSounds: "Peak Sounds", .clearPeaks: "Clear Peaks",
      .replay: "Replay", .record: "Record",
    ]
    func name(_ id: ID) -> String { ToolbarPlan.name(of: ToolbarPlan.platter(named: id) ?? []) { names[$0] ?? "" } }
    XCTAssertEqual(name(.pointer), "Pointer and Pen")
    XCTAssertEqual(name(.peaks), "Peaks and Peak Sounds", "named for the buttons that are always there")
    XCTAssertEqual(name(.replay), "Replay and Record")
  }
}
