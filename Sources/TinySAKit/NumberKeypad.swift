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

    /// What a touch at a pixel of the screen lands on, as the firmware's keypad_apply_touch finds the key: four
    /// columns of 120 pixels, four rows of 72, and the value line below them, which takes no touch.
    public func key(atX x: Int, y: Int) -> Key {
      guard x >= 0, y >= 0, x < 4 * NumberKeypad.keyWidth, y < NumberKeypad.lineTop else { return .none }
      let column = x / NumberKeypad.keyWidth
      let row = y / NumberKeypad.keyHeight
      switch (column, row) {
      case (0, 3): return .characters("0")
      case (1, 3): return .characters(".")
      case (2, 3): return .erase
      case (3, 3): return .unit(nil)
      case (3, _):
        switch (self, row) {
        case (.frequency, 0): return .unit("G")
        case (.frequency, 1), (.ppb, 0): return .unit("M")
        case (.frequency, 2), (.ppb, 1): return .unit("k")
        case (.level, 0), (.scale, 1): return .unit("u")
        case (.level, 1), (.time, 2), (.scale, 2): return .unit("m")
        case (.scale, 0): return .unit("n")
        case (.level, 2), (.ppb, 2): return .characters("-")
        default: return .none
        }
      default:
        let keys = self == .scale ? ["100", "200", "500", "10", "20", "50", "1", "2", "5"] : Array("789456123").map(String.init)
        return .characters(keys[row * 3 + column])
      }
    }
  }

  /// A key of a number keypad, as its firmware takes a touch on it.
  public enum Key: Equatable, Sendable {
    /// A digit, the period or the minus, or SCALE's 10 to 500: the characters it adds to the line.
    case characters(String)
    /// The erase key: the line's last character, or with none the keypad cancelled.
    case erase
    /// A unit key, which ends the typing with its suffix (k, M, G, m, u, n), or ×1 and ENT (nil) with none.
    case unit(Character?)
    /// A blank key, or the value line: nothing.
    case none
  }

  /// What the tinySA's own line holds after a key of its keypad is touched, as its num_keypad_click changes it: digits
  /// up to 12 characters (SCALE's 10 to 500 without that check), one period, the minus turning the sign: nil when the
  /// key closes the keypad (a unit key, ×1 or ENT, the erase key on an empty line).
  public static func after(_ key: Key, on line: String) -> String? {
    var line = line
    let full = line.count >= KeypadEntry.longest
    switch key {
    case .none:
      break
    case .unit:
      return nil
    case .erase:
      if line.isEmpty { return nil }
      line.removeLast()
    case .characters("."):
      if !full, !line.contains(".") { line.append(".") }
    case .characters("-"):
      if full {
        break
      } else if line.hasPrefix("-") {
        line.removeFirst()
      } else {
        line.insert("-", at: line.startIndex)
      }
    case .characters(let digits):
      if digits.count > 1 || !full { line += digits }
    }
    return line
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

  /// The keypad the screen shows, or nil when it shows no number keypad, or one still being drawn (the firmware draws
  /// its keys, then its value line). `known`: glyphs kept from keypads read before, for characters this one has no key
  /// for (SCALE's 3, 4, 6 to 9).
  public static func of(_ screen: Snapshot, known: [Character: [Bool]] = [:]) -> NumberKeypad? {
    guard ScreenState.of(screen) == .numberKeypad, lineDrawn(screen) else { return nil }
    let right = (0..<3).map { Self.ink(on: screen, column: 3, row: $0) }
    let layout: Layout
    if right.allSatisfy({ $0 == nil }) {
      layout = .plain
    } else if right[0] == nil, right[1] == nil {
      layout = .time
    } else if let third = right[2], third.isBar {
      // µ sits on the line, below the font's top; M reaches it.
      layout = right[0].map { $0.top == glyphOnKey.y } == true ? .ppb : .level
    } else if let first = Self.ink(on: screen, column: 0, row: 0), first.width > glyphWidth + 4 {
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

  /// Whether the value line is drawn: most of it one light colour, its background (before, the graph's bottom shows
  /// there, mostly black).
  static func lineDrawn(_ screen: Snapshot) -> Bool {
    var counts: [UInt32: Int] = [:]
    var total = 0
    for y in stride(from: lineTop + 1, to: screen.height, by: 2) {
      for x in stride(from: 0, to: screen.width, by: 2) {
        counts[screen.pixels[y * screen.width + x], default: 0] += 1
        total += 1
      }
    }
    guard let (colour, count) = counts.max(by: { $0.value < $1.value }) else { return false }
    let (r, g, b) = Snapshot.rgb(colour)
    return count * 10 >= total * 7 && r > 150 && g > 150 && b > 150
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

  /// What the tinySA's own value line shows typed, read from the picture in the keypad's glyphs where its
  /// draw_numeric_input puts them: "" when nothing is (its help may show, from x 82 on), nil when the line isn't one
  /// it would draw (half drawn, or not read right). Its name's end, which can reach past x 64, is cleared from y 292
  /// down as typed characters are drawn, so the line is read from there.
  public func typed(on screen: Snapshot) -> String? {
    guard screen.width == 480, screen.height == 320 else { return nil }
    let shapes = glyphs.filter { "0123456789.-".contains($0.key) }
    func inked(_ x: Int, _ y: Int) -> Bool { Self.far(screen.pixels[y * screen.width + x], background) }
    func cell(at left: Int) -> [Bool]? {
      guard left + Self.glyphWidth <= screen.width else { return nil }
      var mask = [Bool](repeating: false, count: Self.glyphWidth * Self.glyphHeight)
      for y in 0..<Self.glyphHeight {
        for x in 0..<Self.glyphWidth { mask[y * Self.glyphWidth + x] = inked(left + x, Self.typedTop + y) }
      }
      return mask
    }
    var text = ""
    var x = Self.typedLeft
    reading: while text.count < KeypadEntry.longest {
      for gap in [2, 12] {
        if let mask = cell(at: x + gap), let match = shapes.first(where: { $0.value == mask }) {
          text.append(match.key)
          x += gap + Self.glyphWidth
          continue reading
        }
      }
      break
    }
    // Drawn there, that alone: the line right of the name as the firmware draws `text`.
    let width = screen.width - Self.typedLeft
    var expected = [Bool](repeating: false, count: width * (screen.height - Self.typedTop))
    for (character, left) in Self.positions(text) {
      guard let glyph = glyphs[character] else { return nil }
      for gy in 0..<Self.glyphHeight {
        for gx in 0..<Self.glyphWidth where glyph[gy * Self.glyphWidth + gx] && left + gx < screen.width {
          expected[gy * width + left + gx - Self.typedLeft] = true
        }
      }
    }
    var same = true
    lines: for y in Self.typedTop..<screen.height {
      let row = (y - Self.typedTop) * width - Self.typedLeft
      for x in Self.typedLeft..<screen.width where inked(x, y) != expected[row + x] {
        same = false
        break lines
      }
    }
    if same { return text }
    // Nothing typed, the help shown: nothing where a first character would go.
    let first = Self.typedLeft..<(Self.typedLeft + 2 + Self.glyphWidth)
    if text.isEmpty, (Self.typedTop..<screen.height).allSatisfy({ y in first.allSatisfy { !inked($0, y) } }) {
      return ""
    }
    return nil
  }

  /// The value line with `text` typed, as a picture the size of the screen (`width` × `height`), clear but for the
  /// line right of the keypad's name, from where the firmware draws typed characters down: its background, and the
  /// value in the keypad's glyphs and the line's ink, where the firmware would draw it. Laid over the picture, the
  /// keypad looks as if typed on. Characters with no glyph are left out.
  public func overlay(_ text: String, width: Int = 480, height: Int = 320) -> CGImage? {
    guard width >= Self.typedLeft, height > Self.typedTop else { return nil }
    var pixels = [UInt32](repeating: 0, count: width * height)  // clear
    for y in Self.typedTop..<height {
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

  /// What the keypad's own line holds (`NumberKeypad.typed`), to go on typing from: nil when it holds what couldn't be
  /// typed here.
  public init?(layout: NumberKeypad.Layout, typed line: String) {
    self.init(layout: layout)
    for character in line where !type(character) { return nil }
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

  /// A key of the keypad clicked: its characters ("7", ".", "-", SCALE's "100") typed, all or none.
  public mutating func click(_ characters: String) -> Bool {
    var after = self
    for character in characters where !after.type(character) { return false }
    self = after
    return true
  }

  /// A unit key clicked (nil: ×1 or ENT): its unit in place of one typed, so `text` is the value it sets. False, and
  /// nothing changed, with no digit typed.
  public mutating func finish(unit: Character?) -> Bool {
    guard number.contains(where: \.isNumber) else { return false }
    self.unit = unit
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
