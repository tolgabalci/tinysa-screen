import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// Two labels new in one picture both wash in the window for all of their wash, one of them a signal labelled earlier
/// that comes back on its row's old time, live and in a Replay at 20× (its wash shorter, `LabelWash.at(speed:)`), and
/// each box drawn with its wash. No window is shown: the overlay's layer is drawn into a layer of its own.
@MainActor
final class LabelWashWindowTests: XCTestCase {
  private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

  private func state(_ labels: [(number: Int, column: Int, time: TimeInterval)]) -> PeakHold.State {
    let graph = Graph(left: 30, right: 480, top: 0, bottom: 290, gridRows: Array(stride(from: 0, through: 290, by: 29)))
    let scale = GraphScale(level0: 10, perRow: -10.0 / 29, start: 902_000_000, stop: 928_000_000)
    var rows = [Int?](repeating: 250, count: 450)
    let peaks = labels.map { label -> PeakHold.Peak in
      for d in -6...6 { rows[label.column - 30 + d] = 200 + abs(d) * 8 }
      var peak = PeakHold.Peak(column: label.column, row: 200, time: start + label.time)
      peak.number = label.number
      peak.frequency = scale.frequency(column: label.column, of: graph)
      peak.level = scale.level(atRow: 200)
      return peak
    }
    var state = PeakHold.State(
      graph: graph, rows: rows, times: Array(repeating: start, count: 450), scale: scale, peaks: peaks, since: start,
      window: 60)
    state.peaks = peaks
    return state
  }

  func testTwoNewLabelsInOnePictureBothWashOneOfThemLabelledBefore() {
    for speed in [1.0, 20] {
      let parent = CALayer()
      parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
      let overlay = PeakOverlay()
      overlay.readouts = .labels
      parent.addSublayer(overlay.layer)
      // 915 MHz labelled, then its label gone to a stronger signal.
      overlay.noteLabels(
        state([(1, 100, -500), (2, 300, -600)]), continuing: false, speed: speed, at: start)
      overlay.noteLabels(state([(1, 100, -500), (2, 200, -10)]), speed: speed, at: start + 1)
      // Ten minutes on, in one picture: 915 MHz back on its row's time, and 916 MHz new, numbered as the hold does.
      let both = state([(1, 100, -500), (3, 300, -600), (2, 312, 590)])
      overlay.noteLabels(both, speed: speed, at: start + 600)
      let total = LabelWash.onScreen(speed: speed)
      XCTAssertEqual(overlay.washing, [3: total, 2: total], "at \(speed)×: both, for \(total) s")
      // The next picture, the labels renumbered: each keeps its own wash.
      let renumbered = state([(1, 100, -500), (2, 300, -600), (4, 312, 590)])
      overlay.noteLabels(renumbered, speed: speed, at: start + 601)
      XCTAssertEqual(overlay.washing, [2: total, 4: total], "at \(speed)×: renumbered")
      overlay.show(renumbered, in: parent.bounds, scale: 2, contentsScale: 2)
      var washed = 0
      func look(_ layer: CALayer) {
        if layer.name == "label background", layer.animation(forKey: "wash") != nil { washed += 1 }
        layer.sublayers?.forEach(look)
      }
      look(overlay.layer)
      XCTAssertEqual(washed, 2, "at \(speed)×: two boxes drawn washing")
    }
  }

