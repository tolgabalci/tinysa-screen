import AppKit
import TinySAKit

/// The analyzer's picture made ready for the window: in the window's colour space and Core Animation's own layout
/// (four bytes a pixel, blue, green, red and alpha, alpha premultiplied, little-endian), so Core Animation shows it as
/// it is. Given the picture as the app makes it (sRGB, red, green, blue and one unused byte, `Snapshot.image`), Core
/// Animation matched every pixel's colour to the display on the main thread as it showed each frame, 2 to 2.8% of a core
/// all the time. A screen of the analyzer's has 18 to 53 colours, so each colour is matched once, by Core Graphics, and
/// kept, and every pixel takes its colour from that table. The same matching, done once a colour instead of once a
/// pixel a frame. With black clear (`ScreenView.blackIsClear`), a pixel under `floor` in red, green and blue is clear.
/// In the light look (`light`) the same table has the picture in light colours (`LightPicture`), so a frame costs the
/// table's lookups there too, and finding the waterfall and the menu (`ScreenParts`).
/// Used from one thread at a time.
final class WindowPicture {
  /// The colour space the table matches to.
  private var space: CGColorSpace?
  /// Each colour as it came (red the lowest byte, the part of the screen it's for the highest, `empty` where none), and
  /// its pixel in `space`: a table of `size`
  /// places, found by a hash of the colour, the next place where that's taken. A dictionary's lookups made a frame
  /// take 1.5 ms, more than the matching it spares.
  private static let size = 4096
  private static let empty = UInt32.max
  private let keys = UnsafeMutablePointer<UInt32>.allocate(capacity: size)
  private let values = UnsafeMutablePointer<UInt32>.allocate(capacity: size)
  private(set) var colours = 0

  init() { keys.initialize(repeating: Self.empty, count: Self.size) }
  deinit {
    keys.deallocate()
    values.deallocate()
  }

  /// Where colour `colour` is in the table, or where it would go.
  @inline(__always) private func place(_ colour: UInt32) -> Int {
    var i = Int((colour &* 2_654_435_761) >> 20) & (Self.size - 1)
    while keys[i] != Self.empty && keys[i] != colour { i = (i + 1) & (Self.size - 1) }
    return i
  }

  /// What a colour is drawn in, the highest byte of its place in the table: as it is, or in the light look's colours
  /// for the graph and its words, or for the waterfall.
  private enum Inks: UInt32 { case own, light, waterfall }

