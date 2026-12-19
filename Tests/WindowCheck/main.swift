import AppKit
import CoreVideo

// Exercise the same AppKit hosting and click handling as the preview.
// This fixture has no screen-capture, network or iPhone dependencies.
final class Controls: NSObject {
  weak var display: PixelView?
  @objc func update(_ sender: NSButton) {
    display?.flipVertical = sender.state == .on
    display?.drawFrame()
  }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let w = NSWindow(
  contentRect: CGRect(x: 0, y: 0, width: 660, height: 340), styleMask: [.titled, .closable],
  backing: .buffered, defer: false)
w.isReleasedWhenClosed = false
w.title = "本地显示测试 · 红黄在上，青蓝在下 · 未连接手机"
let canvas = PassiveCanvas(frame: w.contentView!.bounds)
w.contentView = canvas
canvas.wantsLayer = true
let v = PixelView(frame: canvas.bounds)
canvas.addSubview(v)
var buffer: CVPixelBuffer?
let attrs = [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary
_ = CVPixelBufferCreate(nil, 2048, 2048, kCVPixelFormatType_32BGRA, attrs, &buffer)
let b = buffer!
CVPixelBufferLockBaseAddress(b, [])
let stride = CVPixelBufferGetBytesPerRow(b)
let ptr = CVPixelBufferGetBaseAddress(b)!
func paint(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ color: UInt32) {
  for r in y..<(y + height) {
    ptr.advanced(by: r * stride).assumingMemoryBound(to: UInt32.self).advanced(by: x).update(
      repeating: color, count: width)
  }
}
paint(0, 0, 2048, 2048, 0xff25_2a31)
paint(172, 660, 1704, 788, 0xff12_162b)
paint(172, 660, 260, 164, 0xffed_4242)
paint(1616, 660, 260, 164, 0xfff7_cd38)
paint(172, 1284, 260, 164, 0xff34_d4cb)
paint(1616, 1284, 260, 164, 0xff3c_71ff)
for t in 0...164 { paint(1024 - t, 820 + t, 1 + 2 * t, 1, 0xffe2_e9ff) }
paint(989, 972, 70, 292, 0xffe2_e9ff)
CVPixelBufferUnlockBaseAddress(b, [])
let controls = Controls()
controls.display = v
let flip = NSButton(
  checkboxWithTitle: "上下翻转", target: controls, action: #selector(Controls.update(_:)))
flip.frame = CGRect(x: 30, y: 132, width: 106, height: 30)
flip.state = .off
canvas.addSubview(flip)
canvas.reveal = { w.title = "本地显示测试 · 点击保持窗口 · 未连接手机" }
let observer = NotificationCenter.default.addObserver(
  forName: NSWindow.willCloseNotification, object: w, queue: nil
) { _ in NSApp.terminate(nil) }
w.center()
w.makeKeyAndOrderFront(nil)
v.display(b, content: CGRect(x: 156, y: 584, width: 1736, height: 880))
DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { v.drawFrame() }
DispatchQueue.main.asyncAfter(deadline: .now() + 90) { NSApp.terminate(nil) }
let menu = NSMenu()
let item = NSMenuItem()
let sub = NSMenu()
menu.addItem(item)
item.submenu = sub
sub.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
app.mainMenu = menu
app.run()
