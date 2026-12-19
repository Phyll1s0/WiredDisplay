import CoreImage
import CoreVideo
import Metal

enum WiredTests {
  static func run() {
    // The iPhone 15 Pro stream uses video-range bi-planar YUV with a padded
    // stride. Generate a gray test pattern, including a soft two-pixel edge.
    let width = 2556
    let height = 1180
    let area = CGRect(x: 0, y: 0, width: width, height: height)
    let screen = CGRect(x: 0, y: 0, width: 3840, height: 2160)
    let gpu = MTLCreateSystemDefaultDevice()!
    let queue = gpu.makeCommandQueue()!
    let context = CIContext(mtlCommandQueue: queue, options: [.cacheIntermediates: false])
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: 3840,
      height: 2160, mipmapped: false)
    desc.usage = [.renderTarget, .shaderWrite, .shaderRead]
    desc.storageMode = .shared
    let texture = gpu.makeTexture(descriptor: desc)!
    func brightness(_ x: Int, _ y: Int) -> Int {
      var bgra = [UInt8](repeating: 0, count: 4)
      texture.getBytes(&bgra, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
      return Int(bgra[1])
    }
    var pixelBuffer: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
    let result = CVPixelBufferCreate(
      nil, width, height,
      kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attrs, &pixelBuffer)
    guard result == kCVReturnSuccess, let buffer = pixelBuffer else { fatalError() }
    CVPixelBufferLockBaseAddress(buffer, [])
    let rows = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!
    let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
    for y in 0..<height {
      let row = rows.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
      row.update(repeating: 64, count: width / 2)
      row.advanced(by: width / 2).update(repeating: 184, count: width / 2)
      row[width / 2 - 1] = 99
      row[width / 2] = 149
      if y < 48 || y >= height - 48 {
        row.update(repeating: y < 48 ? 230 : 152, count: 36)
        row.advanced(by: width - 36).update(repeating: y < 48 ? 105 : 48, count: 36)
      }
    }
    memset(
      CVPixelBufferGetBaseAddressOfPlane(buffer, 1)!, 128,
      CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * CVPixelBufferGetHeightOfPlane(buffer, 1))
    CVPixelBufferUnlockBaseAddress(buffer, [])
    let image = CIImage(cvPixelBuffer: buffer)
    let dst = Placement.target(source: area.size, view: screen.size, mode: .fit)
    precondition(dst.minX == 0 && dst.width == screen.width && dst.minY == 194)
    let native = Placement.target(source: area.size, view: screen.size, mode: .native)
    precondition(native == CGRect(x: 642, y: 490, width: 2556, height: 1180))
    var peaks = [Int]()
    var times = [Double]()
    for strength in [CGFloat(0), 0.36, 0.68] {
      for n in 0..<9 {
        autoreleasepool {
          let out = FrameRenderer.make(
            source: image, area: area, screen: screen, mode: .fit, zoom: 1,
            sharp: strength > 0, strength: strength)!
          let cmd = queue.makeCommandBuffer()!
          context.render(out, to: texture, commandBuffer: cmd, bounds: screen, colorSpace: space)
          cmd.commit()
          cmd.waitUntilCompleted()
          precondition(cmd.status == .completed)
          if n > 1 && strength > 0 && cmd.gpuEndTime > cmd.gpuStartTime {
            times.append((cmd.gpuEndTime - cmd.gpuStartTime) * 1000)
          }
        }
      }
      precondition(brightness(1920, 180) == 0 && brightness(1920, 1974) == 0)
      let corners = [(5, 1952), (5, 208), (3835, 1952), (3835, 208)].map { brightness($0.0, $0.1) }
      precondition(
        corners[0] > corners[1] && corners[1] > corners[2] && corners[2] > corners[3]
          && corners[3] > 10)
      let line = (1914...1925).map { brightness($0, 1080) }
      peaks.append(zip(line, line.dropFirst()).map { $1 - $0 }.max()!)
      print("Wired softness target", strength, "edge", line)
    }
    precondition(peaks[1] > peaks[0] && peaks[2] >= peaks[1], "Expected sharper edges")
    if !times.isEmpty { print("4K GPU ms median", times.sorted()[times.count / 2]) }
    let mailbox = LatestFrame()
    var received = [CVPixelBuffer]()
    mailbox.consume = { received.append($0) }
    mailbox.setEnabled(true)
    for _ in 0..<20 { mailbox.offer(buffer) }
    mailbox.setEnabled(false)
    mailbox.offer(buffer)
    mailbox.setEnabled(true)
    for _ in 0..<20 { mailbox.offer(buffer) }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    precondition(received.count == 1)
    print(
      "PASS: wired NV12 edges, corners, black bars, 1:1 crop-free positioning and latest frame delivery"
    )
  }
}
