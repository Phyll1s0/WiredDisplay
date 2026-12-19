import CoreImage
import Metal

/// One image in, one image out. All passes use the same serial command queue.
/// The network predicts four residuals per input pixel, without any frame history.
final class NeuralScaler {
  private let gpu: MTLDevice
  private let conv: [MTLComputePipelineState]
  private let finish: MTLComputePipelineState
  private let space = CGColorSpace(name: CGColorSpace.sRGB)!
  private var storage: Storage?
  private struct Storage {
    let rgb, a, b, residual: MTLTexture
  }

  init(device: MTLDevice, sourceURL: URL) throws {
    gpu = device
    let shader = try String(contentsOf: sourceURL, encoding: .utf8)
    let library = try device.makeLibrary(source: shader, options: nil)
    func kernel(_ name: String) throws -> MTLComputePipelineState {
      guard let fn = library.makeFunction(name: name) else {
        throw CocoaError(.fileReadCorruptFile)
      }
      return try device.makeComputePipelineState(function: fn)
    }
    conv = try (0..<4).map { try kernel("conv\($0)") }
    finish = try kernel("compositeSR")
  }
  private func allocate(_ width: Int, _ height: Int) -> Storage? {
    if let s = storage, s.rgb.width == width && s.rgb.height == height { return s }
    storage = nil
    guard width > 0, height > 0, max(width, height) <= 4096 else { return nil }
    func make(_ format: MTLPixelFormat, scale: Int = 1) -> MTLTexture? {
      let info = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: format, width: width * scale, height: height * scale, mipmapped: false)
      info.storageMode = .private
      info.usage = [.shaderRead, .shaderWrite, .renderTarget]
      return gpu.makeTexture(descriptor: info)
    }
    guard let rgb = make(.bgra8Unorm), let a = make(.rgba16Float),
      let b = make(.rgba16Float), let residual = make(.r16Float, scale: 2)
    else { return nil }
    let s = Storage(rgb: rgb, a: a, b: b, residual: residual)
    storage = s
    return s
  }
  func clear() { storage = nil }

  func encode(
    _ source: CIImage, context: CIContext, into output: MTLTexture, mode: Sizing,
    on command: MTLCommandBuffer, detail: Float = 0.50
  ) -> Bool {
    let size = source.extent.size
    let target = Placement.target(
      source: size, view: CGSize(width: output.width, height: output.height), mode: mode)
    guard target.width > 1.2 * size.width, target.height > 1.2 * size.height,
      let s = allocate(Int(size.width), Int(size.height))
    else { return false }
    // Let Core Image honor the phone's YUV range, color primaries and transfer function.
    context.render(
      source, to: s.rgb, commandBuffer: command, bounds: source.extent, colorSpace: space)
    guard let pass = command.makeComputeCommandEncoder() else { return false }
    defer { pass.endEncoding() }
    func run(_ pipeline: MTLComputePipelineState, _ texture: MTLTexture) {
      pass.setComputePipelineState(pipeline)
      let w = pipeline.threadExecutionWidth
      let h = min(8, pipeline.maxTotalThreadsPerThreadgroup / w)
      pass.dispatchThreads(
        MTLSize(width: texture.width, height: texture.height, depth: 1),
        threadsPerThreadgroup: MTLSize(width: w, height: h, depth: 1))
    }
    func layer(_ step: Int, _ input: MTLTexture, _ dest: MTLTexture) {
      pass.setTexture(input, index: 0)
      pass.setTexture(dest, index: 1)
      run(conv[step], input)
    }
    layer(0, s.rgb, s.a)
    layer(1, s.a, s.b)
    layer(2, s.b, s.a)
    layer(3, s.a, s.residual)
    var frame = SIMD4<Float>(
      Float(target.minX), Float(target.minY), Float(target.width), Float(target.height))
    pass.setBytes(&frame, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
    var gain = detail
    pass.setBytes(&gain, length: MemoryLayout<Float>.stride, index: 1)
    pass.setTexture(s.rgb, index: 0)
    pass.setTexture(s.residual, index: 1)
    pass.setTexture(output, index: 2)
    run(finish, output)
    return true
  }
}
