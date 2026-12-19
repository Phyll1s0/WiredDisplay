import AppKit

let directory = CommandLine.arguments[1]
let wireless = CommandLine.arguments.last == "MirrorZoom"
try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
for dim in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let side = dim * scale
    let img = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: img)!
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: CGFloat(side) / 1024, y: CGFloat(side) / 1024)
    let shape = NSBezierPath(
      roundedRect: NSRect(x: 90, y: 90, width: 844, height: 844), xRadius: 201, yRadius: 201)
    NSGradient(
      starting: NSColor(srgbRed: 0.08, green: 0.21, blue: 0.30, alpha: 1),
      ending: NSColor(srgbRed: 0.02, green: 0.04, blue: 0.12, alpha: 1))!.draw(
        in: shape, angle: 260)
    let config = NSImage.SymbolConfiguration(pointSize: 410, weight: .medium).applying(
      .init(paletteColors: [.white, NSColor(srgbRed: 0.33, green: 0.96, blue: 0.77, alpha: 1)]))
    let im = NSImage(
      systemSymbolName: wireless
        ? "arrow.up.left.and.arrow.down.right.rectangle" : "macbook.and.iphone",
      accessibilityDescription: nil)!
      .withSymbolConfiguration(config)!
    let h = 650 * im.size.height / im.size.width
    im.draw(in: NSRect(x: 187, y: 512 - h / 2, width: 650, height: h))
    ctx.flushGraphics()
    try img.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "\(directory)/icon_\(dim)x\(dim)\(scale==1 ? "" : "@2x").png"))
  }
}
