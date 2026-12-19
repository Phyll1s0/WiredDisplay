import CoreImage
import Metal

enum FrameRendererTests {
  static func run() {
    let gpu = MTLCreateSystemDefaultDevice()!
    let queue = gpu.makeCommandQueue()!
    let context = CIContext(mtlCommandQueue: queue, options: [.cacheIntermediates: false])
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let screen = CGRect(x: 0, y: 0, width: 2940, height: 1912)
    let surface = CGRect(x: 0, y: 0, width: 2048, height: 2048)
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: Int(screen.width), height: Int(screen.height),
      mipmapped: false)
    desc.usage = [.renderTarget, .shaderRead, .shaderWrite]
    desc.storageMode = .shared
    let texture = gpu.makeTexture(descriptor: desc)!
    func read(_ x: Int, _ y: Int) -> [UInt8] {
      var bgra = [UInt8](repeating: 0, count: 4)
      texture.getBytes(&bgra, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
      return bgra
    }
    // Position asymmetric corner markers inside the phone and a white
    // toolbar outside it. These are offscreen texture rows, not screen
    // coordinates. Check the presentation separately with the window test.
    for window in [
      CGRect(x: 156, y: 584, width: 1736, height: 880),
      CGRect(x: 353, y: 676, width: 1342, height: 696),
    ] {
      let phone = Placement.phone(in: window)
      let expected =
        window.width == 1736
        ? CGRect(x: 172, y: 660, width: 1704, height: 788)
        : CGRect(x: 369, y: 752, width: 1310, height: 604)
      precondition(phone == expected)
      var buffer: CVPixelBuffer?
      let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
      let status = CVPixelBufferCreate(
        nil, Int(surface.width), Int(surface.height), kCVPixelFormatType_32BGRA, attrs, &buffer)
      guard status == kCVReturnSuccess, let buffer else { fatalError("Unable to allocate sample") }
      CVPixelBufferLockBaseAddress(buffer, [])
      let address = CVPixelBufferGetBaseAddress(buffer)!
      let stride = CVPixelBufferGetBytesPerRow(buffer)
      func paint(_ box: CGRect, _ color: UInt32) {
        for y in Int(box.minY)..<Int(box.maxY) {
          let row = address.advanced(by: y * stride).assumingMemoryBound(to: UInt32.self)
          row.advanced(by: Int(box.minX)).update(repeating: color, count: Int(box.width))
        }
      }
      paint(surface, 0xffff_ffff)
      paint(phone, 0xff00_ff00)
      paint(CGRect(x: phone.minX, y: phone.minY, width: 32, height: 32), 0xffff_0000)
      paint(CGRect(x: phone.maxX - 32, y: phone.maxY - 32, width: 32, height: 32), 0xff00_00ff)
      paint(CGRect(x: phone.maxX - 32, y: phone.minY, width: 32, height: 32), 0xffff_ff00)
      paint(CGRect(x: phone.minX, y: phone.maxY - 32, width: 32, height: 32), 0xff00_ffff)
      CVPixelBufferUnlockBaseAddress(buffer, [])
      let source = CIImage(cvPixelBuffer: buffer)
      for sharp in [true, false] {
        for flip in [false, true] {
          let image = FrameRenderer.make(
            source: source, area: phone, screen: screen, mode: .fit, zoom: 1, sharp: sharp,
            flipVertical: flip)!
          let cmd = queue.makeCommandBuffer()!
          context.render(image, to: texture, commandBuffer: cmd, bounds: screen, colorSpace: space)
          cmd.commit()
          cmd.waitUntilCompleted()
          precondition(cmd.status == .completed)
          let border = Int(
            ((screen.height - screen.width * phone.height / phone.width) / 2).rounded())
          let topRow = flip ? border + 6 : 1911 - border - 6
          let bottomRow = 1911 - topRow
          let top = read(5, topRow)
          let bottom = read(2934, bottomRow)
          let center = read(1470, 956)
          let bar = read(1470, 20)
          let topRight = read(2934, topRow)
          let bottomLeft = read(5, bottomRow)
          precondition(topRight[2] > 240 && topRight[1] > 240 && topRight[0] < 10)
          precondition(bottomLeft[0] > 240 && bottomLeft[1] > 240 && bottomLeft[2] < 10)
          precondition(top[2] > 240 && top[1] < 10 && top[0] < 10)
          precondition(bottom[0] > 240 && bottom[1] < 10 && bottom[2] < 10)
          precondition(center[1] > 240 && center[2] < 10 && center[0] < 10)
          precondition(bar == [0, 0, 0, 255])
        }
      }
    }
    print("PASS: Metal output, phone edges, optional vertical flip and letterboxing")
  }
}
