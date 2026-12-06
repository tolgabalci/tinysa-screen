import Foundation

/// The live screen a tinySA sends after `refresh on` (its "remote desktop", as tinySA-App uses it): every region it
/// draws, as it draws it, mixed with the echoes and replies of commands. A region is a 14-byte header ("fill\r\n" or
/// "bulk\r\n", then x, y, width and height as little-endian 16-bit numbers), its pixels (one RGB565 colour for `fill`,
/// width × height of them for `bulk`, high byte first) and the prompt "ch> ".
///
/// `feed` takes the bytes as they come, in pieces of any size, and hands out each region and each run of text between
/// them, and a whole screen a capture sent over the live screen gives (`expectsCapture`). A header that doesn't fit the
/// screen (a fill the firmware runs past its bottom aside, `region`), or a region not followed by the prompt (a
/// command's echo can land inside one), is skipped: the analyzer redraws that part of its screen soon enough.
public struct ScreenStream {
  public enum Event: Equatable {
    case fill(x: Int, y: Int, width: Int, height: Int, color: UInt16)
    case bulk(x: Int, y: Int, width: Int, height: Int, pixels: ArraySlice<UInt8>)
    /// Echoes, replies and prompts between regions.
    case text(String)
    /// The whole screen (`capture rle`, packed) a capture sent as a drawing began gives after that drawing's regions,
    /// its prompt taken with it (`expectsCapture`).
    case capture([UInt8])
  }

  public let size: ScreenSize
  /// Bytes dropped to find the next region again (a damaged one, or a stray header).
  public private(set) var skipped = 0
  private var buffer: [UInt8] = []
  private var start = 0
  /// After a damaged region: what follows up to the next region is the rest of it, dropped rather than taken for text.
  private var resynchronizing = false
  /// A command's echo expected in the stream: a line sent while a sweep is drawn, which the analyzer's shell echoes at
  /// once, perhaps in the middle of a region (it outranks the drawing). Found inside one, it's taken out, the region
  /// kept, and comes as text before it.
  /// The part of it not yet seen once some of it has come: the shell echoes a character at a time, and with the
  /// analyzer's USB output full of a big drawing (a waterfall) its characters can land among the drawing's a few at a
  /// time, in pieces, inside one region or several.
  public var expectedEcho: [UInt8]?
  /// The shell's prompt expected among the regions: a reply read over the live screen, its prompt still to come (the
  /// shell prints it, perhaps in the middle of a region).
  public var expectsPrompt = false
  /// A capture expected among the regions (`capture rle` sent as a drawing began: it runs after the drawing): its
  /// whole screen, found by its header where a region or text would be, comes as one event, then this is false again.
  public var expectsCapture = false
  /// Regions put back whole by taking pieces of an echo, or a prompt, out of them (for a session's log).
  public private(set) var piecesTaken = 0
  /// An echo taken out of a region, and where it was: it comes as text when the stream gets there.
  private var recoveredEcho: (text: String, at: Int)?

  static let fill = Array("fill\r\n".utf8)
  static let bulk = Array("bulk\r\n".utf8)
  static let prompt = Array("ch> ".utf8)
  static let headerLength = 14

  public init(size: ScreenSize) {
    self.size = size
  }

  public mutating func feed<Bytes: Sequence>(_ bytes: Bytes, _ handle: (Event) -> Void) where Bytes.Element == UInt8 {
    feed(bytes) { event, _ in handle(event) }
  }

  /// As `feed`, each event with the bytes fed and not parsed yet behind it (how far the reader is behind the stream).
  public mutating func feed<Bytes: Sequence>(_ bytes: Bytes, _ handle: (Event, _ behind: Int) -> Void)
  where Bytes.Element == UInt8 {
    buffer.append(contentsOf: bytes)
    while let event = next() { handle(event, buffer.count - start) }
    if start > 1 << 16 || start == buffer.count {
      buffer.removeFirst(start)
      if let echo = recoveredEcho { recoveredEcho = (echo.text, echo.at - start) }
      start = 0
    }
  }