  /// `image` for a window whose colour space is `space`, its black clear under `floor` where `clear` (0: pure black
  /// alone). `light`: in light colours, its menus and keypads as they are, black words too. Nil for a picture of another
  /// layout or of many colours, which Core Animation then matches as before.
  func picture(_ image: CGImage, in space: CGColorSpace, clear: Bool, floor: UInt8, light: Bool = false) -> CGImage? {
    // A program's picture can be a PNG of any kind (with alpha, 24 bits, a palette). In the light look it's drawn into
    // this layout first, since Core Animation would show its own dark colours.
    let image = light && !Self.plain(image) ? Snapshot(image)?.image() ?? image : image
    guard Self.plain(image), let from = image.colorSpace, let data = image.dataProvider?.data,
      let bytes = CFDataGetBytePtr(data)
    else { return nil }
    let count = image.bytesPerRow / 4 * image.height
    guard count > 0, CFDataGetLength(data) >= count * 4 else { return nil }
    if self.space != space {
      self.space = space
      keys.update(repeating: Self.empty, count: Self.size)
      colours = 0
    }
    let pixels = UnsafeRawPointer(bytes).assumingMemoryBound(to: UInt32.self)
    let to = UnsafeMutablePointer<UInt32>.allocate(capacity: count)
    let level = UInt32(floor)
    var fresh: [UInt32] = []
    // Pixels from the table, the colours not in it yet gathered to be matched together.
    func fill(_ range: Range<Int>, _ inks: Inks, clear: Bool) {
      let part = inks.rawValue << 24
      var lastIn = Self.empty
      var lastOut = UInt32(0)
      for i in range {
        let colour = pixels[i] & 0x00FF_FFFF
        if colour != lastIn {
          lastIn = colour
          let dark =
            clear
            && (floor == 0
              ? colour == 0 : colour & 0xFF < level && colour >> 8 & 0xFF < level && colour >> 16 & 0xFF < level)
          if dark {
            lastOut = 0
          } else {
            let at = place(colour | part)
            if keys[at] == colour | part {
              lastOut = values[at]
            } else {
              guard colours < Self.size / 2 else { return }  // many colours: given up below, the table never full
              keys[at] = colour | part  // taken now, matched below
              values[at] = 0
              colours += 1
              fresh.append(colour | part)
              lastOut = 0
            }
          }
        }
        to[i] = lastOut
      }
    }
    let row = image.bytesPerRow / 4
    let parts = light ? Self.parts(of: pixels, width: image.width, height: image.height, row: row) : nil
    // The whole picture, its parts each in their own colours.
    func fillAll() {
      guard let parts else { return fill(0..<count, .own, clear: clear) }
      for y in 0..<image.height {
        let start = y * row
        let left = parts.waterfall.contains(y) ? parts.left : image.width
        fill(start..<start + left, .light, clear: clear)
        fill(start + left..<start + image.width, .waterfall, clear: clear)
        fill(start + image.width..<start + row, .own, clear: clear)
      }
      for plate in parts.plates {
        for y in plate.rows {
          fill(y * row + plate.columns.lowerBound..<y * row + plate.columns.upperBound, .own, clear: false)
        }
      }
    }
    fillAll()
    if !fresh.isEmpty {
      guard colours < Self.size / 2, match(fresh, from: from, to: space) else {
        to.deallocate()
        keys.update(repeating: Self.empty, count: Self.size)  // many colours, a picture of another kind: as before
        colours = 0
        return nil
      }
      fillAll()
    }
    guard
      let provider = CGDataProvider(
        dataInfo: nil, data: to, size: count * 4, releaseData: { _, data, _ in data.deallocate() })
    else {
      to.deallocate()
      return nil
    }
    return CGImage(
      width: image.width, height: image.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: image.bytesPerRow,
      space: space,
      bitmapInfo: CGBitmapInfo(
        rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  /// Whether a picture has the app's own layout, as `Snapshot.image` makes it.
  private static func plain(_ image: CGImage) -> Bool {
    image.bitsPerPixel == 32 && image.bitsPerComponent == 8 && image.alphaInfo == .noneSkipLast
      && (image.byteOrderInfo == .order32Big || image.byteOrderInfo == .orderDefault) && image.bytesPerRow % 4 == 0
      && image.colorSpace?.model == .rgb
  }

  /// The parts of the screen the light look draws in colours of their own.
  private static func parts(of pixels: UnsafePointer<UInt32>, width: Int, height: Int, row: Int) -> ScreenParts {
    let tight = [UInt32](unsafeUninitializedCapacity: width * height) { to, count in
      for y in 0..<height { (to.baseAddress! + y * width).initialize(from: pixels + y * row, count: width) }
      count = width * height
    }
    return ScreenParts(of: Snapshot(width: width, height: height, pixels: tight))
  }

  /// A colour of the picture's in the inks its part of the screen has, its opacity in the highest byte.
  private static func inked(_ key: UInt32) -> UInt32 {
    let c: LightPicture.RGB = (Double(key & 0xFF) / 255, Double(key >> 8 & 0xFF) / 255, Double(key >> 16 & 0xFF) / 255)
    var (out, opacity) = (c, 1.0)
    switch Inks(rawValue: key >> 24) {
    case .light: out = LightPicture.ink(c)
    case .waterfall: (out, opacity) = LightPicture.waterfall(c)
    default: return key | 0xFF00_0000
    }
    func byte(_ v: Double) -> UInt32 { UInt32((max(0, min(1, v)) * 255).rounded()) }
    return byte(out.r) | byte(out.g) << 8 | byte(out.b) << 16 | byte(opacity) << 24
  }

  /// `colours`, each as it came in `from` with its part of the screen, in that part's inks and matched to `to` by Core Graphics, as it draws a picture in one into the
  /// other: a row of them drawn into a row of `to`'s, in the layout the window's pictures take.
  private func match(_ colours: [UInt32], from: CGColorSpace, to: CGColorSpace) -> Bool {
    let n = colours.count
    var row = colours.map(Self.inked)  // red, green and blue, as the picture has them, and how opaque each is
    guard
      let source = row.withUnsafeMutableBytes({ raw -> CGImage? in
        guard let provider = CGDataProvider(data: Data(raw) as CFData) else { return nil }
        return CGImage(
          width: n, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: from,
          bitmapInfo: CGBitmapInfo(
            rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
          provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
      }),
      let context = CGContext(
        data: nil, width: n, height: 1, bitsPerComponent: 8, bytesPerRow: n * 4, space: to,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
      let out = context.data
    else { return false }
    context.interpolationQuality = .none
    context.setBlendMode(.copy)
    context.draw(source, in: CGRect(x: 0, y: 0, width: n, height: 1))
    let matched = out.bindMemory(to: UInt32.self, capacity: n)
    for i in 0..<n {
      let opacity = row[i] >> 24
      func part(_ shift: UInt32) -> UInt32 { (((matched[i] >> shift) & 0xFF) * opacity + 127) / 255 }
      values[place(colours[i])] = part(0) | part(8) << 8 | part(16) << 16 | opacity << 24  // premultiplied
    }
    return true
  }
}
