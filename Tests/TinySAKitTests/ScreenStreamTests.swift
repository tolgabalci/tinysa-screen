import XCTest

@testable import TinySAKit

final class ScreenStreamTests: XCTestCase {
  private func events<Chunks: Sequence>(_ chunks: Chunks) -> (regions: Int, texts: [String], skipped: Int)
  where Chunks.Element: Sequence, Chunks.Element.Element == UInt8 {
    var stream = ScreenStream(size: .ultra)
    var regions = 0
    var texts: [String] = []
    for chunk in chunks {
      stream.feed(chunk) { event in
        if case let .text(text) = event { texts.append(text) } else { regions += 1 }
      }
    }
    return (regions, texts, stream.skipped)
  }

  /// The recording parses whole: every region, and the commands' echoes between them.
  func testRecordedStreamParses() throws {
    let bytes = [UInt8](try Fixture.data("stream.bin.deflate"))
    let parsed = events([bytes])
    XCTAssertEqual(parsed.regions, 1209)
    XCTAssertEqual(parsed.skipped, 0)
    let text = parsed.texts.joined()
    XCTAssertTrue(text.contains("refresh on"))
    XCTAssertTrue(text.contains("touch 240 160"))
    XCTAssertTrue(text.contains("release 240 160"))
    XCTAssertTrue(text.contains("refresh off"))
  }

  /// A command's echo expected that doesn't come (the analyzer's shell drops it while it draws) costs nothing however far
  /// behind the reader is: 1.2 MB taken at once parses whole, quickly. The echo was looked for through all the bytes not
  /// parsed yet before each region: 28.8 s for this (an optimized build), 1.9 s in 64 KB reads, so a busy Mac reading
  /// a drawing late read it ever more slowly.
  func testAnEchoNotComingCostsNothingFarBehind() throws {
    let bytes = [UInt8](try Fixture.data("stream.bin.deflate"))
    var stream = ScreenStream(size: .ultra)
    let echo = Array("data 2\r\n".utf8)
    stream.expectedEcho = echo
    var regions = 0
    let began = Date()
    stream.feed(bytes) { event in
      if case .text = event {} else { regions += 1 }
    }
    let took = Date().timeIntervalSince(began)
    XCTAssertEqual(regions, 1209)
    XCTAssertEqual(stream.skipped, 0)
    XCTAssertEqual(stream.expectedEcho, echo, "Never came: looked for all along")
    XCTAssertLessThan(took, 2, "Parsed in \(took) s")
  }

  /// Pieces of any size come out the same: USB delivers the stream in pieces that cut through regions.
  func testPiecesOfAnySizeComeOutTheSame() throws {
    let bytes = [UInt8](try Fixture.data("stream.bin.deflate"))
    var generator = SystemRandomNumberGenerator()
    var pieces: [ArraySlice<UInt8>] = []
    var at = 0
    while at < bytes.count {
      let n = Int.random(in: 1...4096, using: &generator)
      pieces.append(bytes[at..<min(at + n, bytes.count)])
      at += n
    }
    let parsed = events(pieces)
    XCTAssertEqual(parsed.regions, 1209)
    XCTAssertEqual(parsed.skipped, 0)
  }

  /// A region damaged by a command's echo landing inside it is skipped, and the next one found.
  func testDamagedRegionIsSkipped() {
    let good = Self.bulk(x: 0, y: 0, width: 2, height: 1, pixels: [0xF8, 0x00, 0x07, 0xE0])
    var damaged = good
    damaged.insert(contentsOf: Array("touch 1 2\r\n".utf8), at: 16)
    let parsed = events([damaged + good])
    XCTAssertEqual(parsed.regions, 1)
    XCTAssertGreaterThan(parsed.skipped, 0)
  }

  /// A header that doesn't fit the screen isn't a region.
  func testOffScreenHeaderIsNotARegion() {
    let parsed = events([Self.bulk(x: 470, y: 0, width: 20, height: 1, pixels: Array(repeating: 0, count: 40))])
    XCTAssertEqual(parsed.regions, 0)
  }