  /// The next region or text, or nil until more bytes come.
  private mutating func next() -> Event? {
    if let echo = recoveredEcho, echo.at <= start {
      recoveredEcho = nil
      return .text(echo.text)
    }
    while start < buffer.count {
      if expectsCapture {
        switch takeCapture() {
        case let .event(event): return event
        case .waiting: return nil
        case .none: break
        }
      }
      switch echoInName() {
      case .taken: continue
      case .waiting: return nil
      case .none, .textFirst: break
      }
      let found = findHeader(from: start)
      if found != start {  // before the next whole header: a name cut by the echo's characters, a few at a time?
        switch echoPiecesInName(before: found ?? buffer.count) {
        case .taken: continue
        case .waiting: return nil
        case let .textFirst(end):  // what's before such a name first: text as it is, or the rest of a damaged region
          if resynchronizing {
            skipped += end - start
            start = end
            continue
          }
          return text(upTo: end)
        case .none: break
        }
      }
      guard let header = found else {
        // No region starts here yet: the text so far, keeping a tail that may be the start of a header.
        let end = buffer.count - headerPrefixTail()
        guard end > start else { return nil }
        if resynchronizing {
          skipped += end - start
          start = end
          return nil
        }
        return text(upTo: end)
      }
      if header > start {
        if resynchronizing {
          skipped += header - start
          start = header
          continue
        }
        return text(upTo: header)
      }
      guard buffer.count - start >= Self.headerLength else { return nil }
      let isFill = buffer[start] == UInt8(ascii: "f")
      let sent = (int16(at: start + 6), int16(at: start + 8), int16(at: start + 10), int16(at: start + 12))
      guard let (x, y, width, height) = region(isFill: isFill, sent) else {
        // The echo in the header? All of it at once among the numbers (never the name's own bytes: the echo's
        // "\r\n" is in every name), the numbers then fitting the screen; or a few characters of it, the region
        // checked whole without them.
        if let echo = expectedEcho, echo.count >= 3 {
          guard buffer.count >= start + Self.headerLength + echo.count else { return nil }
          if takeEcho(echo, within: (start + 6)..<(start + Self.headerLength + echo.count), header: true) {
            return next()
          }
        }
        switch takePieces(isFill: isFill) {
        case .taken: return next()
        case .waiting: return nil
        case .none: break
        }
        skip()
        continue
      }
      let end = start + Self.headerLength + (isFill ? 2 : width * height * 2)
      guard buffer.count >= end + Self.prompt.count else { return nil }
      guard buffer[end..<(end + Self.prompt.count)].elementsEqual(Self.prompt) else {
        // The echo in the pixels, or the prompt after them: in pieces or whole, the region checked whole without it.
        switch takePieces(isFill: isFill) {
        case .taken: return next()
        case .waiting: return nil
        case .none: break
        }
        if let echo = expectedEcho, echo.count >= 3 {
          guard buffer.count >= end + echo.count + Self.prompt.count else { return nil }
          if takeEcho(echo, within: (start + 6)..<(end + echo.count + Self.prompt.count)) { return next() }
        }
        skip()
        continue
      }
      let body = buffer[(start + Self.headerLength)..<end]
      start = end + Self.prompt.count
      resynchronizing = false
      if isFill {
        let color = Framebuffer.color(body[body.startIndex], body[body.startIndex + 1])
        return .fill(x: x, y: y, width: width, height: height, color: color)
      }
      return .bulk(x: x, y: y, width: width, height: height, pixels: body)
    }
    return nil
  }

  private enum CaptureTaken {
    case event(Event)
    case waiting
    case none
  }

