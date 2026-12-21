import Foundation

extension PeakHold.State {
  /// The hold as lines of text, for a hold kept beside a frame of the analyzer's screen (the pictures of Settings'
  /// themes): its scale, levels and their times, its peaks and the analyzer's own words. The graph is found again on
  /// the frame. Times are seconds since the reference date.
  public var savedText: String {
    func number(_ value: Double?) -> String { value.map { String($0) } ?? "-" }
    var lines = ["tinySA Screen hold 1"]
    if let scale {
      lines.append("scale \(scale.level0) \(scale.perRow) \(scale.start) \(scale.stop)")
    }
    lines.append("since \(since.timeIntervalSinceReferenceDate)")
    lines.append("window \(number(window))")
    if let unit { lines.append("unit \(unit)") }
    lines.append("rows " + rows.map { $0.map(String.init) ?? "-" }.joined(separator: ","))
    lines.append("times " + times.map { number($0?.timeIntervalSinceReferenceDate) }.joined(separator: ","))
    for peak in peaks {
      lines.append(
        [
          "peak", String(peak.number), String(peak.column), String(peak.row),
          peak.frequency.map(String.init) ?? "-", number(peak.level),
          number(peak.time?.timeIntervalSinceReferenceDate), peak.tip.map(String.init) ?? "-",
          peak.byHand ? "1" : "0",
        ].joined(separator: " "))
    }
    for words in words { lines.append("words \(words.x) \(words.y) \(words.width) \(words.height)") }
    return lines.joined(separator: "\n") + "\n"
  }

  /// A hold from its text (`savedText`) over `screen`, the frame it was held on: nil when the text isn't a hold's or
  /// the screen has no graph.
  public init?(savedText text: String, screen: Snapshot) {
    let lines = text.split(separator: "\n").map { $0.split(separator: " ", omittingEmptySubsequences: true) }
    guard lines.first?.joined(separator: " ") == "tinySA Screen hold 1", let graph = Graph.find(on: screen) else {
      return nil
    }
    func double(_ word: Substring) -> Double? { word == "-" ? nil : Double(word) }
    func date(_ word: Substring) -> Date? { double(word).map(Date.init(timeIntervalSinceReferenceDate:)) }
    var scale: GraphScale?
    var since = Date()
    var window: TimeInterval?
    var unit: String?
    var rows: [Int?] = []
    var times: [Date?] = []
    var peaks: [PeakHold.Peak] = []
    var words: [PeakHold.Words] = []
    for line in lines.dropFirst() {
      guard let key = line.first else { continue }
      let rest = Array(line.dropFirst())
      switch key {
      case "scale" where rest.count == 4:
        guard let level0 = Double(rest[0]), let perRow = Double(rest[1]), let start = Int64(rest[2]),
          let stop = Int64(rest[3])
        else { return nil }
        scale = GraphScale(level0: level0, perRow: perRow, start: start, stop: stop)
      case "since" where rest.count == 1: since = date(rest[0]) ?? since
      case "window" where rest.count == 1: window = double(rest[0])
      case "unit": unit = rest.joined(separator: " ")
      case "rows" where rest.count == 1: rows = rest[0].split(separator: ",").map { Int($0) }
      case "times" where rest.count == 1: times = rest[0].split(separator: ",").map(date)
      case "peak" where rest.count == 8:
        guard let number = Int(rest[0]), let column = Int(rest[1]), let row = Int(rest[2]) else { return nil }
        peaks.append(
          PeakHold.Peak(
            number: number, column: column, row: row, frequency: Int64(rest[3]), level: double(rest[4]),
            time: date(rest[5]), byHand: rest[7] == "1", tip: Int(rest[6])))
      case "words" where rest.count == 4:
        let values = rest.compactMap { Int($0) }
        guard values.count == 4 else { return nil }
        words.append(PeakHold.Words(x: values[0], y: values[1], width: values[2], height: values[3]))
      default: continue
      }
    }
    guard !rows.isEmpty, times.count == rows.count else { return nil }
    self.init(graph: graph, rows: rows, times: times, scale: scale, peaks: peaks, since: since, window: window)
    self.unit = unit
    self.words = words
  }
}
