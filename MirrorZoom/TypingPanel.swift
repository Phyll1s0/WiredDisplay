import AppKit

/// A passive surface. No keyboard hooks, event synthesis, or accessibility access.
/// Only show the panel when the selected Apple window's process is active.
final class TypingPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  init() {
    super.init(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    isReleasedWhenClosed = false
    isFloatingPanel = true
    level = .floating
    becomesKeyOnlyIfNeeded = true
    hidesOnDeactivate = false
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle, .transient]
    isExcludedFromWindowsMenu = true
    hasShadow = false
    animationBehavior = .none
    backgroundColor = .black
    acceptsMouseMovedEvents = true
  }
}
final class PassiveCanvas: NSView {
  var reveal: (() -> Void)?
  var original: (() -> Void)?
  var tracking: NSTrackingArea?
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited],
      owner: self, userInfo: nil)
    tracking = area
    addTrackingArea(area)
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseEntered(with event: NSEvent) { reveal?() }
  override func mouseMoved(with event: NSEvent) { reveal?() }
  override func mouseDown(with event: NSEvent) { original?() }
}
