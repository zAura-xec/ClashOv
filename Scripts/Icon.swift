import AppKit

let dir = URL(fileURLWithPath: ".build/ClashOv.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

func ink(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(
    srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
    blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw(_ c: CGContext, size: Int) {
  let scale = CGFloat(size) / 1024
  c.translateBy(x: 0, y: CGFloat(size))
  c.scaleBy(x: scale, y: -scale)
  let space = CGColorSpace(name: CGColorSpace.sRGB)!
  func fill(_ path: CGPath, _ colors: [CGColor], _ start: CGPoint, _ end: CGPoint) {
    c.saveGState()
    c.addPath(path)
    c.clip()
    let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
    c.drawLinearGradient(
      gradient, start: start, end: end,
      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.restoreGState()
  }
  func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
  // Continuous corners, built from four identical quadrants.
  let tile = CGMutablePath()
  tile.move(to: point(512, 100))
  for i in 0..<4 {
    let t = CGAffineTransform(translationX: 512, y: 512).rotated(by: CGFloat(i) * .pi / 2)
    tile.addLine(to: point(101, -412).applying(t))
    tile.addCurve(
      to: point(412, -101).applying(t), control1: point(345, -412).applying(t),
      control2: point(412, -345).applying(t))
  }
  tile.closeSubpath()
  c.saveGState()
  c.setShadow(
    offset: CGSize(width: 0, height: -14 * scale), blur: 24 * scale, color: ink(0x091b49, 0.26))
  c.addPath(tile)
  c.setFillColor(ink(0x134ee0))
  c.fillPath()
  c.restoreGState()
  fill(tile, [ink(0x36deff), ink(0x0086ff), ink(0x2234d6)], point(275, 95), point(720, 916))
  c.addPath(tile)
  c.clip()
  func glow(_ origin: CGPoint, _ radius: CGFloat, _ color: Int, _ opacity: CGFloat) {
    let g = CGGradient(
      colorsSpace: space, colors: [ink(color, opacity), ink(color, 0)] as CFArray, locations: nil)!
    c.drawRadialGradient(
      g, startCenter: origin, startRadius: 0, endCenter: origin, endRadius: radius, options: [])
  }
  glow(point(785, 190), 485, 0x516bff, 0.75)
  glow(point(194, 750), 430, 0x00cfff, 0.52)
  glow(point(860, 880), 390, 0x5522ed, 0.54)
  if size >= 64 {
    c.addPath(tile)
    c.setStrokeColor(ink(0xffffff, 0.36))
    c.setLineWidth(10)
    c.strokePath()
  }

  // Fold a single lightning ribbon, with rotationally symmetric tips.
  let wing = CGMutablePath()
  wing.move(to: point(211, 671))
  wing.addLine(to: point(384, 370))
  wing.addQuadCurve(to: point(463, 350), control: point(413, 320))
  wing.addLine(to: point(547, 402))
  wing.addLine(to: point(462, 537))
  wing.addQuadCurve(to: point(428, 571), control: point(449, 557))
  wing.addLine(to: point(232, 693))
  wing.addQuadCurve(to: point(211, 671), control: point(195, 714))
  wing.closeSubpath()
  var flip = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1024, ty: 1024)
  let opposite = wing.copy(using: &flip)!
  let fold = CGMutablePath()
  fold.move(to: point(463, 350))
  fold.addLine(to: point(670, 477))
  fold.addLine(to: point(561, 674))
  fold.addLine(to: point(354, 547))
  fold.closeSubpath()
  c.saveGState()
  c.setShadow(
    offset: CGSize(width: 0, height: -22 * scale), blur: 32 * scale, color: ink(0x00249f, 0.46))
  c.beginTransparencyLayer(auxiliaryInfo: nil)
  fill(fold, [ink(0x409eff), ink(0xc2fbff), ink(0x58d6ff)], point(435, 469), point(589, 555))
  fill(wing, [ink(0xffffff), ink(0xe1faff)], point(412, 345), point(276, 670))
  fill(opposite, [ink(0xffffff), ink(0xe1faff)], point(752, 350), point(612, 679))
  c.endTransparencyLayer()
  c.restoreGState()
}

for width in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let size = width * scale
    let c = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    draw(c, size: size)
    let bitmap = NSBitmapImageRep(cgImage: c.makeImage()!)
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent("icon_\(width)x\(width)\(scale==2 ? "@2x":"").png"))
  }
}
