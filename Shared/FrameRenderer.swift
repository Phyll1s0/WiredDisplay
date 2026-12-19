import CoreImage

enum FrameRenderer {
  // ScreenCaptureKit describes the source from the top left. Core Image
  // uses a lower-left origin. Convert once before scaling to display pixels.
  static func make(
    source: CIImage, area: CGRect, screen: CGRect, mode: Sizing, zoom: CGFloat, sharp: Bool,
    flipVertical: Bool = false, strength: CGFloat = 0.32
  ) -> CIImage? {
    let crop = CGRect(
      x: area.minX, y: source.extent.height - area.maxY, width: area.width, height: area.height
    ).intersection(source.extent)
    guard crop.width > 1, crop.height > 1, screen.width > 1, screen.height > 1, zoom > 0 else {
      return nil
    }
    let dest = Placement.target(source: crop.size, view: screen.size, mode: mode, zoom: zoom)
    let sx = dest.width / crop.width
    let sy = dest.height / crop.height
    var resized = source.cropped(to: crop).transformed(
      by: CGAffineTransform(translationX: -crop.minX, y: -crop.minY))
    if abs(sx - 1) > 0.00001 || abs(sy - 1) > 0.00001 {
      let size = CGRect(origin: .zero, size: dest.size)
      resized = resized.clampedToExtent().applyingFilter(
        "CILanczosScaleTransform",
        parameters: [kCIInputScaleKey: sy, kCIInputAspectRatioKey: sx / sy]
      ).cropped(to: size)
      if sharp && min(sx, sy) > 1.05 {
        resized = resized.clampedToExtent().applyingFilter(
          "CISharpenLuminance", parameters: [kCIInputSharpnessKey: strength]
        ).cropped(to: size)
      }
    }
    let placed = resized.transformed(by: CGAffineTransform(translationX: dest.minX, y: dest.minY))
    // Our AppKit-hosted Metal layer already presents CI images upright.
    // Do not invert the frame based on the row order of an offscreen texture.
    let frame = placed.composited(over: CIImage(color: .black)).cropped(to: screen)
    guard flipVertical else { return frame }
    return frame.transformed(
      by: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: screen.height))
  }
}