  /// Regions draw where they say, in their colours.
  func testRegionsDraw() {
    let screen = Framebuffer(size: .ultra)
    var stream = ScreenStream(size: .ultra)
    var fill = Array("fill\r\n".utf8) + Self.le16(10, 20, 3, 2)
    fill += [0x07, 0xE0] + Array("ch> ".utf8)  // green
    let bulk = Self.bulk(x: 100, y: 5, width: 2, height: 1, pixels: [0xF8, 0x00, 0x00, 0x1F])  // red, blue
    stream.feed(fill + bulk) { screen.apply($0) }
    XCTAssertEqual(screen.pixel(x: 12, y: 21).g, 255)
    XCTAssertEqual(screen.pixel(x: 13, y: 21).g, 0, "Outside the fill")
    XCTAssertEqual(screen.pixel(x: 100, y: 5).r, 255)
    XCTAssertEqual(screen.pixel(x: 101, y: 5).b, 255)
  }

  /// The recording drawn over the capture taken before it: the regions land on the screen.
  func testRecordingDrawsOverACapture() throws {
    let screen = Framebuffer(size: .ultra)
    try Capture.apply(Fixture.data("capture-rle.bin"), to: screen)
    var stream = ScreenStream(size: .ultra)
    var drawn = 0
    stream.feed(try Fixture.data("stream.bin.deflate")) { event in
      screen.apply(event)
      if case .bulk = event { drawn += 1 }
    }
    XCTAssertEqual(drawn, 1158)
    XCTAssertNotNil(screen.image())
  }

  static func le16(_ values: Int...) -> [UInt8] {
    values.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8 & 0xFF)] }
  }

  static func bulk(x: Int, y: Int, width: Int, height: Int, pixels: [UInt8]) -> [UInt8] {
    Array("bulk\r\n".utf8) + le16(x, y, width, height) + pixels + Array("ch> ".utf8)
  }
}

extension ScreenStreamTests {
  /// The rest of a damaged region is dropped, not taken for text; the text after the next region still comes.
  func testDamagedRegionIsNotText() {
    var damaged = Self.bulk(x: 0, y: 0, width: 4, height: 1, pixels: Array(repeating: 0x41, count: 8))
    damaged.insert(contentsOf: Array("touch 1 2\r\n".utf8), at: 18)
    let good = Self.bulk(x: 0, y: 0, width: 1, height: 1, pixels: [0, 0])
    let parsed = events([damaged + good + Array("release 1 2\r\nch> ".utf8)])
    XCTAssertEqual(parsed.regions, 1)
    XCTAssertFalse(parsed.texts.joined().contains("AAAA"), "The damaged region's pixels came out as text")
    XCTAssertTrue(parsed.texts.joined().contains("release 1 2"))
  }

  /// A text ending in "ch> " comes out whole: only a tail that could start a header waits for more.
  func testPromptIsNotHeldBack() {
    let parsed = events([Array("refresh on\r\nch> ".utf8)])
    XCTAssertEqual(parsed.texts.joined(), "refresh on\r\nch> ")
  }
}

extension ScreenStreamTests {
  /// NanoVNA-D sends its live screen the same way, but ends each region with the prompt and a new line ("ch> \r\n"):
  /// the new line is text between regions, nothing is skipped.
  func testNanoVNARegionsEndWithANewLine() {
    let region = Self.bulk(x: 10, y: 20, width: 2, height: 1, pixels: [0xF8, 0x00, 0x07, 0xE0]) + Array("\r\n".utf8)
    let fill = Array("fill\r\n".utf8) + Self.le16(0, 0, 4, 4) + [0x00, 0x1F] + Array("ch> \r\n".utf8)
    let parsed = events([region + fill + region])
    XCTAssertEqual(parsed.regions, 3)
    XCTAssertEqual(parsed.skipped, 0)
    XCTAssertEqual(parsed.texts.joined(), "\r\n\r\n\r\n")
  }
}

