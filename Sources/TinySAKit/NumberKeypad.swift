import CoreGraphics
import Foundation

/// The tinySA Ultra's number keypad (`ScreenState.numberKeypad`: a value being typed), read from its picture: which
/// keys its right column has, so a value typed on the Mac's keyboard is checked against them, and its keys' glyphs.
/// Those are the very bitmaps its firmware draws a typed value with on the line below the keys (v1.4-345's
/// draw_keypad_button and draw_numeric_input draw both with its 16 × 22 number font), so a value typed on the Mac is
/// shown in its place and its look (`overlay`), whatever the analyzer's colours.
///
/// The console's `text VALUE` sets an open keypad's value as its own unit or ×1 key would and closes the keypad: the
/// firmware fills the keypad's buffer, sets the value (`set_numeric_value`, as the keypad's own keys do: a value out of
/// range does what it does there) and its keypad loop ends (`remote_text`). It came in v1.4-105, waiting for the sweep
/// thread then, which sits in the keypad's loop. It runs in the shell's own thread and closes the keypad from v1.4-107,
/// and is the same from v1.4-109 to v1.4-345 but for v1.4-231, which keeps an argument over 13 characters from
/// overrunning the buffer. Sent with no keypad open it sets the last keypad's value all the same, and the next keypad
/// opened closes at once, unset: so the window sends it only while a number keypad shows.
public struct NumberKeypad: Equatable, Sendable {
  /// The number keypads, by the keys in their right column (v1.4-345's keypads_* tables). Every one has 0 to 9, the
  /// period and the erase key in its first three columns (SCALE has 1, 2, 5, 10, 20, 50, 100, 200 and 500 for 1 to 9)
  /// and ×1 at the bottom right (ENT on the plain ones, which sets the value the same way).
  public enum Layout: String, Equatable, Sendable, CaseIterable {
    /// G, M and k: frequencies (START, STOP, CENTER, SPAN, a marker's, a band's).
    case frequency
    /// µ, m and −: levels (REF LEVEL, ACTUAL POWER, a trigger's, OUTPUT LEVEL, EXT GAIN).
    case level
    /// Three blank keys and ENT: plain numbers (ATTENUATE, SAMPLE DELAY, DECAY, SAMPLE REPEAT).
    case plain
    /// Two blank keys and m: times (SWEEP SECONDS, MARKER TIME).
    case time
    /// n, µ and m, with 1-2-5 steps for keys: SCALE.
    case scale
    /// M, k and −: the frequency correction in parts per billion (PPB).
    case ppb

    /// The suffix the console takes (`my_atof`, `my_atoui`) for a letter typed on this keypad, or nil when it has no
    /// key for it. Case doesn't matter where only one meaning fits: m on a frequency keypad is M (MHz), and on a level
    /// or time keypad it's milli. µ (⌥M), μ and u are micro.
    public func unit(for letter: Character) -> Character? {
      let key: Character
      switch letter {
      case "µ", "μ": key = "u"
      default:
        guard let lower = letter.lowercased().first, letter.isLetter else { return nil }
        key = lower
      }
      switch (self, key) {
      case (.frequency, "k"), (.ppb, "k"): return "k"
      case (.frequency, "m"), (.ppb, "m"): return "M"
      case (.frequency, "g"): return "G"
      case (.level, "m"), (.time, "m"), (.scale, "m"): return "m"
      case (.level, "u"), (.scale, "u"): return "u"
      case (.scale, "n"): return "n"
      default: return nil
      }
    }

    /// Whether it has a minus key (the firmware's KP_MINUS, which turns the sign either way).
    public var hasMinus: Bool { self == .level || self == .ppb }

    /// The key that shows a character, by column and row from the top left: its glyph is the one a typed value is
    /// drawn with.
    func key(for character: Character) -> (column: Int, row: Int)? {
      if character == "." { return (1, 3) }
      if self == .scale {
        let keys: [Character: (Int, Int)] = [
          "0": (0, 3), "1": (0, 2), "2": (1, 2), "5": (2, 2), "n": (3, 0), "u": (3, 1), "m": (3, 2),
        ]
        return keys[character].map { (column: $0.0, row: $0.1) }
      }
      let digits: [Character: (Int, Int)] = [
        "7": (0, 0), "8": (1, 0), "9": (2, 0), "4": (0, 1), "5": (1, 1), "6": (2, 1), "1": (0, 2), "2": (1, 2),
        "3": (2, 2), "0": (0, 3),
      ]
      if let key = digits[character] { return (key.0, key.1) }
      let units: [Character]
      switch self {
      case .frequency: units = ["G", "M", "k"]
      case .level: units = ["u", "m", "-"]
      case .ppb: units = ["M", "k", "-"]
      case .time: units = [" ", " ", "m"]
      case .plain, .scale: units = []
      }
      return units.firstIndex(of: character).map { (3, $0) }
    }
  }

