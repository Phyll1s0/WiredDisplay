import CoreGraphics
import Foundation

@main
struct PlacementTests {
  static func equal(_ a: CGFloat, _ b: CGFloat, line: UInt = #line) {
    precondition(abs(a - b) < 0.01, "Mismatch at \(line): \(a) vs \(b)")
  }
  static func main() {
    let square = CGSize(width: 2048, height: 2048)
    let mac = CGSize(width: 1470, height: 923)
    // Both portrait and landscape windows can be letterboxed on the backing surface.
    for region in [
      CGRect(x: 128, y: 0, width: 256, height: 512),
      CGRect(x: 0, y: 128, width: 512, height: 256),
      CGRect(x: 0, y: 0, width: 256, height: 512),
      CGRect(x: 0, y: 0, width: 512, height: 256),
      CGRect(x: 0, y: 0, width: 512, height: 512),
    ] {
      for style in [Sizing.fit, .fill, .stretch] {
        let result = Placement.frame(surface: square, content: region, view: mac, mode: style)
        let visible = CGRect(
          x: result.minX + region.minX * result.width / 512,
          y: result.minY + (512 - region.maxY) * result.height / 512,
          width: result.width * region.width / 512, height: result.height * region.height / 512)
        equal(visible.midX, mac.width / 2)
        equal(visible.midY, mac.height / 2)
        let x = visible.width / mac.width
        let y = visible.height / mac.height
        switch style {
        case .fit: equal(max(x, y), 1)
        case .fill: equal(min(x, y), 1)
        case .stretch:
          equal(x, 1)
          equal(y, 1)
        }
        if style != .stretch { equal(visible.width / visible.height, region.width / region.height) }
        let zoomed = Placement.frame(
          surface: square, content: region, view: mac, mode: style, zoom: 1.3)
        equal(zoomed.width, 1.3 * result.width)
        equal(zoomed.height, 1.3 * result.height)
      }
    }
    precondition(Placement.frame(surface: .zero, content: .zero, view: mac, mode: .fit) == .zero)
    print("PASS: fit, crop, stretch, zoom, rotation and empty input")
  }
}