extension ScreenStreamTests {
  /// A command sent while a sweep is drawn is echoed at once by the analyzer's shell, which outranks the drawing: the
  /// echo can land in the middle of a region, its pixels or its header. Expected, it's taken out: the region kept whole,
  /// the echo coming as text before it, and nothing skipped. Unexpected, the region is lost as before.
  func testAnEchoInsideARegionIsTakenOut() {
    let pixels: [UInt8] = (0..<24).map { UInt8($0) }
    let region = Self.bulk(x: 40, y: 10, width: 4, height: 3, pixels: pixels)
    let echo = Array("data 2\r\n".utf8)
    for at in [3, 9, 20, region.count - 4, region.count - 2] {  // its name, header, pixels; before, in its prompt
      var damaged = region
      damaged.insert(contentsOf: echo, at: at)
      var stream = ScreenStream(size: .ultra)
      stream.expectedEcho = echo
      var got: [ScreenStream.Event] = []
      for piece in [damaged.prefix(11), damaged.dropFirst(11)] { stream.feed(piece) { got.append($0) } }
      stream.feed(Array("-7.9e+01\r\nch> ".utf8)) { got.append($0) }
      let regions = got.filter { if case .bulk = $0 { return true } else { return false } }
      XCTAssertEqual(regions, [.bulk(x: 40, y: 10, width: 4, height: 3, pixels: pixels[...])], "echo at \(at)")
      let text = got.compactMap { event -> String? in if case let .text(text) = event { return text } else { return nil } }
      XCTAssertEqual(text.joined(), "data 2\r\n-7.9e+01\r\nch> ", "echo at \(at)")
      XCTAssertEqual(stream.skipped, 0, "echo at \(at)")
      XCTAssertNil(stream.expectedEcho, "taken")
    }
    // Between regions it's text as ever, and expected no longer.
    var stream = ScreenStream(size: .ultra)
    stream.expectedEcho = echo
    var texts: [String] = []
    stream.feed(region + echo + region) { if case let .text(text) = $0 { texts.append(text) } }
    XCTAssertEqual(texts, ["data 2\r\n"])
    XCTAssertNil(stream.expectedEcho)
    // Not expected: lost with the region.
    var damaged = region
    damaged.insert(contentsOf: echo, at: 20)
    let parsed = events([damaged + region])
    XCTAssertEqual(parsed.regions, 1)
    XCTAssertGreaterThan(parsed.skipped, 0)
  }
}

extension ScreenStreamTests {
  /// What a stream gives with `echo` expected (and a prompt, when asked): its regions, its text, and what was skipped.
  private func parsed(_ bytes: [UInt8], echo: [UInt8], prompt: Bool = false, pieces: Int = 7)
    -> (regions: [ScreenStream.Event], text: String, skipped: Int, left: [UInt8]?)
  {
    var stream = ScreenStream(size: .ultra)
    stream.expectedEcho = echo
    stream.expectsPrompt = prompt
    var got: [ScreenStream.Event] = []
    // In pieces of a few bytes, as a reader gets them.
    var at = 0
    while at < bytes.count {
      stream.feed(bytes[at..<min(at + pieces, bytes.count)]) { got.append($0) }
      at += pieces
    }
    let regions = got.filter { if case .text = $0 { return false } else { return true } }
    let text = got.compactMap { event -> String? in if case let .text(text) = event { return text } else { return nil } }
    return (regions, text.joined(), stream.skipped, stream.expectedEcho)
  }