  /// The expected capture's whole screen, if it starts before the next region: the text before it first, then the
  /// capture once all of it (and its prompt) has come.
  private mutating func takeCapture() -> CaptureTaken {
    let header = Capture.header(for: size)
    let region = findHeader(from: start) ?? buffer.count
    guard let at = buffer[start..<region].firstRange(of: header)?.lowerBound else { return .none }
    if at > start { return .event(text(upTo: at)) }  // an echo, a prompt before it
    guard let length = Capture.length(of: buffer[at...], size: size) else { return .waiting }
    guard buffer.count >= at + length + Self.prompt.count else { return .waiting }
    let body = Array(buffer[at..<(at + length)])
    start = at + length
    if buffer[start..<(start + Self.prompt.count)].elementsEqual(Self.prompt) { start += Self.prompt.count }
    expectsCapture = false
    resynchronizing = false
    return .event(.capture(body))
  }

  /// A header's numbers as a region on the screen, or nil when they aren't one: x, y, width and height as sent, as a
  /// region that fits the screen, or a fill the firmware ran past its bottom, clipped to it. The firmware sends each
  /// fill as its LCD is told it, with no clipping (ili9341.c ili9341_fill), and clears a keypad's value line with fills
  /// 32 rows tall from 4 rows below the line's top (ui.c draw_numeric_input), which its LCD clips: on a tinySA Ultra+
  /// on v1.4-345, typing on a keypad drew such fills and nothing else past an edge. Anything further is a header an
  /// echo's characters landed among (`takePieces`, `takeEcho`), or a stray one.
  private func region(isFill: Bool, _ sent: (Int, Int, Int, Int)) -> (x: Int, y: Int, width: Int, height: Int)? {
    let (x, y, width, height) = sent
    guard x >= 0, y >= 0, width > 0, height > 0, x + width <= size.width else { return nil }
    if y + height <= size.height { return sent }
    guard isFill, y < size.height, y + height <= size.height + Self.fillPastBottom else { return nil }
    return (x, y, width, size.height - y)
  }

  /// How far past the screen's bottom a fill can run: a keypad's value line's 4 rows.
  static let fillPastBottom = 4

  private func int16(at i: Int) -> Int {
    Int(Int16(bitPattern: UInt16(buffer[i]) | UInt16(buffer[i + 1]) << 8))
  }

  /// Whether a whole "fill\r\n" or "bulk\r\n" starts at `at`.
  private func nameWhole(at: Int) -> Bool {
    guard buffer.count - at >= Self.fill.count else { return false }
    let c = buffer[at]
    guard c == UInt8(ascii: "f") || c == UInt8(ascii: "b") else { return false }
    return buffer[at..<(at + Self.fill.count)].elementsEqual(c == UInt8(ascii: "f") ? Self.fill : Self.bulk)
  }

  /// Where the next "fill\r\n" or "bulk\r\n" starts, from `from` on.
  private func findHeader(from: Int) -> Int? {
    var i = from
    let last = buffer.count - Self.fill.count
    while i <= last {
      let c = buffer[i]
      if c == UInt8(ascii: "f") || c == UInt8(ascii: "b") {
        let signature = c == UInt8(ascii: "f") ? Self.fill : Self.bulk
        if buffer[i..<(i + signature.count)].elementsEqual(signature) { return i }
      }
      i += 1
    }
    return nil
  }

  private mutating func text(upTo end: Int) -> Event {
    if let echo = expectedEcho {
      if buffer[start..<end].firstRange(of: echo) != nil {
        expectedEcho = nil  // where it belongs
      } else if let cut = (1..<max(echo.count, 1)).reversed().first(where: {
        end - start >= $0 && buffer[(end - $0)..<end].elementsEqual(echo[0..<$0])
      }) {
        expectedEcho = Array(echo[cut...])  // its first piece, a region after it: the rest to come
      }
    }
    if expectsPrompt, buffer[start..<end].firstRange(of: Self.prompt) != nil { expectsPrompt = false }
    let piece = String(decoding: buffer[start..<end], as: UTF8.self)
    start = end
    return .text(piece)
  }

  private enum Taken { case taken, waiting, none }

