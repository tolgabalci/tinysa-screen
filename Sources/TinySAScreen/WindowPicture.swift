import AppKit

/// The analyzer's picture made ready for the window: in the window's colour space and Core Animation's own layout
/// (four bytes a pixel, blue, green, red and alpha, alpha premultiplied, little-endian), so Core Animation shows it as
/// it is. Given the picture as the app makes it (sRGB, red, green, blue and one unused byte, `Snapshot.image`), Core
/// Animation matched every pixel's colour to the display on the main thread as it showed each frame, 2 to 2.8% of a core
/// all the time. A screen of the analyzer's has 18 to 53 colours, so each colour is matched once, by Core Graphics, and
/// kept, and every pixel takes its colour from that table. The same matching, done once a colour instead of once a
/// pixel a frame. With black clear (`ScreenView.blackIsClear`), a pixel under `floor` in red, green and blue is clear.
/// Used from one thread at a time.
final class WindowPicture {
  /// The colour space the table matches to.
  private var space: CGColorSpace?
  /// Each colour as it came (red the lowest byte, `empty` where none), and its pixel in `space`: a table of `size`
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

  /// `image` for a window whose colour space is `space`, its black clear under `floor` where `clear` (0: pure black
  /// alone). Nil for a picture of another layout, which Core Animation then matches as before.
  func picture(_ image: CGImage, in space: CGColorSpace, clear: Bool, floor: UInt8) -> CGImage? {
    guard image.bitsPerPixel == 32, image.bitsPerComponent == 8, image.alphaInfo == .noneSkipLast,
      image.byteOrderInfo == .order32Big || image.byteOrderInfo == .orderDefault, image.bytesPerRow % 4 == 0,
      let from = image.colorSpace, from.model == .rgb, let data = image.dataProvider?.data,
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
    // Every pixel from the table, the colours not in it yet gathered and matched together, then those pixels again.
    func fill() -> [UInt32] {
      var fresh: [UInt32] = []
      var lastIn = Self.empty
      var lastOut = UInt32(0)
      for i in 0..<count {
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
            let at = place(colour)
            if keys[at] == colour {
              lastOut = values[at]
            } else {
              keys[at] = colour  // taken now, matched below
              values[at] = 0
              colours += 1
              fresh.append(colour)
              lastOut = 0
            }
          }
        }
        to[i] = lastOut
      }
      return fresh
    }
    let fresh = fill()
    if !fresh.isEmpty {
      guard colours < Self.size / 2, match(fresh, from: from, to: space) else {
        to.deallocate()
        keys.update(repeating: Self.empty, count: Self.size)  // many colours, a picture of another kind: as before
        colours = 0
        return nil
      }
      _ = fill()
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

  /// `colours`, each as it came in `from`, matched to `to` by Core Graphics, as it draws a picture in one into the
  /// other: a row of them drawn into a row of `to`'s, in the layout the window's pictures take.
  private func match(_ colours: [UInt32], from: CGColorSpace, to: CGColorSpace) -> Bool {
    let n = colours.count
    var row = colours.map { $0 | 0xFF00_0000 }  // red, green, blue and an unused byte, as the picture has them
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
    for i in 0..<n { values[place(colours[i])] = matched[i] | 0xFF00_0000 }
    return true
  }
}