  /// With the analyzer's USB output full of a big drawing (a waterfall), the shell's echo can land among the drawing's
  /// bytes a few characters at a time: in pieces, in the pixels, the header's numbers, the region's prompt, or two
  /// regions. Taken out wherever they are, the regions come whole, and the echo as text before them, in order.
  func testAnEchoInPiecesIsTakenOut() {
    let pixels: [UInt8] = (0..<48).map { 0x80 + UInt8($0) }  // no byte of the echo among them
    let region = Self.bulk(x: 40, y: 10, width: 8, height: 3, pixels: pixels)
    let echo = Array("data 2\r\n".utf8)
    let reply = Array("-7.9e+01\r\nch> ".utf8)
    func inserted(_ pieces: [(at: Int, text: String)], into bytes: [UInt8]) -> [UInt8] {
      var bytes = bytes
      for piece in pieces.sorted(by: { $0.at > $1.at }) { bytes.insert(contentsOf: Array(piece.text.utf8), at: piece.at) }
      return bytes
    }
    let cases: [(String, [(at: Int, text: String)])] = [
      ("two pieces in the pixels", [(20, "data"), (40, " 2\r\n")]),
      ("a character a piece", Array(zip(stride(from: 16, through: 58, by: 6), "data 2\r\n".map(String.init))).map { ($0.0, $0.1) }),
      ("one in the numbers, the rest in the pixels", [(9, "d"), (30, "ata 2\r\n")]),
      ("the last among its prompt", [(30, "data 2\r"), (region.count - 3, "\n")]),
      ("one in its name", [(2, "d"), (30, "ata 2\r\n")]),
      ("two in its name, apart", [(1, "d"), (4, "a"), (30, "ta 2\r\n")]),
      ("the first as text before it, the next in its name", [(0, "data "), (1, "2"), (30, "\r\n")]),
    ]
    for (name, pieces) in cases {
      let got = parsed(inserted(pieces, into: region) + reply, echo: echo)
      XCTAssertEqual(got.regions, [.bulk(x: 40, y: 10, width: 8, height: 3, pixels: pixels[...])], name)
      XCTAssertEqual(got.text, "data 2\r\n-7.9e+01\r\nch> ", name)
      XCTAssertEqual(got.skipped, 0, name)
      XCTAssertNil(got.left, name)
    }
    // Over two regions, and a first piece as text before them.
    let two = inserted([(25, "ta")], into: region) + inserted([(30, " 2\r\n")], into: region)
    let got = parsed(Array("da".utf8) + two + reply, echo: echo)
    XCTAssertEqual(got.regions.count, 2)
    XCTAssertEqual(got.text, "data 2\r\n-7.9e+01\r\nch> ")
    XCTAssertEqual(got.skipped, 0)
    XCTAssertNil(got.left)
    // Pixels with the echo's bytes in them too: the region still comes, its size right.
    let busy = Self.bulk(x: 40, y: 10, width: 8, height: 3, pixels: Array(repeating: 0x32, count: 48))
    let shredded = inserted([(20, "d"), (26, "a"), (32, "t"), (38, "a"), (44, " "), (50, "2"), (56, "\r"), (60, "\n")], into: busy)
    let approximate = parsed(shredded + reply, echo: echo)
    XCTAssertEqual(approximate.regions.count, 1)
    XCTAssertEqual(approximate.text, "data 2\r\n-7.9e+01\r\nch> ")
    XCTAssertEqual(approximate.skipped, 0)
  }

  /// The shell's prompt after a reply read over the live screen, landed whole in the next region: taken out as text.
  func testAPromptInsideARegionIsTakenOut() {
    let pixels: [UInt8] = (0..<48).map { 0x80 + UInt8($0) }
    var region = Self.bulk(x: 40, y: 10, width: 8, height: 3, pixels: pixels)
    region.insert(contentsOf: Array("ch> ".utf8), at: 30)
    let got = parsed(Array("data 2\r\n-7.9e+01\r\n".utf8) + region, echo: Array("data 2\r\n".utf8), prompt: true)
    XCTAssertEqual(got.regions, [.bulk(x: 40, y: 10, width: 8, height: 3, pixels: pixels[...])])
    XCTAssertEqual(got.text, "data 2\r\n-7.9e+01\r\nch> ")
    XCTAssertEqual(got.skipped, 0)
    // Not expected: the region is lost, as before.
    let lost = parsed(region, echo: [], prompt: false)
    XCTAssertTrue(lost.regions.isEmpty)
    XCTAssertGreaterThan(lost.skipped, 0)
  }
}