  /// On the live screen with Peak sounds on, a new label waits for its sound to wash, then washes in the sound's shape;
  /// in Replay (as in recordings) every new label washes at once, as before.
  func testALabelWaitsForItsSoundLiveAndWashesAtOnceInReplay() {
    let overlay = PeakOverlay()
    overlay.noteLabels(state([(1, 100, -500)]), continuing: false, at: start)
    let live = overlay.noteLabels(state([(1, 100, -500), (2, 300, 5)]), at: start + 1, waits: true)
    XCTAssertEqual(live.entered.count, 1)
    XCTAssertEqual(overlay.washing, [:], "drawn plain, its wash waiting")
    // Waiting: drawn dim, its words and edge faint over its box.
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    overlay.readouts = .labels
    parent.addSublayer(overlay.layer)
    func faintWords() -> Int {
      var faint = 0
      func look(_ layer: CALayer) {
        if layer is CATextLayer, abs(CGFloat(layer.opacity) - PeakOverlay.waitingOpacity) < 0.01 { faint += 1 }
        layer.sublayers?.forEach(look)
      }
      look(overlay.layer)
      return faint
    }
    let shown = state([(1, 100, -500), (2, 300, 5)])
    overlay.show(shown, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertEqual(faintWords(), 1, "the new label's words faint till its sound")
    let ping = PeakOverlay.gifWash.following([1, 0.5, 0], step: 0.5)
    XCTAssertTrue(overlay.startWash(live.entered[0], ping))
    overlay.show(shown, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertEqual(faintWords(), 0, "full as its sound starts")
    XCTAssertEqual(overlay.washing, [2: 1.5], "with its sound, as long")
    let replay = PeakOverlay()
    replay.noteLabels(state([(1, 100, -500)]), continuing: false, speed: 20, at: start)
    replay.noteLabels(state([(1, 100, -500), (2, 300, 5)]), speed: 20, at: start + 1)
    XCTAssertEqual(replay.washing, [2: LabelWash.onScreen(speed: 20)], "at once")
  }

  /// A label leaving stays where it was and fades out whole, as Labels, Box and Numbers show it (a tag for each but
  /// Labels): at once with the sounds off (4 s), in Replay over its speed's time, or with its leave sound, waiting at
  /// full till then. One back is itself again.
  func testALabelLeavingFadesOut() {
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    for readouts in [PeakLook.Readouts.labels, .box, .numbers] {
      for (speed, waits) in [(1.0, false), (20, false), (1, true)] {
        let overlay = PeakOverlay()
        overlay.readouts = readouts
        parent.addSublayer(overlay.layer)
        let both = state([(1, 100, -500), (2, 300, -400)])
        overlay.noteLabels(both, continuing: false, speed: speed, at: start)
        overlay.show(both, in: parent.bounds, scale: 2, contentsScale: 2)
        let one = state([(1, 100, -500)])
        let changes = overlay.noteLabels(one, speed: speed, at: start + 1, leavesWait: waits)
        XCTAssertEqual(changes.left.count, 1)
        let id = changes.left[0].id
        if waits {
          XCTAssertEqual(overlay.leaving.count, 1)
          XCTAssertEqual(overlay.leaving[id] ?? 0, nil, "at full, waiting for its sound")
          XCTAssertTrue(overlay.startFade(id, PeakOverlay.gifWash.following([1, 0.5, 0], step: 0.5)))
          XCTAssertEqual(overlay.leaving[id] ?? 0, 1.5, "with its sound")
        } else {
          XCTAssertEqual(overlay.leaving[id] ?? 0, LabelWash.onScreen(speed: speed), "at \(speed)×")
        }
        overlay.show(one, in: parent.bounds, scale: 2, contentsScale: 2)
        // Each label's words, or each tag's number, the one leaving's beneath the other's.
        var words: [String] = []
        func look(_ layer: CALayer) {
          if let text = layer as? CATextLayer, let string = (text.string as? NSAttributedString)?.string {
            words.append(string)
          }
          layer.sublayers?.forEach(look)
        }
        look(overlay.layer)
        let drawn = readouts == .labels ? words.filter { $0.contains("MHz") } : words.filter { $0 == "1" || $0 == "2" }
        XCTAssertEqual(drawn.count, 2, "\(readouts): the one leaving drawn too")
        if readouts != .labels { XCTAssertEqual(drawn, ["2", "1"], "\(readouts): its tag beneath") }
        // Its piece of the held line, beneath the line drawn now: at full while waiting, fading with it.
        XCTAssertEqual(overlay.keptPeaks, 1, "\(readouts): its peak kept in the line")
        XCTAssertEqual(overlay.lineRowsDrawn[300 - 30], 200, "\(readouts): at its top")
        // Back within a sweep: itself again.
        overlay.noteLabels(both, speed: speed, at: start + 1.5, leavesWait: waits)
        XCTAssertTrue(overlay.leaving.isEmpty)
        overlay.show(both, in: parent.bounds, scale: 2, contentsScale: 2)
        XCTAssertEqual(overlay.keptPeaks, 0, "none kept")
        // Fading as another hold begins (another span): gone with its own.
        overlay.noteLabels(one, speed: speed, at: start + 2, leavesWait: waits)
        XCTAssertEqual(overlay.leaving.count, 1)
        var other = state([])
        other.since = start + 3
        overlay.noteLabels(other, speed: speed, at: start + 3, leavesWait: waits)
        XCTAssertTrue(overlay.leaving.isEmpty, "\(readouts): not over another span's graph")
        overlay.layer.removeFromSuperlayer()
      }
    }
  }

  /// The labels are laid out again only when what they go by changed: the same picture drawn again, or a label's wash
  /// begun with its sound, keeps the layout, and its words' layers.
  func testAWashOrTheSamePictureDoesntLayTheLabelsOutAgain() throws {
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    parent.addSublayer(overlay.layer)
    let one = state([(1, 100, -500)])
    overlay.noteLabels(one, continuing: false, at: start)
    let both = state([(1, 100, -500), (2, 300, -400)])
    let changes = overlay.noteLabels(both, at: start + 1, waits: true)
    overlay.show(both, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertEqual(overlay.layouts, 1)
    func words() -> [CATextLayer] {
      var found: [CATextLayer] = []
      func look(_ layer: CALayer) {
        if let text = layer as? CATextLayer { found.append(text) }
        layer.sublayers?.forEach(look)
      }
      look(overlay.layer)
      return found
    }
    let first = words()
    overlay.show(both, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertTrue(overlay.startWash(try XCTUnwrap(changes.entered.first), PeakOverlay.gifWash))
    overlay.show(both, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertEqual(overlay.layouts, 1, "laid out once")
    XCTAssertEqual(words().map(ObjectIdentifier.init), first.map(ObjectIdentifier.init), "the same words' layers")
    // Another peak: laid out again.
    overlay.show(state([(1, 100, -500), (2, 300, -400), (3, 200, -300)]), in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertEqual(overlay.layouts, 2)
  }

  /// A burst at the graph's top: its label stays inside the picture, beside or below its peak, never above the
  /// picture, where the overlay's layer runs on under the toolbar (as in Liquid Glass). The window changing size while
  /// it leaves, the label leaving stays where it was in the picture, inside it, never where the picture used to be.
  func testALabelStaysInThePictureAsTheWindowChangesSize() throws {
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 700)
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    parent.addSublayer(overlay.layer)
    func atTop(_ state: PeakHold.State) -> PeakHold.State {
      var state = state
      for k in state.peaks.indices {
        let column = state.peaks[k].column
        for d in -6...6 { state.rows[column - 30 + d] = 4 + abs(d) * 8 }
        state.peaks[k].row = 4
        state.peaks[k].level = state.scale?.level(atRow: 4)
      }
      return state
    }
    let both = atTop(state([(1, 100, -500), (2, 300, -400)]))
    // Words, in the overlay's layer, of every label drawn, the ones leaving too.
    func words() -> [CGRect] {
      var found: [CGRect] = []
      func look(_ layer: CALayer) {
        if let text = layer as? CATextLayer, ((text.string as? NSAttributedString)?.string ?? "").contains("MHz") {
          found.append(text.convert(text.bounds, to: overlay.layer))
        }
        layer.sublayers?.forEach(look)
      }
      look(overlay.layer)
      return found
    }
    let before = CGRect(x: 0, y: 0, width: 960, height: 580)
    overlay.noteLabels(both, continuing: false, at: start)
    overlay.show(both, in: before, scale: 2, contentsScale: 2)
    XCTAssertEqual(words().count, 2)
    // Labels of peaks at the graph's top go in the room above the picture the view gives (`LabelRoom`), never past
    // the view's edge, where they'd be cut off.
    func room(_ picture: CGRect) -> CGRect {
      CGRect(x: picture.minX, y: picture.minY, width: picture.width, height: parent.bounds.maxY - picture.minY)
    }
    for r in words() {
      XCTAssertTrue(room(before).insetBy(dx: -1, dy: -1).contains(r), "\(r) inside \(before) and the room above it")
      XCTAssertTrue(parent.bounds.contains(r), "\(r) inside the view \(parent.bounds)")
    }
    // Peak 2's label leaves, waiting for its sound, and the window changes size: the picture smaller, lower and
    // further in.
    let one = atTop(state([(1, 100, -500)]))
    XCTAssertEqual(overlay.noteLabels(one, at: start + 1, leavesWait: true).left.count, 1)
    let after = CGRect(x: 50, y: 10, width: 720, height: 435)
    overlay.show(one, in: after, scale: 1.5, contentsScale: 2)
    let drawn = words()
    XCTAssertEqual(drawn.count, 2, "the one leaving drawn too")
    for r in drawn {
      XCTAssertTrue(room(after).insetBy(dx: -1, dy: -1).contains(r), "\(r) inside \(after) and the room above it")
      XCTAssertTrue(parent.bounds.contains(r), "\(r) inside the view \(parent.bounds)")
    }
    XCTAssertEqual(overlay.keptPeaks, 1, "its peak kept in the line")
  }

  /// With the picture filling the view, no room above it: the labels of peaks at the graph's top stay inside the
  /// picture, never cut off at the view's edge.
  func testLabelsStayInTheViewWithNoRoomAboveThePicture() throws {
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 580)
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    parent.addSublayer(overlay.layer)
    var top = state([(1, 100, -500), (2, 300, -400)])
    for k in top.peaks.indices {
      let column = top.peaks[k].column
      for d in -6...6 { top.rows[column - 30 + d] = 4 + abs(d) * 8 }
      top.peaks[k].row = 4
      top.peaks[k].level = top.scale?.level(atRow: 4)
    }
    overlay.noteLabels(top, continuing: false, at: start)
    overlay.show(top, in: parent.bounds, scale: 2, contentsScale: 2)
    var found: [CGRect] = []
    func look(_ layer: CALayer) {
      if let text = layer as? CATextLayer, ((text.string as? NSAttributedString)?.string ?? "").contains("MHz") {
        found.append(text.convert(text.bounds, to: overlay.layer))
      }
      layer.sublayers?.forEach(look)
    }
    look(overlay.layer)
    XCTAssertEqual(found.count, 2)
    for r in found { XCTAssertTrue(parent.bounds.insetBy(dx: -0.5, dy: -0.5).contains(r), "\(r) inside \(parent.bounds)") }
  }

  /// A label leaving in the room above the picture as the window loses that room: shifted in only as far as it must
  /// be, it stays inside the view for its whole fade, never cut off at the window's edge.
  func testALabelLeavingStaysInTheViewAsTheRoomAboveGoes() throws {
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 700)
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    parent.addSublayer(overlay.layer)
    func atTop(_ state: PeakHold.State) -> PeakHold.State {
      var state = state
      for k in state.peaks.indices {
        let column = state.peaks[k].column
        for d in -6...6 { state.rows[column - 30 + d] = 4 + abs(d) * 8 }
        state.peaks[k].row = 4
        state.peaks[k].level = state.scale?.level(atRow: 4)
      }
      return state
    }
    func words() -> [CGRect] {
      var found: [CGRect] = []
      func look(_ layer: CALayer) {
        if let text = layer as? CATextLayer, ((text.string as? NSAttributedString)?.string ?? "").contains("MHz") {
          found.append(text.convert(text.bounds, to: overlay.layer))
        }
        layer.sublayers?.forEach(look)
      }
      look(overlay.layer)
      return found
    }
    let picture = CGRect(x: 0, y: 0, width: 960, height: 580)
    let both = atTop(state([(1, 100, -500), (2, 300, -400)]))
    overlay.noteLabels(both, continuing: false, at: start)
    overlay.show(both, in: picture, scale: 2, contentsScale: 2)
    XCTAssertTrue(words().contains { $0.minY >= picture.maxY }, "a label in the room above the picture: \(words())")
    // Peak 2's label leaves, waiting for its sound, and the window loses most of the room above the picture.
    let one = atTop(state([(1, 100, -500)]))
    XCTAssertEqual(overlay.noteLabels(one, at: start + 1, leavesWait: true).left.count, 1)
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 600)
    overlay.show(one, in: picture, scale: 2, contentsScale: 2)
    let drawn = words()
    XCTAssertEqual(drawn.count, 2, "the one leaving drawn too")
    for r in drawn { XCTAssertTrue(parent.bounds.insetBy(dx: -0.5, dy: -0.5).contains(r), "\(r) inside \(parent.bounds)") }
  }

  /// A label leaving over a new peak's top gives way: no label of that peak could keep clear of it. It fades out in
  /// 0.3 s, waiting for its sound or not, and its leave sound is left out (`PeakSounds`), as it has left already.
  func testALabelLeavingOverANewPeakGivesWay() throws {
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    parent.addSublayer(overlay.layer)
    let both = state([(1, 100, -500), (2, 300, -400)])
    overlay.noteLabels(both, continuing: false, at: start)
    overlay.show(both, in: parent.bounds, scale: 2, contentsScale: 2)
    // Peak 2 gone, and a new one 12 columns off, its top under where 2's label was (right above its peak).
    var next = state([(1, 100, -500), (3, 312, 0)])
    next.peaks[1].row = 185
    next.rows[312 - 30] = 185
    let changes = overlay.noteLabels(next, at: start + 1, leavesWait: true)
    let id = try XCTUnwrap(changes.left.first?.id)
    XCTAssertEqual(overlay.leaving[id] ?? 0, nil, "waiting for its sound")
    XCTAssertFalse(overlay.gaveWay(id))
    overlay.show(next, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertTrue(overlay.gaveWay(id), "over the new peak's top")
    XCTAssertEqual(overlay.leaving[id] ?? 0, PeakOverlay.givingWay, "fading out quickly")
    XCTAssertEqual(overlay.keptPeaks, 0, "its peak gone from the line at once")
  }

  /// A label leaving keeps its peak in the held line, whole and at full strength, part of the one line, however long
  /// it waits for its sound (15 s here) and all through its fade. As its fade ends, the line lets go of the peak at
  /// once, as a hold running out does, and the window is told when to draw it so (`nextPeakLetGo`). The hold itself let
  /// go of it as it left.
  func testALeavingLabelKeepsItsPeakInTheLineTillItHasGone() throws {
    let parent = CALayer()
    parent.frame = CGRect(x: 0, y: 0, width: 960, height: 640)
    let overlay = PeakOverlay()
    overlay.readouts = .labels
    parent.addSublayer(overlay.layer)
    var now: CFTimeInterval = 1000
    overlay.clock = { now }
    let both = state([(1, 100, -500), (2, 300, -400)])
    overlay.noteLabels(both, continuing: false, at: start)
    overlay.show(both, in: parent.bounds, scale: 2, contentsScale: 2)
    let peak = Array(overlay.lineRowsDrawn[(300 - 30 - 8)...(300 - 30 + 8)])
    let one = state([(1, 100, -500)])
    XCTAssertEqual(one.lineRows[300 - 30], 250, "the hold let go of it")
    let id = try XCTUnwrap(overlay.noteLabels(one, at: start + 1, leavesWait: true).left.first?.id)
    for wait in [0.0, 5, 15] {
      now = 1001 + wait
      overlay.noteLabels(one, at: start + 1 + wait, leavesWait: true)
      overlay.show(one, in: parent.bounds, scale: 2, contentsScale: 2)
      XCTAssertEqual(overlay.keptPeaks, 1, "kept after \(wait) s waiting")
      XCTAssertEqual(Array(overlay.lineRowsDrawn[(300 - 30 - 8)...(300 - 30 + 8)]), peak, "whole, as it was")
    }
    XCTAssertTrue(overlay.startFade(id, PeakSounds.light(enter: false, lasting: 2)))
    XCTAssertEqual(try XCTUnwrap(overlay.nextPeakLetGo), now + 2, accuracy: 0.01, "let go as its fade ends")
    now += 1
    overlay.show(one, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertEqual(overlay.leavingDrawn.count, 1)
    XCTAssertEqual(Double(overlay.leavingDrawn.first ?? 0), 0.5, accuracy: 0.01, "its label half way")
    XCTAssertEqual(overlay.lineRowsDrawn[300 - 30], 200, "its peak at full, half way through the fade")
    now += 1.01
    overlay.show(one, in: parent.bounds, scale: 2, contentsScale: 2)
    XCTAssertEqual(overlay.keptPeaks, 0)
    XCTAssertEqual(overlay.lineRowsDrawn[300 - 30], 250, "gone at once with its label")
    XCTAssertNil(overlay.nextPeakLetGo)
  }
}