  /// What's expected inside the region at `start`, in pieces (the shell's characters among the drawing's a few at a
  /// time): the echo's characters next in order, wherever they landed (the header's numbers, the pixels, the region's
  /// own prompt), or the shell's prompt after a reply. Taken out only when that leaves a region of the right length
  /// with its prompt after it; they come as text before it. Waiting while the region's bytes aren't all here.
  private mutating func takePieces(isFill: Bool) -> Taken {
    var waiting = false
    if let echo = expectedEcho, !echo.isEmpty {
      let fieldsStart = start + 6
      // r of the echo's characters among the header's 8 bytes of numbers (a few at most: they're 8 bytes), the rest
      // in the pixels or the prompt.
      search: for r in 0...min(2, echo.count) {
        guard buffer.count >= fieldsStart + 8 + r else {
          waiting = true
          break
        }
        for picks in Self.picks(Array(echo[0..<r]), in: buffer, from: fieldsStart, count: 8 + r) {
          let fields = (fieldsStart..<(fieldsStart + 8 + r)).filter { !picks.contains($0) }.map { buffer[$0] }
          func number(_ i: Int) -> Int { Int(Int16(bitPattern: UInt16(fields[i]) | UInt16(fields[i + 1]) << 8)) }
          guard let (_, _, width, height) = region(isFill: isFill, (number(0), number(2), number(4), number(6))) else {
            continue
          }
          let bodyStart = fieldsStart + 8 + r
          let bodyLength = isFill ? 2 : width * height * 2
          let rest = Array(echo[r...])
          for m in 0...rest.count where r + m > 0 {
            let spanEnd = bodyStart + bodyLength + Self.prompt.count + m
            guard buffer.count >= spanEnd else {
              // Its bytes still to come: waited for, unless that's far more than a region here would need (numbers
              // misread with an echo's character among them can promise any size).
              if spanEnd - buffer.count <= Self.longestWait { waiting = true }
              continue search
            }
            guard let found = Self.inside(Array(rest[0..<m]), span: bodyStart..<spanEnd, of: buffer) else { continue }
            for i in (picks + found).sorted(by: >) { buffer.remove(at: i) }
            let taken = Array(echo[0..<(r + m)])
            expectedEcho = r + m == echo.count ? nil : Array(echo[(r + m)...])
            recover(String(decoding: taken, as: UTF8.self))
            return .taken
          }
        }
      }
    }
    // The shell's prompt after a reply, landed whole in a region: the region 4 bytes longer, a prompt in its pixels.
    if expectsPrompt, buffer.count >= start + Self.headerLength {
      let (width, height) = (int16(at: start + 10), int16(at: start + 12))
      if width > 0, height > 0 {
        let end = start + Self.headerLength + (buffer[start] == UInt8(ascii: "f") ? 2 : width * height * 2)
        if buffer.count < end + 2 * Self.prompt.count {
          waiting = true
        } else if buffer[(end + Self.prompt.count)..<(end + 2 * Self.prompt.count)].elementsEqual(Self.prompt),
          let found = buffer[(start + Self.headerLength)..<(end + Self.prompt.count)].firstRange(of: Self.prompt)
        {
          buffer.removeSubrange(found)
          expectsPrompt = false
          recover(String(decoding: Self.prompt, as: UTF8.self))
          return .taken
        }
      }
    }
    return waiting ? .waiting : .none
  }

  /// How many bytes more a region taken apart from an echo's characters is waited for, at most.
  static let longestWait = 64 << 10

  /// Text taken out of a region (the one at `start`, unless said), to come before it: after any taken out before
  /// and not given yet.
  private mutating func recover(_ text: String, at place: Int? = nil) {
    let at = place ?? start
    if let pending = recoveredEcho {
      recoveredEcho = (pending.text + text, min(pending.at, at))
    } else {
      recoveredEcho = (text, at)
    }
    piecesTaken += 1
  }