extension ScreenStreamTests {
  /// The recorded live screen with a read's echo landing among it a character at a time (as the stand-in analyzer's
  /// --shred-echo has it: one after each piece the drawing writes), at many places and piece sizes: every region
  /// comes whole, nothing is skipped, and the text is the echo and the reply, nothing else.
  func testAnEchoInPiecesAnywhereInARecordedDrawing() throws {
    try onlyOnDemand("corpus")
    let recorded = [UInt8](try Fixture.data("stream.bin.deflate"))
    // A drawing: the recording's regions from its 40th, about 30 KB of them, with nothing between them.
    var regions: [[UInt8]] = []
    var stream = ScreenStream(size: .ultra)
    stream.feed(recorded) { event in
      switch event {
      case let .bulk(x, y, width, height, pixels):
        regions.append(Self.bulk(x: x, y: y, width: width, height: height, pixels: Array(pixels)))
      case let .fill(x, y, width, height, color):
        regions.append(
          Array("fill\r\n".utf8) + Self.le16(x, y, width, height) + [UInt8(color >> 8), UInt8(color & 0xFF)]
            + Array("ch> ".utf8))
      case .text, .capture: break
      }
    }
    var bytes: [UInt8] = []
    var count = 0
    for region in regions.dropFirst(40) {
      bytes += region
      count += 1
      if bytes.count > 30_000 { break }
    }
    let reply = Array("1: dBm 10.000000000 10.000000000 \r\n2: dBm 10.000000000 10.000000000\r\nch> ".utf8)
    for command in ["trace", "data 2", "vbat", "sweep"] {
      let echo = Array((command + "\r\n").utf8)
      // 0: the echo whole, at once; 5, 97, 300, 1021: a character every so many bytes.
      for (piece, feed) in [(0, 1500), (0, 7), (5, 7), (97, 1500), (97, 7), (300, 1500), (1021, 1500)] {
        for first in stride(from: 0, to: 3000, by: feed == 7 ? 61 : piece == 0 ? 11 : 37) {
          // The echo's characters, one after each piece of the drawing from `first` on.
          var shredded: [UInt8] = []
          var at = 0
          var next = first
          for c in echo {
            shredded += bytes[at..<min(next, bytes.count)]
            shredded.append(c)
            at = min(next, bytes.count)
            next += piece
          }
          shredded += bytes[at...]
          var parser = ScreenStream(size: .ultra)
          parser.expectedEcho = echo
          parser.expectsPrompt = true
          var got = 0
          var text = ""
          var i = 0
          let input = shredded + reply + bytes  // and the next sweep's drawing: the stream goes on
          while i < input.count {
            parser.feed(input[i..<min(i + feed, input.count)]) { event in
              if case let .text(t) = event { text += t } else { got += 1 }
            }
            i += feed
          }
          let wanted = String(decoding: echo + reply, as: UTF8.self)
          let name = "\(command): a character every \(piece) bytes from \(first), fed \(feed) at a time"
          XCTAssertEqual(got, 2 * count, "\(name): regions")
          XCTAssertEqual(text, wanted, "\(name): text")
          XCTAssertEqual(parser.skipped, 0, "\(name): skipped")
          if got != 2 * count || text != wanted { return }  // the first failing case is enough
        }
      }
    }
  }
}

extension ScreenStreamTests {
  /// After a region damaged by bytes that aren't the echo (skipped, as ever), the next region's name cut by the echo's
  /// first character: that region is put back whole, and nothing of the damaged one comes as text.
  func testADamagedRegionBeforeACutNameStaysOutOfTheText() {
    let pixels: [UInt8] = (0..<48).map { 0x80 + UInt8($0) }
    var damaged = Self.bulk(x: 40, y: 10, width: 8, height: 3, pixels: pixels)
    damaged.insert(contentsOf: [0xEE, 0xEF], at: 30)  // not the echo
    var cut = Self.bulk(x: 40, y: 20, width: 8, height: 3, pixels: pixels)
    cut.insert(UInt8(ascii: "d"), at: 1)  // "b", "d", "ulk\r\n"
    let input = damaged + cut + Array("ata 2\r\n-7.9e+01\r\nch> ".utf8)
    let got = parsed(input, echo: Array("data 2\r\n".utf8), prompt: true)
    XCTAssertEqual(got.regions, [.bulk(x: 40, y: 20, width: 8, height: 3, pixels: pixels[...])])
    XCTAssertEqual(got.text, "data 2\r\n-7.9e+01\r\nch> ")
    XCTAssertGreaterThan(got.skipped, 0)
    XCTAssertNil(got.left)
  }
}

extension ScreenStreamTests {
  /// A capture sent as a drawing began comes after the drawing's regions: its whole screen as one event (found by its
  /// header), its prompt taken with it, the text after it (a read's reply) as text.
  func testACaptureAfterADrawingComesWhole() throws {
    let capture = [UInt8](try Fixture.data("capture-rle.bin"))
    let region = Self.bulk(x: 100, y: 50, width: 2, height: 1, pixels: [1, 2, 3, 4])
    let after = Array("data 2\r\n-5.0e+01\r\nch> ".utf8)
    let bytes = region + region + capture + Array("ch> ".utf8) + after
    for size in [bytes.count, 1, 7, 4096] {  // in one piece, a byte at a time, in pieces that cut its header
      var stream = ScreenStream(size: .ultra)
      stream.expectsCapture = true
      var regions = 0
      var captures: [[UInt8]] = []
      var text = ""
      var at = 0
      while at < bytes.count {
        stream.feed(bytes[at..<min(at + size, bytes.count)]) { event in
          switch event {
          case .fill, .bulk: regions += 1
          case let .capture(body): captures.append(body)
          case let .text(piece): text += piece
          }
        }
        at += size
      }
      XCTAssertEqual(regions, 2, "pieces of \(size)")
      XCTAssertEqual(captures, [capture], "pieces of \(size): the capture whole, once")
      XCTAssertEqual(text, String(decoding: after, as: UTF8.self), "pieces of \(size): its prompt not in the text")
      XCTAssertFalse(stream.expectsCapture, "taken: not looked for any more")
      XCTAssertEqual(stream.skipped, 0)
    }
  }

