import AppKit

final class Surface: NSView {
  var resize: (() -> Void)?
  var press: ((String) -> Void)?
  var hover: (() -> Void)?
  override var acceptsFirstResponder: Bool { true }
  override func layout() {
    super.layout()
    resize?()
  }
  override func mouseMoved(with event: NSEvent) { hover?() }
  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 { press?("f") } else { hover?() }
  }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 48 {
      press?("tab")
      return
    }
    if event.keyCode == 53 {
      press?("esc")
      return
    }
    if let k = event.charactersIgnoringModifiers?.lowercased(),
      ["r", "f", "m", "q", "a", "e", "c", "1", "2", "3", "4", " ", "=", "+", "-", "0", "o"]
        .contains(k)
    {
      if !event.isARepeat { press?(k) }
      return
    }
    super.keyDown(with: event)
  }
}
