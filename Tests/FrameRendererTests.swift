import CoreImage
import Metal

enum FrameRendererTests {
  static func run() {
    let gpu = MTLCreateSystemDefaultDevice()!
    let queue = gpu.makeCommandQueue()!
    let context = CIContext(mtlCommandQueue: queue, options: [.cacheIntermediates: false])
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    for profile in [(2940, 1912, 2048), (3840, 2160, 2586)] {
      runProfile(
        width: profile.0, height: profile.1, side: profile.2, gpu: gpu, queue: queue,
        context: context, space: space)
    }
    print("PASS: Metal output, 4K edges, optional vertical flip and letterboxing")
  }
  private static func runProfile(
    width: Int, height: Int, side: Int, gpu: MTLDevice, queue: MTLCommandQueue, context: CIContext,
    space: CGColorSpace
  ) {
    let screen = CGRect(x: 0, y: 0, width: width, height: height)
    let surface = CGRect(x: 0, y: 0, width: side, height: side)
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
    let windows =
      side == 2586
      ? [CGRect(x: 0, y: 658, width: 2586, height: 1270)]
      : [
        CGRect(x: 156, y: 584, width: 1736, height: 880),
        CGRect(x: 353, y: 676, width: 1342, height: 696),
      ]
    for window in windows {
      let phone = Placement.phone(in: window)
      let expected =
        window.width == 2586
        ? CGRect(x: 16, y: 734, width: 2554, height: 1178)
        : window.width == 1736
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
          for mode in [Sizing.fit, .stretch] {
            let image = FrameRenderer.make(
              source: source, area: phone, screen: screen, mode: mode, zoom: 1, sharp: sharp,
              flipVertical: flip)!
            let cmd = queue.makeCommandBuffer()!
            context.render(
              image, to: texture, commandBuffer: cmd, bounds: screen, colorSpace: space)
            cmd.commit()
            cmd.waitUntilCompleted()
            precondition(cmd.status == .completed)
            let border =
              mode == .stretch
              ? 0
              : Int(
                ((screen.height - screen.width * phone.height / phone.width) / 2).rounded())
            let topRow = flip ? border + 6 : height - 1 - border - 6
            let bottomRow = height - 1 - topRow
            let top = read(5, topRow)
            let bottom = read(width - 6, bottomRow)
            let center = read(width / 2, height / 2)
            let bar = read(width / 2, 20)
            let topRight = read(width - 6, topRow)
            let bottomLeft = read(5, bottomRow)
            precondition(topRight[2] > 240 && topRight[1] > 240 && topRight[0] < 10)
            precondition(bottomLeft[0] > 240 && bottomLeft[1] > 240 && bottomLeft[2] < 10)
            precondition(top[2] > 240 && top[1] < 10 && top[0] < 10)
            precondition(bottom[0] > 240 && bottom[1] < 10 && bottom[2] < 10)
            precondition(center[1] > 240 && center[2] < 10 && center[0] < 10)
            precondition(
              mode == .stretch
                ? (bar[1] > 240 && bar[0] < 10 && bar[2] < 10) : bar == [0, 0, 0, 255])
          }
        }
      }
    }
  }
}