  /// Not expected, a capture's bytes are no region: nothing of them drawn. Expected, it draws the whole screen.
  func testACaptureOnlyWhenExpected() throws {
    let capture = [UInt8](try Fixture.data("capture-rle.bin"))
    var stream = ScreenStream(size: .ultra)
    var captures = 0
    stream.feed(capture + Array("ch> ".utf8)) { event in if case .capture = event { captures += 1 } }
    XCTAssertEqual(captures, 0)
    let screen = Framebuffer(size: .ultra)
    var expecting = ScreenStream(size: .ultra)
    expecting.expectsCapture = true
    expecting.feed(capture + Array("ch> ".utf8)) { screen.apply($0) }
    let whole = Framebuffer(size: .ultra)
    try Capture.apply(Data(capture), to: whole)
    XCTAssertEqual(screen.snapshot().pixels, whole.snapshot().pixels, "drawn as the capture itself")
  }
}

extension ScreenStreamTests {
  /// Case 9 of live-check, without its timing: a picture asked while a capture sent with a drawing is on its way arms
  /// its own. The first one's screen and the next drawing's first region come in one piece, so the armed one goes with
  /// that drawing as the first is taken. The picture is the armed one's screen, seen whole. Taken for the armed one, the
  /// first had the stream stop looking for captures before the armed one went, its screen came unseen, and the picture
  /// waited its time out and captured the paused way (12.1 s, about one run in six).
  func testACaptureArmedWhileAnotherIsOnItsWayIsTheOneSeen() throws {
    let capture = [UInt8](try Fixture.data("capture-rle.bin")) + Array("ch> ".utf8)
    let opening = Self.bulk(x: 0, y: 0, width: 2, height: 1, pixels: [1, 2, 3, 4])  // a drawing's first region
    let more = Self.bulk(x: 100, y: 50, width: 2, height: 1, pixels: [5, 6, 7, 8])
    var stream = ScreenStream(size: .ultra)
    var captures = LiveCaptures()
    var drawing = 2
    var sentWith: [Int] = []
    var seen = 0
    // As the session's `draw`: a drawing's first region sends the armed one, and a capture's screen is the armed one's
    // or one sent before it was armed.
    func feed(_ bytes: [UInt8]) {
      stream.feed(bytes) { event in
        switch event {
        case let .bulk(x, y, _, _, _) where x == 0 && y == 0:
          drawing += 1
          if captures.goes(with: drawing) {
            captures.sent()
            sentWith.append(drawing)
          }
        case .capture:
          seen += 1
          captures.arrived()
        default: break
        }
      }
      if captures.takeLookAgain() { stream.expectsCapture = true }
    }

    // The live screen back on: one armed, sent with drawing 2, its screen on its way.
    captures.arm(after: 1)
    stream.expectsCapture = true
    captures.sent()
    // The picture asked, the copy showing sweeps: its own armed, to go with the next drawing.
    captures.arm(after: drawing)
    stream.expectsCapture = true

    feed(capture + opening)  // the first one's screen, and drawing 3's first region with it
    XCTAssertEqual(sentWith, [3], "the armed one went with drawing 3")
    XCTAssertFalse(captures.came, "the first one's screen isn't the picture's")
    XCTAssertTrue(stream.expectsCapture, "the armed one's screen looked for")

    feed(more + capture)  // the rest of drawing 3, then the armed one's screen after it
    XCTAssertEqual(seen, 2, "both screens seen whole")
    XCTAssertTrue(captures.came, "the picture's screen came")
    XCTAssertEqual(stream.skipped, 0)
  }
}