  /// The ways `chars` can lie in order among `count` bytes from `from`: each a set of their places.
  static func picks(_ chars: [UInt8], in buffer: [UInt8], from: Int, count: Int) -> [[Int]] {
    guard let first = chars.first else { return [[]] }
    var ways: [[Int]] = []
    for i in from..<(from + count) where buffer[i] == first {
      for rest in picks(Array(chars.dropFirst()), in: buffer, from: i + 1, count: from + count - i - 1) {
        ways.append([i] + rest)
      }
    }
    return ways
  }

  /// Where `chars` lie in `span` (a region's pixels and its prompt, `chars.count` bytes too long): the prompt at its
  /// end (some of the characters among it), the rest in the pixels, in as few runs as can be (the shell writes what
  /// it can at once); nil when they don't fit so.
  static func inside(_ chars: [UInt8], span: Range<Int>, of buffer: [UInt8]) -> [Int]? {
    // From the end: the prompt, the last of the characters landed among it set aside.
    var places: [Int] = []
    var prompt = Self.prompt.count - 1
    var left = chars.count - 1
    var i = span.upperBound - 1
    while prompt >= 0 {
      guard i >= span.lowerBound else { return nil }
      if buffer[i] == Self.prompt[prompt] {
        prompt -= 1
      } else if left >= 0, buffer[i] == chars[left] {
        places.append(i)
        left -= 1
      } else {
        return nil
      }
      i -= 1
    }
    // The rest in the pixels, from the left: each time the longest run of the characters next in order.
    var from = span.lowerBound
    var next = 0
    let pixelsEnd = i + 1
    while next <= left {
      var run = left - next + 1
      var at: Int?
      while run > 0 {
        if let found = buffer[from..<pixelsEnd].firstRange(of: chars[next..<(next + run)]) {
          at = found.lowerBound
          break
        }
        run -= 1
      }
      guard let at else { return nil }
      places.append(contentsOf: at..<(at + run))
      from = at + run
      next += run
    }
    return places
  }

  /// The expected echo inside a region's bytes: taken out, to come as text before the region.
  /// With `header`, taken only when the header's numbers then fit the screen.
  private mutating func takeEcho(_ echo: [UInt8], within range: Range<Int>, header: Bool = false) -> Bool {
    guard let found = buffer[range].firstRange(of: echo) else { return false }
    if header {
      var rest = Array(buffer[start..<min(start + Self.headerLength + echo.count, buffer.count)])
      rest.removeSubrange((found.lowerBound - start)..<(found.upperBound - start))
      guard rest.count >= Self.headerLength else { return false }
      func number(_ i: Int) -> Int { Int(Int16(bitPattern: UInt16(rest[i]) | UInt16(rest[i + 1]) << 8)) }
      let isFill = rest[0] == UInt8(ascii: "f")
      guard region(isFill: isFill, (number(6), number(8), number(10), number(12))) != nil else { return false }
    }
    buffer.removeSubrange(found)
    expectedEcho = nil
    recover(String(decoding: echo, as: UTF8.self))
    return true
  }

  /// The expected echo's next characters among a region's name, a few at a time ("bu", "d", "lk\r\n"), before
  /// `limit` (the next whole header): taken out, the name whole again; they come as text where the region begins. Or
  /// the rest of the name still to come.
  private mutating func echoPiecesInName(before limit: Int) -> EchoInName {
    guard let echo = expectedEcho, !echo.isEmpty else { return .none }
    var p = start
    while p < limit {
      let c = buffer[p]
      if c == UInt8(ascii: "b") || c == UInt8(ascii: "f") {
        let name = c == UInt8(ascii: "b") ? Self.bulk : Self.fill
        // The echo's first characters may be the text just before the name ("data ", then "b2ulk"): those are taken
        // with the text, which comes first, and its next ones are what can be in the name.
        let before = (0..<echo.count).reversed().first {
          p - $0 >= start && buffer[(p - $0)..<p].elementsEqual(echo[0..<$0])
        } ?? 0
        var (i, n, e) = (p, 0, before)
        var taken: [Int] = []
        while n < name.count, i < buffer.count {
          if buffer[i] == name[n] {
            n += 1
          } else if e < echo.count, buffer[i] == echo[e] {
            taken.append(i)
            e += 1
          } else {
            break
          }
          i += 1
        }
        // The rest of the name to come (a lone "b" waits as a header's start would, `headerPrefixTail`).
        if n < name.count, i == buffer.count, n >= 2 || !taken.isEmpty { return .waiting }
        if n == name.count, !taken.isEmpty {
          if p > start { return .textFirst(p) }
          // The name whole again; its numbers, pixels and prompt are checked as the region's are (the echo's next
          // characters may be among them too).
          for j in taken.reversed() { buffer.remove(at: j) }
          expectedEcho = e == echo.count ? nil : Array(echo[e...])
          recover(String(decoding: echo[0..<e], as: UTF8.self), at: p)
          return .taken
        }
      }
      p += 1
    }
    return .none
  }

