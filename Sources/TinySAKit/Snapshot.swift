import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture of a screen as RGBA pixels: 8 bits a channel, in memory order red, green, blue, alpha, row by row from the
/// top left.
public struct Snapshot: Equatable, Sendable {
  public let width: Int
  public let height: Int
  public var pixels: [UInt32] {
    didSet { found = Found() }
  }
  /// What's worked out from its pixels, once for all who look at the frame (`Graph.find`, `Graph.traceRuns`): each
  /// handler of a recorded frame worked the graph out again, about six times a frame (1.8.0). The snapshot's copies
  /// share it, and it's new as its pixels change.
  private(set) var found = Found()
  /// Taken while the copy of the screen may be stale: the live screen just back after a pause, before its whole capture
  /// landed (`Session`). New labels may stand over the trace drawn at the old levels, so what reads levels from the
  /// picture passes it over (`PeakHold`, tinySA Markers' held trace). Shown and recorded as any other.
  public var levelsMayBeStale = false
  /// Its labels are new, set on the tinySA itself, and its trace is still the one drawn for the labels before, until
  /// the next sweep ends (`OldTraceWatch`). What reads levels takes none from it. What reads the labels alone may, as
  /// they're right. Shown and recorded as any other, and left out of `==` as `floorMaySettle` is.
  public var traceIsOld = false
  /// Taken as the app connected, or just after the attenuation was set (`Session`): the noise floor may stand higher
  /// than it soon will, as AUTO attenuation starts at 30 dB and comes down after a sweep. Once it comes down, what was
  /// held at it goes (`PeakHold`). Left out of `==`, as two pictures of the same pixels are the same sweep's.
  public var floorMaySettle = false

  /// Two pictures are the same by their pixels, whatever has been worked out from them.
  public static func == (a: Snapshot, b: Snapshot) -> Bool {
    a.width == b.width && a.height == b.height && a.levelsMayBeStale == b.levelsMayBeStale && a.pixels == b.pixels
  }

  /// What's been worked out from a snapshot's pixels, from any thread.
  final class Found: @unchecked Sendable {
    private let lock = NSLock()
    private var graph: Graph??
    private var runs: [(graph: Graph, whiteHidesLive: Bool, runs: [(top: Int, bottom: Int)?])] = []

    /// The graph, found once (`Graph.find`).
    func graph(_ find: () -> Graph?) -> Graph? {
      if let known = lock.withLock({ graph }) { return known }
      let found = find()
      lock.withLock { graph = .some(found) }
      return found
    }

    /// A graph's trace runs, found once for it and for `whiteHidesLive` (`Graph.traceRuns`).
    func runs(
      _ graph: Graph, whiteHidesLive: Bool, _ find: () -> [(top: Int, bottom: Int)?]
    ) -> [(top: Int, bottom: Int)?] {
      let known = lock.withLock { runs.first { $0.graph == graph && $0.whiteHidesLive == whiteHidesLive }?.runs }
      if let known { return known }
      let found = find()
      lock.withLock {
        if runs.count >= 4 { runs.removeFirst() }
        runs.append((graph, whiteHidesLive, found))
      }
      return found
    }
  }

  public init(width: Int, height: Int, pixels: [UInt32]) {
    precondition(pixels.count == width * height)
    self.width = width
    self.height = height
    self.pixels = pixels
  }

  /// The pixels of an image (a feeding program's picture), opaque.
  public init?(_ image: CGImage) {
    let width = image.width
    let height = image.height
    guard width > 0, height > 0 else { return nil }
    var pixels = [UInt32](repeating: 0, count: width * height)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard
        let context = CGContext(
          data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
      else { return false }
      context.interpolationQuality = .none
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { return nil }
    let opaque = UInt32(0xFF00_0000).littleEndian
    for i in pixels.indices { pixels[i] |= opaque }
    self.init(width: width, height: height, pixels: pixels)
  }

  /// The red, green and blue of a pixel.
  public func rgb(x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) { Self.rgb(pixels[y * width + x]) }

  static func rgb(_ pixel: UInt32) -> (r: UInt8, g: UInt8, b: UInt8) {
    let value = UInt32(littleEndian: pixel)
    return (UInt8(value & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value >> 16 & 0xFF))
  }

  static func pixel(r: UInt8, g: UInt8, b: UInt8) -> UInt32 {
    (UInt32(r) | UInt32(g) << 8 | UInt32(b) << 16 | 0xFF00_0000).littleEndian
  }

  public func image() -> CGImage? {
    let data = pixels.withUnsafeBufferPointer { Data(buffer: $0) }
    guard let provider = CGDataProvider(data: data as CFData) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  /// The picture as a PNG file's bytes.
  public func png() -> Data? {
    guard let image = image() else { return nil }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
      return nil
    }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
  }
}
