import CoreGraphics
import XCTest

@testable import TinySAKit

/// Room for the labels above the analyzer's picture, in the app's own drawing (`LabelRoom`): the window's empty space
/// first, as it is; then the picture slid down into the room below it, unscaled; then scaled down a step at a time.
/// More at once, less only once a step's room has gone unused a while.
final class LabelRoomTests: XCTestCase {
  let picture = CGSize(width: 480, height: 320)

  func testThePictureStaysAsItFitsWhereTheRoomAboveItIsEnough() {
    // 260 points spare, 130 above it centred: 30 of the screen's pixels at 2 points each want 60.
    let (rect, scale) = LabelRoom.place(picture, in: CGSize(width: 960, height: 900), wanted: 30)
    XCTAssertEqual(scale, 2)
    XCTAssertEqual(rect, CGRect(x: 0, y: 130, width: 960, height: 640))
    XCTAssertEqual(LabelRoom.place(picture, in: CGSize(width: 960, height: 900), wanted: 0).rect, rect)
  }

  func testThePictureSlidesDownUnscaledIntoTheRoomBelowIt() {
    // 80 points spare, 40 above it centred: 60 wanted, the picture slid down 20, its size as it was.
    let (rect, scale) = LabelRoom.place(picture, in: CGSize(width: 960, height: 720), wanted: 30)
    XCTAssertEqual(scale, 2)
    XCTAssertEqual(rect, CGRect(x: 0, y: 20, width: 960, height: 640))
    XCTAssertEqual(LabelRoom.above(picture, in: CGSize(width: 960, height: 720), wanted: 30), 30, accuracy: 0.001)
  }

  func testThePictureShrinksForMoreRoomThanTheWindowHas() {
    let area = CGSize(width: 960, height: 640)
    let (rect, scale) = LabelRoom.place(picture, in: area, wanted: 60)
    XCTAssertEqual(scale, 640.0 / 380, accuracy: 0.0001)
    XCTAssertEqual(rect.minY, 0, "at the bottom")
    XCTAssertEqual(rect.midX, 480, accuracy: 0.001, "centred across")
    XCTAssertEqual(LabelRoom.above(picture, in: area, wanted: 60), 60, accuracy: 0.001)
  }

  func testTheRoomGrowsInOneMoveAndGoesBackInOneOnceUnused() {
    var room = LabelRoom()
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let rooms: [CGFloat] = [5, 30, 60, 90]
    XCTAssertFalse(room.laidOut(more: 0, used: 0, rooms: rooms, at: t0), "none asked, none wanted")
    XCTAssertTrue(room.laidOut(more: 3, used: 0, rooms: rooms, at: t0), "straight to the step wanted")
    XCTAssertEqual(room.level, LabelRoom.steps)
    XCTAssertFalse(room.laidOut(more: 1, used: 80, rooms: rooms, at: t0), "three steps at most")
    // The labels use no more than the first step gives, then the second's for a moment: back to the second in one move
    // once the rest has gone unused for `unusedFor`.
    XCTAssertFalse(room.laidOut(more: 0, used: 20, rooms: rooms, at: t0.addingTimeInterval(1)))
    XCTAssertFalse(room.laidOut(more: 0, used: 50, rooms: rooms, at: t0.addingTimeInterval(20)))
    XCTAssertFalse(room.laidOut(more: 0, used: 20, rooms: rooms, at: t0.addingTimeInterval(40)))
    // All of it used meanwhile: the wait starts over.
    XCTAssertFalse(room.laidOut(more: 0, used: 85, rooms: rooms, at: t0.addingTimeInterval(45)))
    XCTAssertFalse(room.laidOut(more: 0, used: 20, rooms: rooms, at: t0.addingTimeInterval(46)))
    XCTAssertFalse(room.laidOut(more: 0, used: 20, rooms: rooms, at: t0.addingTimeInterval(100)))
    XCTAssertTrue(room.laidOut(more: 0, used: 20, rooms: rooms, at: t0.addingTimeInterval(106.5)))
    XCTAssertEqual(room.level, 1, "the smallest step still in use, in one move")
    room.reset()
    XCTAssertEqual(room.level, 0)
  }