  public let layout: Layout
  /// The glyph of each character its keys show (and any kept from an earlier keypad), as ink: `glyphWidth` ×
  /// `glyphHeight` pixels from the top left, true where the glyph is drawn.
  public let glyphs: [Character: [Bool]]
  /// The value line's colours: its background, and its words (the keypad's name at its left).
  let background: UInt32
  let ink: UInt32

  /// A key's size on the tinySA Ultra's 480 × 320 screen: four columns of 120 pixels, four rows of 72 over the value
  /// line, 32 pixels high (the firmware's KP_WIDTH, KP_HEIGHT and NUM_INPUT_HEIGHT).
  static let keyWidth = 120
  static let keyHeight = 72
  /// The value line's top.
  static let lineTop = 288
  /// A glyph of the number font, and where it sits on its key (centred) and on the value line (the firmware's
  /// draw_numeric_input: from x 64, 4 rows below the line's top).
  public static let glyphWidth = 16
  public static let glyphHeight = 22
  static let glyphOnKey = (x: (keyWidth - glyphWidth) / 2, y: (keyHeight - glyphHeight) / 2)
  static let typedLeft = 64
  static let typedTop = lineTop + 4

  /// The keypad the screen shows, or nil when it shows no number keypad. `known`: glyphs kept from keypads read
  /// before, for characters this one has no key for (SCALE's 3, 4, 6 to 9).
  public static func of(_ screen: Snapshot, known: [Character: [Bool]] = [:]) -> NumberKeypad? {
    guard ScreenState.of(screen) == .numberKeypad else { return nil }
    let right = (0..<3).map { ink(on: screen, column: 3, row: $0) }
    let layout: Layout
    if right.allSatisfy({ $0 == nil }) {
      layout = .plain
    } else if right[0] == nil, right[1] == nil {
      layout = .time
    } else if let third = right[2], third.isBar {
      // µ sits on the line, below the font's top; M reaches it.
      layout = right[0].map { $0.top == glyphOnKey.y } == true ? .ppb : .level
    } else if let first = ink(on: screen, column: 0, row: 0), first.width > glyphWidth + 4 {
      layout = .scale  // "100", three characters of the 10 × 14 font
    } else {
      layout = .frequency
    }
    var glyphs = known
    for character in Array("0123456789.GMkum-n") {
      guard let key = layout.key(for: character), let glyph = glyph(on: screen, column: key.column, row: key.row)
      else { continue }
      glyphs[character] = glyph
    }
    let (background, ink) = lineColours(screen)
    return NumberKeypad(layout: layout, glyphs: glyphs, background: background, ink: ink)
  }

  /// Whether firmware `version` ("v1.4-345", or as the analyzer says it, "tinySA4_v1.4-345-gf38c7d7") takes `text`
  /// into an open keypad from its shell, closing it: v1.4-109 and later, and any later minor or major version. Not
  /// when the version isn't known.
  public static func takesTypedValues(firmware version: String?) -> Bool {
    guard let version, let v = version.range(of: "v", options: .backwards) else { return false }
    let rest = version[v.upperBound...]
    let numbers = rest.split(whereSeparator: { $0 == "." || $0 == "-" }).prefix(3).map {
      Int($0.prefix(while: { $0.isASCII && $0.isNumber })) ?? -1
    }
    guard numbers.count >= 2, numbers[0] >= 0, numbers[1] >= 0 else { return false }
    if numbers[0] != 1 { return numbers[0] > 1 }
    if numbers[1] != 4 { return numbers[1] > 4 }
    return numbers.count == 3 && numbers[2] >= 109
  }

  // MARK: Reading the keys

  /// The ink on a key: how many pixels, and their extent (from the key's top left). Nil on a blank key.
  struct Ink: Equatable {
    var count: Int
    var left: Int
    var right: Int
    var top: Int
    var bottom: Int
    var width: Int { right - left + 1 }
    var height: Int { bottom - top + 1 }
    /// A minus: one short bar, a few rows high.
    var isBar: Bool { height <= 6 && width >= 8 }
  }

