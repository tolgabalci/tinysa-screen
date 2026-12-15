import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture of one scene's labels as a method placed them: the graph, the held line, the analyzer's words, the tops
/// (labelled in white, others grey), labels leaving dashed, each label's box (whole in green, smaller in orange) and
/// its arrow, its number inside.
enum Picture {
  static func save(_ scene: Scene, placed: [Placed], taken: [Rules.Taken], to url: URL, title: String) {
    let width = Int(scene.bounds.maxX + 20)
    let height = Int(scene.bounds.maxY + 40)
    guard
      let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return }
    // Top-down, as the scene's coordinates.
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setStrokeColor(CGColor(red: 0.3, green: 0.3, blue: 0.3, alpha: 1))
    ctx.stroke(scene.bounds)
    ctx.setStrokeColor(CGColor(red: 0, green: 0.8, blue: 0.9, alpha: 1))
    ctx.setLineWidth(2)
    var first = true
    for p in scene.trace {
      guard let p else {
        first = true
        continue
      }
      if first { ctx.move(to: p) } else { ctx.addLine(to: p) }
      first = false
    }
    ctx.strokePath()
    ctx.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.2, alpha: 0.6))
    for w in scene.words { ctx.fill(w) }
    ctx.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
    for o in scene.others { ctx.fillEllipse(in: CGRect(x: o.x - 4, y: o.y - 4, width: 8, height: 8)) }
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    for t in scene.tops { ctx.fillEllipse(in: CGRect(x: t.x - 5, y: t.y - 5, width: 10, height: 10)) }
    ctx.setLineDash(phase: 0, lengths: [6, 4])
    ctx.setStrokeColor(CGColor(red: 0.6, green: 0.6, blue: 0.6, alpha: 1))
    for t in taken {
      ctx.stroke(t.rect)
      if let a = t.arrow {
        ctx.move(to: a.from)
        ctx.addLine(to: a.to)
        ctx.strokePath()
      }
    }
    ctx.setLineDash(phase: 0, lengths: [])
    for (k, p) in placed.enumerated() {
      let color =
        p.form == 0 ? CGColor(red: 0.2, green: 0.9, blue: 0.3, alpha: 1) : CGColor(red: 1, green: 0.6, blue: 0.1, alpha: 1)
      ctx.setStrokeColor(color)
      ctx.setLineWidth(2)
      ctx.stroke(p.rect)
      if let s = p.start {
        ctx.move(to: s)
        ctx.addLine(to: scene.tops[k])
        ctx.strokePath()
      }
      let label = "\(scene.peaks[k].number)" + (p.form > 0 ? " f\(p.form)" : "")
      text(ctx, label, at: CGPoint(x: p.rect.midX, y: p.rect.midY), color: color, height: height)
    }
    text(ctx, title, at: CGPoint(x: CGFloat(width) / 2, y: CGFloat(height) - 18), color: CGColor(red: 1, green: 1, blue: 1, alpha: 1), height: height)
    guard let image = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return }
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
  }

  static func text(_ ctx: CGContext, _ string: String, at point: CGPoint, color: CGColor, height: Int) {
    let attributes: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Menlo" as CFString, 18, nil),
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
    let bounds = CTLineGetBoundsWithOptions(line, [])
    ctx.saveGState()
    ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    ctx.textPosition = CGPoint(x: point.x - bounds.width / 2, y: point.y + bounds.height / 3)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
  }
}