  func testTheSmallestStepThatSparesTheMost() {
    let now = LabelRoom.Need(below: 3)
    XCTAssertEqual(LabelRoom.stepsWanted(now, [LabelRoom.Need(below: 2), LabelRoom.Need(), LabelRoom.Need()]), 2)
    XCTAssertEqual(LabelRoom.stepsWanted(now, [LabelRoom.Need(), LabelRoom.Need(), LabelRoom.Need()]), 1, "never more")
    XCTAssertEqual(LabelRoom.stepsWanted(now, [nil, LabelRoom.Need(below: 1)]), 2, "a step of no use is skipped")
    XCTAssertEqual(LabelRoom.stepsWanted(now, [now, now]), 0, "none for room that spares nothing")
  }

  func testTheThirdStepThatScalesThePictureIsOnlyForALabelDrawnSmaller() {
    let now = LabelRoom.Need(below: 3)
    // From no room: the third step is the last of the three, and only where reaching it scales the picture.
    let last = LabelRoom.lastResort(level: 0, scales: true)
    XCTAssertEqual(last, 2)
    XCTAssertNil(LabelRoom.lastResort(level: 0, scales: false), "its room free, it's as any other step")
    XCTAssertNil(LabelRoom.lastResort(level: 3, scales: true), "the room already made")
    XCTAssertEqual(LabelRoom.lastResort(level: 2, scales: true), 0)
    let below = [LabelRoom.Need(below: 3), LabelRoom.Need(below: 2), LabelRoom.Need()]
    XCTAssertEqual(LabelRoom.stepsWanted(now, below), 3, "without the rule, the third step for labels below")
    XCTAssertEqual(LabelRoom.stepsWanted(now, below, lastResort: last), 2, "labels below are no reason for it")
    let smaller = LabelRoom.Need(smaller: 1, below: 1)
    XCTAssertEqual(
      LabelRoom.stepsWanted(smaller, [smaller, smaller, LabelRoom.Need(below: 1)], lastResort: last), 3,
      "a label spared being drawn smaller is")
    let more = LabelRoom.Need(smaller: 1, below: 2)
    XCTAssertEqual(
      LabelRoom.stepsWanted(more, [more, LabelRoom.Need(smaller: 1, below: 1), LabelRoom.Need(smaller: 1)], lastResort: last),
      2, "not where it spares no more of them than the second")
  }

  func testALayoutWantsRoomWhereItWouldSpareALabelBelowItsPeak() {
    // A peak at the graph's top: its label below it, over the line, without room; right above it with room.
    let top = CGPoint(x: 100, y: 10)
    let size = CGSize(width: 40, height: 20)
    let trace: [CGPoint?] = (60...140).map { CGPoint(x: CGFloat($0), y: $0 == 100 ? 10 : 30) }
    let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
    let below = PeakLabels.Place(
      rect: CGRect(x: 80, y: 40, width: size.width, height: size.height), arrowStart: CGPoint(x: 100, y: 40))
    let above = PeakLabels.Place(rect: CGRect(x: 80, y: -14, width: size.width, height: size.height))
    let now = LabelRoom.need([(below, .full)], tops: [top], whole: .full, gap: 4, trace: trace, within: bounds)
    let more = LabelRoom.need([(above, .full)], tops: [top], whole: .full, gap: 4, trace: trace, within: bounds)
    XCTAssertEqual(now, LabelRoom.Need(below: 1))
    XCTAssertEqual(more, LabelRoom.Need())
    XCTAssertTrue(LabelRoom.wants(now, more))
    XCTAssertFalse(LabelRoom.wants(more, more), "none for room that spares nothing")
    let smaller = LabelRoom.need([(above, .unit)], tops: [top], whole: .full, gap: 4, trace: trace, within: bounds)
    XCTAssertEqual(smaller.smaller, 1)
    // On the line across its width, and grazing it.
    let on = PeakLabels.Place(rect: CGRect(x: 80, y: 20, width: size.width, height: size.height))
    XCTAssertEqual(LabelRoom.need([(on, .full)], tops: [top], whole: .full, gap: 4, trace: trace, within: bounds).overLine, 1)
    let grazing = PeakLabels.Place(rect: CGRect(x: 136, y: 20, width: size.width, height: size.height))
    XCTAssertEqual(LabelRoom.need([(grazing, .full)], tops: [top], whole: .full, gap: 4, trace: trace, within: bounds).overLine, 0)
  }
}
