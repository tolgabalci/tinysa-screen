import CoreGraphics
import Darwin
import Foundation

/// What a layout method is given for one picture, as `PeakLabels.place(forms:)` is.
struct LayoutInput {
  var sizes: [[CGSize]]
  /// The peaks' numbers (as `LabelMemory` keys its places by them).
  var numbers: [Int] = []
  var tops: [CGPoint]
  var order: [Int]
  var bounds: CGRect
  var gap: CGFloat
  var trace: [CGPoint?]
  var previous: [CGRect?]
  var previousForms: [Int?]
  var others: [CGPoint]
  var words: [CGRect]
  var taken: [Rules.Taken]
}

struct Placed: Equatable {
  var rect: CGRect
  var start: CGPoint?
  var form: Int
}

struct LayoutOutput {
  var placed: [Placed]
  /// Labels leaving that gave way (indices into `taken`).
  var gone: Set<Int> = []
}

protocol LayoutMethod: AnyObject {
  var name: String { get }
  func layout(_ input: LayoutInput) -> LayoutOutput
  /// A fresh start: whatever the method keeps between pictures is dropped.
  func reset()
}

extension LayoutMethod {
  func reset() {}
}

/// `LabelMemory`'s rules for the places of last time: by peak number, while the peak is within a few columns, of the
/// same hold and graph; and the last layout reused while what decides places is the same (`LabelMemory.Inputs`).
final class Memory {
  var since: Double?
  var graph: [Int] = []
  var places: [Int: (rect: CGRect, column: Int)] = [:]
  var forms: [Int: (form: Int, column: Int)] = [:]
  var lastKey: Key?
  var lastPlaced: [Placed] = []

  struct Key: Equatable {
    var since: Double?
    var numbers: [Int]
    var tops: [CGPoint]
    var sizes: [[CGSize]]
    var bounds: CGRect
    var gap: CGFloat
    var words: [CGRect]
    var leaving: [[CGFloat]]
  }

  func previous(_ scene: Scene) -> ([CGRect?], [Int?]) {
    guard since == scene.since, graph == scene.sameGraph else {
      return (Array(repeating: nil, count: scene.peaks.count), Array(repeating: nil, count: scene.peaks.count))
    }
    let near = scene.near
    let rects = scene.peaks.map { peak -> CGRect? in
      guard let was = places[peak.number], abs(was.column - peak.column) <= near else { return nil }
      return was.rect
    }
    let forms = scene.peaks.map { peak -> Int? in
      guard let was = self.forms[peak.number], abs(was.column - peak.column) <= near else { return nil }
      return was.form
    }
    return (rects, forms)
  }

  func remember(_ placed: [Placed], scene: Scene) {
    since = scene.since
    graph = scene.sameGraph
    places = [:]
    forms = [:]
    for (peak, p) in zip(scene.peaks, placed) {
      forms[peak.number] = (p.form, peak.column)
      places[peak.number] = (p.rect, peak.column)
    }
  }

  func reused(_ key: Key, others: [CGPoint], gap: CGFloat) -> [Placed]? {
    guard key == lastKey, lastPlaced.count == key.tops.count else { return nil }
    let clearance = max(3, gap * 0.75)
    for p in lastPlaced where p.rect != .zero {
      let cleared = p.rect.insetBy(dx: -clearance, dy: -clearance)
      if others.contains(where: { cleared.contains($0) }) { return nil }
    }
    return lastPlaced
  }
}

func threadCPU() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }
func wallNow() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

/// Plays a recording's scenes through a method, as the window does picture after picture: places of last time, the
/// last layout reused when nothing deciding changed, labels leaving for `fade` seconds where they were, those that
/// give way gone at once, and a fresh start every `freshEvery` seconds (as the editor's In point).
struct Player {
  static let traceForms = ProcessInfo.processInfo.environment["BENCH_FORMS"] != nil
  static let watch = ProcessInfo.processInfo.environment["BENCH_WATCH"].flatMap(Int.init)
  var fade: Double = 4
  var freshEvery: Double?
  var check = false
  var near = true
  var pictures: URL?
  var pictureAt: [Double] = []