  /// A key's face colour: the commonest in it.
  static func face(on screen: Snapshot, column: Int, row: Int) -> UInt32 {
    let x0 = column * keyWidth
    let y0 = row * keyHeight
    var counts: [UInt32: Int] = [:]
    for y in stride(from: y0 + 4, to: y0 + keyHeight - 4, by: 2) {
      for x in stride(from: x0 + 4, to: x0 + keyWidth - 4, by: 2) {
        counts[screen.pixels[y * screen.width + x], default: 0] += 1
      }
    }
    return counts.max { $0.value < $1.value }?.key ?? 0
  }

  /// Whether two colours are far apart: a glyph's ink on a key's face.
  static func far(_ a: UInt32, _ b: UInt32) -> Bool {
    let (r1, g1, b1) = Snapshot.rgb(a)
    let (r2, g2, b2) = Snapshot.rgb(b)
    return abs(Int(r1) - Int(r2)) + abs(Int(g1) - Int(g2)) + abs(Int(b1) - Int(b2)) > 150
  }

  static func ink(on screen: Snapshot, column: Int, row: Int) -> Ink? {
    let face = face(on: screen, column: column, row: row)
    let x0 = column * keyWidth
    let y0 = row * keyHeight
    var found: Ink?
    for y in (y0 + 4)..<(y0 + keyHeight - 4) {
      for x in (x0 + 4)..<(x0 + keyWidth - 4) where far(screen.pixels[y * screen.width + x], face) {
        let (dx, dy) = (x - x0, y - y0)
        if var ink = found {
          ink.count += 1
          ink.left = min(ink.left, dx)
          ink.right = max(ink.right, dx)
          ink.top = min(ink.top, dy)
          ink.bottom = max(ink.bottom, dy)
          found = ink
        } else {
          found = Ink(count: 1, left: dx, right: dx, top: dy, bottom: dy)
        }
      }
    }
    // A stray pixel or two isn't a glyph (the period has 16).
    return (found?.count ?? 0) >= 6 ? found : nil
  }

  /// The glyph a key shows, where the firmware draws it (centred), as ink; nil on a blank key.
  static func glyph(on screen: Snapshot, column: Int, row: Int) -> [Bool]? {
    let face = face(on: screen, column: column, row: row)
    let x0 = column * keyWidth + glyphOnKey.x
    let y0 = row * keyHeight + glyphOnKey.y
    var mask = [Bool](repeating: false, count: glyphWidth * glyphHeight)
    var count = 0
    for y in 0..<glyphHeight {
      for x in 0..<glyphWidth where far(screen.pixels[(y0 + y) * screen.width + x0 + x], face) {
        mask[y * glyphWidth + x] = true
        count += 1
      }
    }
    return count >= 6 ? mask : nil
  }

  /// The value line's background (its commonest colour right of the name) and its words' colour (the commonest of
  /// the others, in the name at its left), black when there are none.
  static func lineColours(_ screen: Snapshot) -> (background: UInt32, ink: UInt32) {
    var counts: [UInt32: Int] = [:]
    for y in stride(from: lineTop + 1, to: screen.height, by: 2) {
      for x in stride(from: typedLeft, to: screen.width, by: 2) {
        counts[screen.pixels[y * screen.width + x], default: 0] += 1
      }
    }
    let background = counts.max { $0.value < $1.value }?.key ?? Snapshot.pixel(r: 255, g: 255, b: 255)
    var words: [UInt32: Int] = [:]
    for y in (lineTop + 1)..<screen.height {
      for x in 0..<typedLeft {
        let pixel = screen.pixels[y * screen.width + x]
        if far(pixel, background) { words[pixel, default: 0] += 1 }
      }
    }
    return (background, words.max { $0.value < $1.value }?.key ?? Snapshot.pixel(r: 0, g: 0, b: 0))
  }

  // MARK: The value typed, drawn

  /// Whether a typed value's every character can be drawn in the keypad's own glyphs.
  public func draws(_ text: String) -> Bool { text.allSatisfy { glyphs[$0] != nil } }

