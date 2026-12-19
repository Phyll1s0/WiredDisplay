import CoreImage
import CoreText
import ImageIO
import Metal
import QuartzCore

/// Use an iPhone-sized NV12 source with non-symmetric corners and slanted edges.
/// Compare the entire GPU pipeline, including YUV conversion and compositing.
@main enum SuperResolutionCheck {
  // A procedural, monochrome HUD. It uses no user data or game assets.
  static func drawTarget(_ start: UnsafeMutableRawPointer, stride: Int) {
    let address = start.advanced(by: 527 * stride + 972)
    let c = CGContext(
      data: address, width: 136, height: 40, bitsPerComponent: 8,
      bytesPerRow: stride, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
    c.setFillColor(gray: 0.27, alpha: 1)
    c.fill(CGRect(x: 0, y: 0, width: 136, height: 40))
    c.setStrokeColor(gray: 0.79, alpha: 1)
    c.setLineWidth(1.2)
    c.strokeEllipse(in: CGRect(x: 11, y: 8, width: 24, height: 24))
    c.move(to: CGPoint(x: 17, y: 20))
    c.addLine(to: CGPoint(x: 21, y: 16))
    c.addLine(to: CGPoint(x: 29, y: 25))
    c.strokePath()
    for (label, y, size) in [("有线投屏  /  04", 20.0, 12.0), ("USB   2556 × 1180", 8.0, 9.0)] {
      let style: [NSAttributedString.Key: Any] = [
        .init(kCTFontAttributeName as String): CTFontCreateWithName(
          "PingFangSC-Medium" as CFString, size, nil),
        .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0.80, alpha: 1),
      ]
      let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: label, attributes: style))
      c.textPosition = CGPoint(x: 43, y: y)
      CTLineDraw(line, c)
    }
  }

  static func preview(_ path: Int, sample: (Int, Int) -> Int) {
    guard let dir = ProcessInfo.processInfo.environment["WIRED_SAMPLE_DIR"] else { return }
    // 3x pixel replication for inspecting the rendered glyphs in the README.
    var bytes = [UInt8]()
    for y in 0..<144 {
      for x in 0..<576 { bytes.append(UInt8(sample(1466 + x / 3, 992 + y / 3))) }
    }
    let image = CGImage(
      width: 576, height: 144, bitsPerComponent: 8, bitsPerPixel: 8,
      bytesPerRow: 576, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
      provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false,
      intent: .defaultIntent)!
    let url = URL(fileURLWithPath: dir).appendingPathComponent(
      ["clear.png", "strong.png", "cnn.png", "ai.png"][path])
    let file = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(file, image, nil)
    precondition(CGImageDestinationFinalize(file))
  }

  static func main() throws {
    let gpu = MTLCreateSystemDefaultDevice()!
    guard gpu.supportsFamily(.apple4) else {
      print("SKIP: CNN tests need an Apple GPU with nonuniform threadgroups")
      return
    }
    let queue = gpu.makeCommandQueue()!
    let context = CIContext(mtlCommandQueue: queue, options: [.cacheIntermediates: false])
    let neural = try NeuralScaler(
      device: gpu, sourceURL: URL(fileURLWithPath: "Resources/Upscale.metal"))
    let w = 2556
    let h = 1180
    let dw = 3840
    let dh = 2160
    let colors = CGColorSpace(name: CGColorSpace.sRGB)!
    let screen = CGRect(x: 0, y: 0, width: dw, height: dh)
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: dw, height: dh, mipmapped: false)
    desc.usage = [.renderTarget, .shaderWrite, .shaderRead]
    desc.storageMode = .shared
    let texture = gpu.makeTexture(descriptor: desc)!
    var input: CVPixelBuffer?
    let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
    precondition(
      CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attrs, &input)
        == kCVReturnSuccess)
    let buffer = input!
    CVPixelBufferLockBaseAddress(buffer, [])
    let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
    let start = CVPixelBufferGetBaseAddressOfPlane(buffer, 0)!
    for y in 0..<h {
      let row = start.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
      for x in 0..<w {
        let phase = (x * 13 + y * 7 + (x / 131) * 163) % 160
        row[x] = UInt8(phase < 80 ? (phase < 13 ? 100 : 63) : (phase < 93 ? 158 : 193))
        if abs(y - h / 2) < 110 {
          row[x] = x < w / 2 ? 64 : 184
          if x == w / 2 - 1 { row[x] = 99 }
          if x == w / 2 { row[x] = 149 }
        }
      }
      if y < 52 || y >= h - 52 {
        row.update(repeating: y < 52 ? 230 : 152, count: 36)
        row.advanced(by: w - 36).update(repeating: y < 52 ? 105 : 48, count: 36)
      }
    }
    drawTarget(start, stride: stride)
    memset(
      CVPixelBufferGetBaseAddressOfPlane(buffer, 1)!, 128,
      CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * h / 2)
    CVPixelBufferUnlockBaseAddress(buffer, [])
    let source = CIImage(cvPixelBuffer: buffer)
    nonisolated func read(_ x: Int, _ y: Int) -> Int {
      var pixel = UInt32(0)
      texture.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
      return Int((pixel >> 8) & 255)
    }
    let names = ["Clear", "Strong", "CNN (no detail pass)", "AI"]
    precondition(
      !neural.encode(
        source, context: context, into: texture, mode: .native,
        on: queue.makeCommandBuffer()!), "Native size must bypass AI")
    var times = Array(repeating: [Double](), count: names.count)
    var walls = times
    var peaks = [Int](repeating: 0, count: names.count)
    let count = CommandLine.arguments.contains("--bench") ? 100 : 8
    for i in 0..<(count + 6) {
      for j in names.indices {
        let path = (j + i) % names.count
        autoreleasepool {
          let start = CACurrentMediaTime()
          let cmd = queue.makeCommandBuffer()!
          if path >= 2 {
            precondition(
              neural.encode(
                source, context: context, into: texture, mode: .fit, on: cmd,
                detail: path == 2 ? 0 : 0.5))
          } else {
            let image = FrameRenderer.make(
              source: source, area: source.extent, screen: screen, mode: .fit, zoom: 1, sharp: true,
              strength: path == 0 ? 0.36 : 0.68)!
            context.render(
              image, to: texture, commandBuffer: cmd, bounds: screen, colorSpace: colors)
          }
          cmd.commit()
          cmd.waitUntilCompleted()
          let elapsed = (CACurrentMediaTime() - start) * 1000
          precondition(cmd.status == .completed)
          if i >= 6 {
            times[path].append((cmd.gpuEndTime - cmd.gpuStartTime) * 1000)
            walls[path].append(elapsed)
          }
          if i == 5 {
            // Direct compute targets use top-down Y. CI offscreen textures use bottom-up Y.
            func sample(_ x: Int, _ y: Int) -> Int { read(x, path >= 2 ? y : dh - 1 - y) }
            let corners = [sample(7, 207), sample(7, 1952), sample(3832, 207), sample(3832, 1952)]
            let line = (1914...1925).map { sample($0, 1080) }
            preview(path, sample: sample)
            peaks[path] = zip(line, line.dropFirst()).map { $1 - $0 }.max()!
            print(
              names[path], "corners", corners, "edge", line, "peak", peaks[path])
            precondition(
              corners[0] > corners[1] && corners[1] > corners[2] && corners[2] > corners[3]
                && corners[3] > 10)
            precondition(sample(20, 185) == 0 && sample(20, 1976) == 0)
            precondition(line.first! < 70 && line.last! > 175)
            if path == 3 {
              precondition(
                line.min()! >= line.first! - 10 && line.max()! <= line.last! + 10,
                "Excessive halo on the soft step")
            }
          }
        }
      }
    }
    precondition(peaks[3] > peaks[2], "Expected more edge contrast after the detail pass")
    func stats(_ points: [Double]) -> String {
      let s = points.sorted()
      return String(
        format: "median %.3f p95 %.3f", s[s.count / 2], s[Int(0.95 * Double(s.count - 1))])
    }
    for path in names.indices {
      print(
        names[path], times[path].count, "frames, GPU ms", stats(times[path]),
        "encode-to-finish ms", stats(walls[path]))
    }
    print(
      "PASS: 2556x1180 to 3840x2160 NV12 render, orientation, letterbox and corner alignment"
    )
  }
}