  func play(_ recording: Recording, with method: LayoutMethod, into tally: inout Tally) {
    let memory = Memory()
    method.reset()
    let gap = recording.gap
    let margin = max(1, gap / 2)
    var shownBefore: [Int: (taken: Rules.Taken, column: Int, time: Double?)] = [:]
    var leaving: [Int: (taken: Rules.Taken, column: Int, time: Double?, until: Double)] = [:]
    var lastFresh: Double?
    var track = Track()
    var lastPart = -1
    for scene in recording.scenes {
      tally.pictures += 1
      if scene.part != lastPart {
        lastPart = scene.part
        shownBefore = [:]
        leaving = [:]
        track = Track()
      }
      guard scene.since != nil, !scene.peaks.isEmpty else {
        shownBefore = [:]
        leaving = [:]
        continue
      }
      if let every = freshEvery {
        if let f = lastFresh, Int(scene.t / every) > Int(f / every) {
          memory.since = nil
          memory.lastKey = nil
          method.reset()
        }
        lastFresh = scene.t
      }
      let nearby = scene.nearby
      func stays(_ column: Int, _ time: Double?) -> Bool {
        scene.peaks.contains {
          abs($0.column - column) <= nearby || (time != nil && $0.time == time && abs($0.column - column) <= 4 * nearby)
        }
      }
      for (number, was) in shownBefore where !stays(was.column, was.time) {
        leaving[number] = (was.taken, was.column, was.time, scene.t + fade)
      }
      leaving = leaving.filter { !stays($0.value.column, $0.value.time) && $0.value.until > scene.t }
      let tops = scene.tops
      leaving = leaving.filter { !$0.value.taken.covers(tops, gap: gap) }
      let leavingNumbers = leaving.keys.sorted()
      let taken = leavingNumbers.map { leaving[$0]!.taken }
      let sizes = scene.peaks.map(\.sizes)
      let key = Memory.Key(
        since: scene.since, numbers: scene.peaks.map(\.number), tops: tops, sizes: sizes, bounds: scene.bounds, gap: gap,
        words: scene.words,
        leaving: taken.map { t in
          [t.rect.minX, t.rect.minY, t.rect.width, t.rect.height, t.arrow?.from.x ?? -1, t.arrow?.from.y ?? -1]
            + t.line.flatMap { $0.flatMap { [$0.x, $0.y] } }
        })
      var placed: [Placed]
      var wasReused = false
      if let again = memory.reused(key, others: scene.others, gap: gap) {
        wasReused = true
        placed = again
        tally.reused += 1
      } else {
        let (previous, previousForms) = memory.previous(scene)
        let input = LayoutInput(
          sizes: sizes, numbers: scene.peaks.map(\.number), tops: tops, order: scene.order, bounds: scene.bounds, gap: gap, trace: scene.trace,
          previous: previous, previousForms: previousForms, others: scene.others, words: scene.words, taken: taken)
        let (c0, w0) = (threadCPU(), wallNow())
        let out = method.layout(input)
        let (c1, w1) = (threadCPU(), wallNow())
        tally.layout(cpu: Double(c1 - c0) / 1e6, wall: Double(w1 - w0) / 1e6, labels: scene.peaks.count)
        placed = out.placed
        for k in out.gone { leaving[leavingNumbers[k]] = nil }
        memory.remember(placed, scene: scene)
        memory.lastKey = key
        memory.lastPlaced = placed
      }
      let takenNow = leaving.keys.sorted().map { leaving[$0]!.taken }
      if let watch = Player.watch, let k = scene.peaks.firstIndex(where: { $0.number == watch }) {
        let p = placed[k]
        print(String(format: "  #%d t %.1f %@: (%.0f,%.0f %.0fx%.0f) form %d arrow %@ size %.0fx%.0f top (%.0f,%.0f)%@ leaving %d", watch, scene.t, method.name,
          p.rect.minX, p.rect.minY, p.rect.width, p.rect.height, p.form, p.start == nil ? "no" : "yes", scene.peaks[k].sizes[0].width, scene.peaks[k].sizes[0].height,
          scene.peaks[k].top.x, scene.peaks[k].top.y, wasReused ? " reused" : "", takenNow.count))
      }
      if Player.traceForms {
        let small = zip(scene.peaks, placed).filter { $0.1.form > 0 }.map { "\($0.0.number):\($0.1.form)" }
        print(String(format: "  t %.1f %@: %@", scene.t, method.name, small.joined(separator: " ")))
      }
      if let pictures, let at = pictureAt.first(where: { abs($0 - scene.t) < 0.5 }) {
        let name = "\(recording.name)-\(method.name)-\(String(format: "%.1f", at)).png"
        Picture.save(scene, placed: placed, taken: takenNow, to: pictures.appendingPathComponent(name), title: name)
        let sizes = scene.peaks.map { "\($0.number):\(Int($0.sizes[0].width))x\(Int($0.sizes[0].height))" }
        print("picture \(name): bounds \(scene.bounds), gap \(gap), sizes \(sizes.joined(separator: " "))")
      }
      Score.picture(
        scene, placed: placed, taken: takenNow, gap: gap, margin: margin, check: check, near: near, reused: wasReused,
        track: &track, tally: &tally)
      shownBefore = [:]
      for (k, peak) in scene.peaks.enumerated() {
        shownBefore[peak.number] = (
          Rules.Taken(rect: placed[k].rect, arrow: placed[k].start.map { ($0, tops[k]) }, line: peak.line),
          peak.column, peak.time
        )
      }
    }
  }
}
