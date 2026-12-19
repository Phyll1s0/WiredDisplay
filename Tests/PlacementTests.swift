import CoreGraphics
import Foundation

@main struct PlacementTests {
  static func near(_ a: CGFloat, _ b: CGFloat, _ epsilon: CGFloat = 0.001, line: UInt = #line) {
    precondition(abs(a - b) <= epsilon, "Mismatch at \(line): \(a) vs \(b)")
  }
  static func main() {
    for screen in [
      CGSize(width: 2940, height: 1846), CGSize(width: 2560, height: 1664),
      CGSize(width: 1470, height: 923),
    ] {
      for source in [
        CGSize(width: 636, height: 1402), CGSize(width: 820, height: 1796),
        CGSize(width: 1342, height: 696), CGSize(width: 1736, height: 880),
        CGSize(width: 2556, height: 1180), CGSize(width: 1179, height: 2556),
      ] {
        for mode in [Sizing.fit, .fill, .stretch, .native] {
          let target = Placement.target(source: source, view: screen, mode: mode)
          near(target.midX, screen.width / 2, 0.51)
          near(target.midY, screen.height / 2, 0.51)
          if mode != .stretch { near(target.width / target.height, source.width / source.height) }
          if mode == .fit || mode == .native {
            precondition(
              target.minX >= (-0.5) && target.maxX <= screen.width + 0.5 && target.minY >= (-0.5)
                && target.maxY <= screen.height + 0.5)
          }
          if mode == .native {
            precondition(target.width <= source.width && target.height <= source.height)
          }
          if mode == .fill {
            precondition(
              target.width >= screen.width - 0.01 && target.height >= screen.height - 0.01)
          }
          if mode == .stretch { precondition(target.size == screen) }
        }
        for offset in [CGPoint.zero, CGPoint(x: 200, y: 34)] {
          let region = CGRect(origin: offset, size: source)
          let points = region.applying(CGAffineTransform(scaleX: 0.5, y: 0.5))
          precondition(
            Placement.crop(area: points, scale: 2, surface: CGSize(width: 3000, height: 3000))
              == region)
        }
      }
    }
    for window in [
      CGRect(x: 16, y: 24, width: 636, height: 1402), CGRect(x: 0, y: 0, width: 1200, height: 640),
      CGRect(x: 0, y: 0, width: 1704, height: 788),
    ] {
      precondition(Placement.phone(in: window) == window)
    }
    let box = CGSize(width: 2048, height: 2048)
    let landscape = CGRect(x: 353, y: 676, width: 1342, height: 696)
    precondition(Placement.crop(area: landscape, scale: 2, surface: box) == landscape)
    precondition(Placement.target(source: .zero, view: box, mode: .fit) == .zero)
    FrameRendererTests.run()
    print("PASS: portrait and landscape bounds, backing pixels, aspect ratios and centering")
  }
}
