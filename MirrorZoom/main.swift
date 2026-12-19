import AVFoundation
import AppKit

final class ZoomPlayer: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let feed = WindowFeed(), canvas = Surface(), controls = NSStackView(), intro = NSStackView()
  let frame = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 810, height: 496),
    styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
    backing: .buffered, defer: false)
  let hint = NSTextField(labelWithString: "")
  let sizes = NSSegmentedControl(
    labels: ["完整", "裁切铺满", "拉伸铺满"], trackingMode: .selectOne, target: nil, action: nil)
  let zoomText = NSTextField(labelWithString: "100%")
  var content = CGRect.zero, surface = CGSize.zero
  var zoom: CGFloat = 1
  var idle: Timer?
  var active = false
  var fullscreen: Bool { frame.styleMask.contains(.fullScreen) }
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.appearance = NSAppearance(named: .darkAqua)
    let menu = NSMenu()
    let main = NSMenu()
    let actions = NSMenu(title: "显示")
    let appItem = NSMenuItem()
    let actionItem = NSMenuItem()
    menu.addItem(appItem)
    menu.addItem(actionItem)
    appItem.submenu = main
    actionItem.submenu = actions
    main.addItem(
      withTitle: "退出镜像放大", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    for (name, key) in [
      ("打开 iPhone 镜像", "o"), ("选择窗口", "r"), ("全屏 / 窗口", "f"), ("完整画面", "1"), ("裁切铺满", "2"),
      ("拉伸铺满", "3"), ("放大", "="), ("缩小", "-"), ("重置缩放", "0"),
    ] {
      let item = actions.addItem(
        withTitle: name, action: #selector(menuChoice(_:)), keyEquivalent: key)
      item.target = self
    }
    actions.addItem(.separator())
    actions.addItem(
      withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    NSApp.mainMenu = menu
    frame.delegate = self
    frame.title = "镜像放大"
    frame.titlebarAppearsTransparent = true
    frame.titleVisibility = .hidden
    frame.minSize = NSSize(width: 704, height: 388)
    frame.collectionBehavior = [.fullScreenPrimary]
    frame.acceptsMouseMovedEvents = true
    frame.backgroundColor = .black
    frame.contentView = canvas
    canvas.wantsLayer = true
    canvas.layer?.masksToBounds = true
    canvas.layer?.addSublayer(feed.layer)
    canvas.resize = { [weak self] in self?.layout() }
    canvas.press = { [weak self] in self?.key($0) }
    canvas.hover = { [weak self] in self?.reveal() }
    intro.orientation = .vertical
    intro.spacing = 16
    let icon = NSImageView(
      image: NSImage(systemSymbolName: "macbook.and.iphone", accessibilityDescription: nil)!)
    icon.contentTintColor = NSColor(srgbRed: 0.65, green: 0.72, blue: 1, alpha: 1)
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.widthAnchor.constraint(equalToConstant: 94).isActive = true
    icon.heightAnchor.constraint(equalToConstant: 68).isActive = true
    let title = NSTextField(labelWithString: "把 iPhone 镜像放到全屏")
    title.font = .systemFont(ofSize: 25, weight: .semibold)
    let desc = NSTextField(
      labelWithString: "锁定 iPhone，先在苹果的「iPhone 镜像」里连好手机。\n回到这里，选择刚才的镜像窗口。画面仅在这台 Mac 上预览。")
    desc.alignment = .center
    desc.font = .systemFont(ofSize: 15)
    desc.textColor = .secondaryLabelColor
    let open = button("打开 iPhone 镜像", "o")
    let select = button("选择镜像窗口", "r")
    open.controlSize = .large
    select.controlSize = .large
    select.bezelColor = NSColor.systemIndigo
    let buttons = NSStackView(views: [open, select])
    buttons.spacing = 12
    hint.font = .systemFont(ofSize: 13)
    hint.textColor = .secondaryLabelColor
    hint.alignment = .center
    for v in [icon, title, desc, buttons, hint] { intro.addArrangedSubview(v) }
    center(intro, atBottom: false)
    controls.orientation = .horizontal
    controls.spacing = 7
    controls.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
    controls.wantsLayer = true
    controls.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.96).cgColor
    controls.layer?.cornerRadius = 18
    controls.layer?.borderWidth = 0.8
    controls.layer?.borderColor = NSColor(white: 1, alpha: 0.19).cgColor
    sizes.selectedSegment = 0
    sizes.target = self
    sizes.action = #selector(sizeChoice(_:))
    zoomText.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
    zoomText.alignment = .center
    zoomText.widthAnchor.constraint(equalToConstant: 40).isActive = true
    for child in [
      sizes, button("−", "-"), zoomText, button("+", "="), button("原窗口", "o"), button("重选", "r"),
      button("全屏", "f"),
    ] as [NSView] {
      controls.addArrangedSubview(child)
    }
    center(controls, atBottom: true)
    feed.prepare()
    feed.notice = { [weak self] in self?.welcome($0) }
    feed.accepted = { [weak self] in self?.welcome("正在读取镜像画面…") }
    feed.geometry = { [weak self] size, rect in self?.show(size, rect) }
    welcome("需要点按手机时，按 Tab 回到原窗口。")
    frame.center()
    focus()
  }
  func center(_ v: NSView, atBottom: Bool) {
    canvas.addSubview(v)
    v.translatesAutoresizingMaskIntoConstraints = false
    v.centerXAnchor.constraint(equalTo: canvas.centerXAnchor).isActive = true
    if atBottom {
      v.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -24).isActive = true
    } else {
      v.centerYAnchor.constraint(equalTo: canvas.centerYAnchor).isActive = true
    }
  }
  func button(_ label: String, _ key: String) -> NSButton {
    let b = NSButton(title: label, target: self, action: #selector(clicked(_:)))
    b.identifier = NSUserInterfaceItemIdentifier(key)
    b.bezelStyle = .rounded
    b.toolTip = label + "  " + key.uppercased()
    return b
  }
  @objc func clicked(_ b: NSButton) { key(b.identifier!.rawValue) }
  @objc func menuChoice(_ m: NSMenuItem) { key(m.keyEquivalent) }
  @objc func sizeChoice(_ s: NSSegmentedControl) { key(String(s.selectedSegment + 1)) }
  func focus() {
    frame.makeKeyAndOrderFront(nil)
    frame.makeFirstResponder(canvas)
    NSApp.activate(ignoringOtherApps: true)
  }
  func original() {
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: mirrorID) {
      NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    } else {
      hint.stringValue = "系统中没有找到苹果的 iPhone 镜像。"
    }
  }
  func welcome(_ message: String) {
    idle?.invalidate()
    active = false
    intro.isHidden = false
    controls.isHidden = true
    feed.layer.isHidden = true
    hint.stringValue = message
    frame.title = "镜像放大"
    canvas.layer?.backgroundColor =
      NSColor(srgbRed: 0.055, green: 0.066, blue: 0.10, alpha: 1).cgColor
    frame.makeFirstResponder(canvas)
  }
  func show(_ size: CGSize, _ rect: CGRect) {
    surface = size
    content = rect
    layout()
    frame.title = "镜像放大 · " + (rect.width > rect.height ? "横屏" : "竖屏")
    if active { return }
    active = true
    intro.isHidden = true
    feed.layer.isHidden = false
    canvas.layer?.backgroundColor = NSColor.black.cgColor
    focus()
    reveal()
    if !fullscreen { frame.toggleFullScreen(nil) }
  }
  func layout() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    feed.layer.frame = Placement.frame(
      surface: surface, content: content, view: canvas.bounds.size,
      mode: Sizing(rawValue: sizes.selectedSegment) ?? .fit, zoom: zoom)
    CATransaction.commit()
  }
  func reveal() {
    guard active else { return }
    idle?.invalidate()
    controls.isHidden = false
    idle = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
      guard let self = self else { return }
      if self.controls.frame.contains(self.frame.mouseLocationOutsideOfEventStream) {
        self.reveal()
        return
      }
      self.controls.isHidden = true
      if self.frame.isKeyWindow { NSCursor.setHiddenUntilMouseMoves(true) }
    }
  }
  func key(_ k: String) {
    switch k {
    case "r":
      feed.present()
      return
    case "tab", "o":
      original()
      return
    case "esc":
      if fullscreen { frame.toggleFullScreen(nil) }
      return
    case "f", " ": frame.toggleFullScreen(nil)
    case "1", "2", "3":
      sizes.selectedSegment = (Int(k) ?? 1) - 1
      zoom = 1
    case "=", "+": zoom = min(3, zoom + 0.05)
    case "-": zoom = max(0.5, zoom - 0.05)
    case "0": zoom = 1
    default: return
    }
    zoomText.stringValue = String(Int((100 * zoom).rounded())) + "%"
    layout()
    reveal()
    frame.makeFirstResponder(canvas)
  }
  func applicationWillTerminate(_ notification: Notification) { feed.finish() }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = ZoomPlayer()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