extension ScreenStreamTests {
  /// A keypad's value line, typed into on a tinySA Ultra+ ZS406 (v1.4-345): FREQUENCY › CENTER's keypad open, 4 then
  /// 5 touched on it, the live screen recorded from `refresh on` to `refresh off`. Drawn over the screen it showed
  /// before, the recording gives the screen it showed after, pixel for pixel. The firmware clears the line around each
  /// digit and after the last with fills 32 rows tall from 4 rows below the line's top (ui.c draw_numeric_input), so
  /// they run 4 rows past the screen's bottom and its LCD clips them. Up to 1.6.4 they were taken for headers that
  /// don't fit the screen and dropped, and the keypad's range ("0 Hz to 12.072GHz") stayed behind the digits.
  func testAKeypadsValueLineIsClearedPastItsDigits() throws {
    let screen = Framebuffer(size: .ultra)
    let before = try Fixture.screen("screen-keypad-center.png")
    screen.bulk(x: 0, y: 0, width: 480, height: 320, pixels: Self.rgb565(before))
    var stream = ScreenStream(size: .ultra)
    var fills: [ScreenStream.Event] = []
    stream.feed(try Fixture.data("stream-keypad-v1.4-345.bin")) { event in
      screen.apply(event)
      if case let .fill(_, y, _, _, _) = event, y == 292 { fills.append(event) }
    }
    XCTAssertEqual(stream.skipped, 0)
    XCTAssertEqual(fills.count, 5, "every fill of the value line")
    for fill in fills {
      guard case let .fill(x, y, width, height, _) = fill else { continue }
      XCTAssertEqual(y + height, 320, "clipped at the bottom: \(x), \(y), \(width), \(height)")
    }
    let after = try Fixture.screen("screen-keypad-center-45.png")
    let drawn = Self.rgb565(screen.snapshot())
    let shown = Self.rgb565(after)
    var wrong: [(x: Int, y: Int)] = []
    for i in stride(from: 0, to: drawn.count, by: 2) where drawn[i] != shown[i] || drawn[i + 1] != shown[i + 1] {
      wrong.append((i / 2 % 480, i / 2 / 480))
    }
    let first = wrong.first.map { "\($0.x), \($0.y)" } ?? ""
    XCTAssertEqual(wrong.count, 0, "pixels unlike the tinySA's, the first at \(first)")
  }

  /// Only what the firmware sends past the screen's edge is a region: a fill whose top left is on the screen, 4 rows
  /// past its bottom at most, clipped to it. A fill further past it, one past the right edge, or a bulk past any edge
  /// isn't one, as before: the numbers of a header an echo's characters landed among can say anything.
  func testOnlyTheFillsTheFirmwareSendsPastTheEdgeAreRegions() {
    func fill(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> [UInt8] {
      Array("fill\r\n".utf8) + Self.le16(x, y, width, height) + [0xFF, 0xFF] + Array("ch> ".utf8)
    }
    var stream = ScreenStream(size: .ultra)
    var regions: [ScreenStream.Event] = []
    stream.feed(fill(64, 292, 415, 32)) { regions.append($0) }
    XCTAssertEqual(regions, [.fill(x: 64, y: 292, width: 415, height: 28, color: 0xFFFF)])
    XCTAssertEqual(stream.skipped, 0)
    var original = ScreenStream(size: .basic)  // the original tinySA's screen, 240 rows: the line's fills from 212
    regions = []
    original.feed(fill(64, 212, 255, 32)) { regions.append($0) }
    XCTAssertEqual(regions, [.fill(x: 64, y: 212, width: 255, height: 28, color: 0xFFFF)])
    for (x, y, width, height) in [(64, 292, 415, 33), (64, 320, 415, 4), (470, 0, 20, 1), (-1, 292, 415, 32)] {
      XCTAssertEqual(events([fill(x, y, width, height)]).regions, 0, "fill \(x), \(y), \(width), \(height)")
    }
    let bulk = Self.bulk(x: 66, y: 300, width: 2, height: 22, pixels: Array(repeating: 0, count: 88))
    XCTAssertEqual(events([bulk]).regions, 0, "a bulk past the bottom")
  }

  /// A screen's pixels as the tinySA sends them, RGB565 high byte first (each colour's top bits: the same whichever
  /// way a picture spread the tinySA's colours out to 8 bits).
  static func rgb565(_ screen: Snapshot) -> [UInt8] {
    screen.pixels.flatMap { pixel -> [UInt8] in
      let (r, g, b) = Snapshot.rgb(pixel)
      let colour = UInt16(r >> 3) << 11 | UInt16(g >> 2) << 5 | UInt16(b >> 3)
      return [UInt8(colour >> 8), UInt8(colour & 0xFF)]
    }
  }
}