  private enum EchoInName {
    case taken, waiting, none
    /// A name the echo cut, after some text: the text first (the echo's first characters may be in it).
    case textFirst(Int)
  }

  /// The expected echo cutting a region's name in two ("bul", the echo, "k\r\n"): taken out, the name whole again, the
  /// echo to come as text where the region begins; or the rest of the name still to come.
  /// Looked for only where no whole name starts, up to the next whole one (and a name and the echo past it, where a
  /// name it cut can end): a name cut further on is looked at as the stream gets there. The analyzer's shell drops a
  /// command's echo while it draws, so it's looked for through each drawing a read goes with. Looked for through all
  /// the bytes not parsed yet, at each region and each read, it took half the reading thread's time on a busy Mac, and
  /// more the more bytes were waiting (1.2 MB of a recorded stream took 28.8 s to parse at once, 1.9 s in 64 KB reads).
  private mutating func echoInName() -> EchoInName {
    guard let echo = expectedEcho, !echo.isEmpty, !nameWhole(at: start) else { return .none }
    let limit = min(buffer.count, (findHeader(from: start) ?? buffer.count) + Self.fill.count + echo.count)
    guard let found = buffer[start..<limit].firstRange(of: echo) else { return .none }
    let name = Self.fill.count
    for cut in 1..<name {
      let begin = found.lowerBound - cut
      guard begin >= start else { break }
      let before = buffer[begin..<found.lowerBound]
      guard Self.fill.starts(with: before) || Self.bulk.starts(with: before) else { continue }
      guard buffer.count >= found.upperBound + name - cut else { return .waiting }  // the rest of the name to come
      let joined = Array(before) + buffer[found.upperBound..<(found.upperBound + name - cut)]
      guard joined == Self.fill || joined == Self.bulk else { continue }
      buffer.removeSubrange(found)
      expectedEcho = nil
      recover(String(decoding: echo, as: UTF8.self), at: begin)
      return .taken
    }
    return .none
  }

  /// Past a header that turned out not to be one (or a damaged region): on to the next.
  private mutating func skip() {
    start += 1
    skipped += 1
    resynchronizing = true
  }

  /// How many bytes at the end could be the start of a header ("fill\r\n", "bulk\r\n", or an expected capture's),
  /// to wait for the rest.
  private func headerPrefixTail() -> Int {
    let capture = expectsCapture ? Capture.header(for: size) : []
    for length in stride(from: min(max(Self.fill.count, capture.count) - 1, buffer.count - start), through: 1, by: -1) {
      let tail = buffer[(buffer.count - length)...]
      if Self.fill.starts(with: tail) || Self.bulk.starts(with: tail) || capture.starts(with: tail) { return length }
    }
    return 0
  }
}

extension Framebuffer {
  /// Draws a region of the live screen (text is nothing to draw).
  public func apply(_ event: ScreenStream.Event) {
    switch event {
    case let .fill(x, y, width, height, color): fill(x: x, y: y, width: width, height: height, color: color)
    case let .bulk(x, y, width, height, pixels): bulk(x: x, y: y, width: width, height: height, pixels: pixels)
    case let .capture(bytes): try? Capture.apply(Data(bytes), to: self)
    case .text: break
    }
  }
}
