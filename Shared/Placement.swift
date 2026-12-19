import CoreGraphics
import Foundation

enum Sizing: Int { case fit, fill, stretch, native }
struct Placement {
  /// Returns a centered destination in physical display pixels. Native mode
  /// avoids enlarging text. Larger sources still fit without cropping.
  static func target(source: CGSize, view: CGSize, mode: Sizing, zoom: CGFloat = 1) -> CGRect {
    guard source.width > 0, source.height > 0, view.width > 0, view.height > 0, zoom > 0 else {
      return .zero
    }
    let x = view.width / source.width
    let y = view.height / source.height
    let scale = (mode == .fit ? min(x, y) : max(x, y)) * zoom
    let size: CGSize
    switch mode {
    case .native:
      let k = min(1, x, y)
      size = CGSize(width: source.width * k, height: source.height * k)
    case .stretch: size = CGSize(width: view.width * zoom, height: view.height * zoom)
    default: size = CGSize(width: source.width * scale, height: source.height * scale)
    }
    return CGRect(
      x: ((view.width - size.width) / 2).rounded(), y: ((view.height - size.height) / 2).rounded(),
      width: size.width, height: size.height)
  }
  // In the observed macOS 26 and 27 windows, the phone has 8 pt
  // of bezel and a 30 pt toolbar. Only remove known landscape chrome.
  // Never infer the screen edges from dark pixels in a game or cutscene.
  static func phone(in window: CGRect) -> CGRect {
    let w = window.width
    let h = window.height
    for k in [CGFloat(1), 2] {
      let known = [(CGFloat(671), CGFloat(348)), (868, 440), (1293, 635)]
      guard known.contains(where: { abs(w - $0.0 * k) <= 1 && abs(h - $0.1 * k) <= 1 }) else {
        continue
      }
      return CGRect(
        x: window.minX + 8 * k, y: window.minY + 38 * k, width: w - 16 * k, height: h - 46 * k)
    }
    return window
  }
  /// SCStreamFrameInfo.contentRect is in points. Some systems supply
  /// it in backing pixels. Prefer the declared scale when in bounds.
  static func crop(area: CGRect, scale: CGFloat, surface: CGSize) -> CGRect {
    let box = CGRect(origin: .zero, size: surface)
    guard scale.isFinite, scale > 0, surface.width > 0, surface.height > 0, area.width > 0,
      area.height > 0, area.minX.isFinite, area.minY.isFinite, area.width.isFinite,
      area.height.isFinite
    else { return .zero }
    var rect = area.applying(CGAffineTransform(scaleX: scale, y: scale))
    if rect.maxX > surface.width + 2 || rect.maxY > surface.height + 2 { rect = area }
    return rect.integral.intersection(box)
  }
}
