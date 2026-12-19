import AppKit
import CoreImage
import Metal

/// One pass from the selected window's native backing pixels to the display.
/// A single retained frame lets the user change size while the phone is still.
final class PixelView: NSView {
  let gpu = MTLCreateSystemDefaultDevice()!
  lazy var queue = gpu.makeCommandQueue()!
  lazy var context = CIContext(mtlCommandQueue: queue, options: [.cacheIntermediates: false])
  private let metal = CAMetalLayer()
  private var last: CVPixelBuffer?
  private var area = CGRect.zero
  private let output = CGColorSpace(name: CGColorSpace.sRGB)!
  var mode: Sizing = .fit
  var zoom: CGFloat = 1
  var trim = true
  var sharpen = true
  var flipVertical = false
  var visibleArea: CGRect { trim ? Placement.phone(in: area) : area }
  var pixels: CGSize { visibleArea.size }

  override init(frame: NSRect) {
    super.init(frame: frame)
    metal.device = gpu
    metal.framebufferOnly = false
    metal.pixelFormat = .bgra8Unorm
    metal.colorspace = output
    metal.maximumDrawableCount = 3
    wantsLayer = true
    layer = metal
    layerContentsRedrawPolicy = .duringViewResize
    autoresizingMask = [.width, .height]
  }
  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func layout() {
    super.layout()
    drawFrame()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    drawFrame()
  }
  func display(_ buffer: CVPixelBuffer, content: CGRect) {
    last = buffer
    area = content
    drawFrame()
  }
  func clear() {
    last = nil
    area = .zero
  }
  func drawFrame() {
    guard let last, !area.isEmpty, !isHidden, let w = window, w.isVisible else { return }
    let pixels = convertToBacking(bounds).size
    guard pixels.width > 1, pixels.height > 1 else { return }
    if metal.drawableSize != pixels { metal.drawableSize = pixels }
    let source = CIImage(cvPixelBuffer: last)
    let screen = CGRect(origin: .zero, size: pixels)
    guard
      let image = FrameRenderer.make(
        source: source, area: visibleArea, screen: screen, mode: mode, zoom: zoom, sharp: sharpen,
        flipVertical: flipVertical),
      let cmd = queue.makeCommandBuffer(), let drawable = metal.nextDrawable()
    else { return }
    context.render(
      image, to: drawable.texture, commandBuffer: cmd, bounds: screen, colorSpace: output)
    cmd.present(drawable)
    cmd.commit()
  }
}
