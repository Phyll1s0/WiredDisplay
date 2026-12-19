import CoreGraphics
import Foundation

enum Sizing: Int { case fit, fill, stretch }

/// The system captures into a square backing surface so a phone rotation needs no new stream.
/// Convert the content bounds (top-left coordinates) into the AppKit layer's frame.
struct Placement {
  static func frame(surface: CGSize, content: CGRect, view: CGSize, mode: Sizing, zoom: CGFloat = 1)
    -> CGRect
  {
    guard surface.width > 0, surface.height > 0, view.width > 0, view.height > 0 else {
      return .zero
    }
    let box = CGRect(origin: .zero, size: surface)
    var area = content
    if area.isEmpty || !area.width.isFinite || !area.height.isFinite || !area.origin.x.isFinite
      || !area.origin.y.isFinite
    {
      area = box
    }
    // SCStreamFrameInfo uses points, not necessarily backing pixels.
    let unit = min(surface.width / area.width, surface.height / area.height)
    area = CGRect(
      x: area.minX * unit, y: area.minY * unit, width: area.width * unit, height: area.height * unit
    )
    if area.maxX > surface.width + 2 || area.maxY > surface.height + 2 {
      area.origin = CGPoint(
        x: (surface.width - area.width) / 2, y: (surface.height - area.height) / 2)
    }
    let x = view.width / area.width
    let y = view.height / area.height
    let uniform = mode == .fit ? min(x, y) : max(x, y)
    let sx = (mode == .stretch ? x : uniform) * zoom
    let sy = (mode == .stretch ? y : uniform) * zoom
    return CGRect(
      x: view.width / 2 - area.midX * sx, y: view.height / 2 - (surface.height - area.midY) * sy,
      width: surface.width * sx, height: surface.height * sy)
  }
}