  /// Where each character of a typed value goes on the line, from its left, as the firmware places what's typed
  /// (draw_numeric_input): 2 pixels before each, 12 before each group of three digits counted from the period (or the
  /// end), the minus taken out of the count. A unit letter, which the firmware never draws there (its key ends the
  /// typing), goes after them, 2 pixels on.
  public static func positions(_ text: String) -> [(character: Character, x: Int)] {
    let characters = Array(text)
    let number = characters.prefix { $0.isNumber || $0 == "." || $0 == "-" }
    let period = number.firstIndex(of: ".") ?? number.count
    var groups = (0b00100100100100100 >> (2 - period % 3)) & ~1
    var x = typedLeft
    var placed: [(Character, Int)] = []
    for (i, c) in characters.enumerated() {
      if i < number.count {
        if c == "." {
          groups <<= 4
        } else if c == "-" {
          groups &= ~3
        }
        x += groups & 1 == 1 ? 12 : 2
        groups >>= 1
      } else {
        x += 2
      }
      placed.append((c, x))
      x += glyphWidth
    }
    return placed.map { (character: $0.0, x: $0.1) }
  }

  /// The value line with `text` typed, as a picture the size of the screen (`width` × `height`), clear but for the
  /// line right of the keypad's name: its background, and the value in the keypad's glyphs and the line's ink, where
  /// the firmware would draw it. Laid over the picture, the keypad looks as if typed on. Characters with no glyph are
  /// left out.
  public func overlay(_ text: String, width: Int = 480, height: Int = 320) -> CGImage? {
    guard width >= Self.typedLeft, height > Self.lineTop else { return nil }
    var pixels = [UInt32](repeating: 0, count: width * height)  // clear
    for y in Self.lineTop..<height {
      for x in Self.typedLeft..<width { pixels[y * width + x] = background }
    }
    for (character, left) in Self.positions(text) {
      guard let glyph = glyphs[character] else { continue }
      for gy in 0..<Self.glyphHeight where Self.typedTop + gy < height {
        for gx in 0..<Self.glyphWidth where glyph[gy * Self.glyphWidth + gx] && left + gx < width {
          pixels[(Self.typedTop + gy) * width + left + gx] = ink
        }
      }
    }
    let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
    guard let provider = CGDataProvider(data: data as CFData) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(
        rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }
}

/// A value typed on the Mac's keyboard for the tinySA's open number keypad, kept by the window until Return sends it
/// (`text`): what the keypad's own keys allow, no more. Digits up to the firmware's 12 characters (NUMINPUT_LEN, the
/// period and the minus counted), one period (`,` taken for it), a minus on keypads with one (turning the sign either
/// way, as its key does), and one unit letter last, of those the keypad has (`Layout.unit`). With no unit it's the ×1
/// key's value: 52 on a frequency keypad is 52 Hz.
public struct KeypadEntry: Equatable, Sendable {
  public let layout: NumberKeypad.Layout
  /// What's typed before the unit: digits, a period, a leading minus.
  public private(set) var number = ""
  /// The unit's suffix for the console (k, M, G, m, u, n), or nil.
  public private(set) var unit: Character?
  /// The keypad's own limit (the firmware's NUMINPUT_LEN), and `text`'s with its unit (v1.4-231 on).
  public static let longest = 12

  public init(layout: NumberKeypad.Layout) {
    self.layout = layout
  }

  /// The value as the console takes it ("915M", "-30", "2.5m").
  public var text: String { unit.map { number + String($0) } ?? number }
  public var isEmpty: Bool { number.isEmpty && unit == nil }
  /// What sets it: nil until a digit is typed.
  public var command: String? { number.contains(where: \.isNumber) ? "text " + text : nil }

  /// A character typed: false when the keypad has no key for it, or it can't go there (a 13th character, a second
  /// period, a digit after the unit, a unit before any digit).
  public mutating func type(_ character: Character) -> Bool {
    switch character {
    case "0"..."9":
      guard unit == nil, number.count < Self.longest else { return false }
      number.append(character)
    case ".", ",":
      guard unit == nil, !number.contains("."), number.count < Self.longest else { return false }
      number.append(".")
    case "-":
      guard layout.hasMinus else { return false }
      if number.hasPrefix("-") {
        number.removeFirst()
      } else {
        guard number.count < Self.longest else { return false }
        number.insert("-", at: number.startIndex)
      }
    default:
      guard let suffix = layout.unit(for: character), number.contains(where: \.isNumber) else { return false }
      unit = suffix
    }
    return true
  }

  /// The last character erased (the unit first): false when nothing's typed.
  public mutating func erase() -> Bool {
    if unit != nil {
      unit = nil
    } else if !number.isEmpty {
      number.removeLast()
    } else {
      return false
    }
    return true
  }
}
