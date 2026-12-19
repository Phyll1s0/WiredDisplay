import AppKit

final class ZoomPlayer: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let feed = WindowFeed()
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 710, height: 436),
    styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
    defer: false)
  let stage = TypingPanel(), canvas = PassiveCanvas(), badge = TypingPanel()
  let controls = NSStackView(), intro = NSStackView()
  let hint = NSTextField(labelWithString: "")
  let title = NSTextField(labelWithString: "")
  let desc = NSTextField(labelWithString: "")
  let info = NSTextField(labelWithString: "")
  let sizes = NSSegmentedControl(
    labels: ["完整", "裁切", "拉伸", "原像素"], trackingMode: .selectOne, target: nil, action: nil)
  let trim = NSButton(checkboxWithTitle: "去边框", target: nil, action: nil)
  let sharpen = NSButton(checkboxWithTitle: "锐化", target: nil, action: nil)
  let flip = NSButton(checkboxWithTitle: "上下翻转", target: nil, action: nil)
  let zoomText = NSTextField(labelWithString: "100%")
  let start = NSButton(title: "选择镜像窗口", target: nil, action: nil)
  var zoom: CGFloat = 1
  var idle: Timer?
  var session = false, expanded = false
  var phoneSize = CGSize.zero
  let monitors = NSPopUpButton(frame: .zero, pullsDown: false)
  var target: NSScreen?
  // Keep the destination independent of the window picker and of which
  // display currently has keyboard focus. Mirrored monitors share a frame.
  func refreshMonitors() {
    let previous = target?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
    monitors.removeAllItems()
    var frames = [CGRect]()
    for screen in NSScreen.screens where !frames.contains(screen.frame) {
      let index = frames.count
      frames.append(screen.frame)
      let pixels = screen.convertRectToBacking(screen.frame).size
      let role = index == 0 ? "主屏 · " : ""
      let name = "\(role)\(screen.localizedName)   \(Int(pixels.width)) × \(Int(pixels.height))"
      let entry = NSMenuItem(title: name, action: nil, keyEquivalent: "")
      entry.representedObject = screen
      monitors.menu?.addItem(entry)
      if let previous,
        previous
          == (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
      {
        monitors.select(entry)
      }
    }
    if monitors.indexOfSelectedItem < 0 && !frames.isEmpty { monitors.selectItem(at: 0) }
    monitors.isEnabled = frames.count > 1
    target = monitors.selectedItem?.representedObject as? NSScreen ?? NSScreen.screens.first
  }
  @objc func chooseMonitor() {
    target = monitors.selectedItem?.representedObject as? NSScreen ?? NSScreen.screens.first
    updateReadout()
    sync()
  }
  var owner: NSRunningApplication? {
    guard let pid = feed.owner, let app = NSRunningApplication(processIdentifier: pid),
      app.bundleIdentifier == mirrorID
    else { return nil }
    return app
  }
  func applicationDidFinishLaunching(_ note: Notification) {
    NSApp.appearance = NSAppearance(named: .darkAqua)
    let bar = NSMenu()
    let item = NSMenuItem()
    let menu = NSMenu()
    bar.addItem(item)
    item.submenu = menu
    menu.addItem(
      withTitle: "退出镜像放大", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    NSApp.mainMenu = bar
    window.delegate = self
    window.title = "镜像放大"
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.backgroundColor = NSColor(srgbRed: 0.055, green: 0.066, blue: 0.10, alpha: 1)
    let root = NSView()
    window.contentView = root
    intro.orientation = .vertical
    intro.spacing = 17
    let icon = NSImageView(
      image: NSImage(systemSymbolName: "macbook.and.iphone", accessibilityDescription: nil)!)
    icon.contentTintColor = NSColor(srgbRed: 0.65, green: 0.74, blue: 1, alpha: 1)
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.widthAnchor.constraint(equalToConstant: 90).isActive = true
    icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
    title.font = .systemFont(ofSize: 24, weight: .semibold)
    desc.font = .systemFont(ofSize: 15)
    hint.font = .systemFont(ofSize: 13)
    for v in [desc, hint] {
      v.alignment = .center
      v.textColor = .secondaryLabelColor
      v.maximumNumberOfLines = 4
    }
    let open = button("打开 iPhone 镜像", "o")
    start.target = self
    start.action = #selector(begin)
    start.keyEquivalent = "\r"
    open.controlSize = .large
    start.controlSize = .large
    let buttons = NSStackView(views: [open, start])
    buttons.spacing = 12
    monitors.target = self
    monitors.action = #selector(chooseMonitor)
    refreshMonitors()
    let destination = NSStackView(views: [NSTextField(labelWithString: "全屏显示器"), monitors])
    destination.spacing = 10
    monitors.widthAnchor.constraint(lessThanOrEqualToConstant: 420).isActive = true
    for v in [icon, title, desc, destination, buttons, hint] { intro.addArrangedSubview(v) }
    root.addSubview(intro)
    intro.translatesAutoresizingMaskIntoConstraints = false
    intro.centerXAnchor.constraint(equalTo: root.centerXAnchor).isActive = true
    intro.centerYAnchor.constraint(equalTo: root.centerYAnchor).isActive = true
    stage.contentView = canvas
    stage.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
    stage.title = "镜像放大 · 键盘直连"
    canvas.wantsLayer = true
    canvas.addSubview(feed.display)
    canvas.reveal = { [weak self] in self?.reveal() }
    controls.orientation = .horizontal
    controls.spacing = 8
    controls.edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
    controls.wantsLayer = true
    controls.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.96).cgColor
    controls.layer?.cornerRadius = 18
    controls.layer?.borderWidth = 0.8
    controls.layer?.borderColor = NSColor(white: 1, alpha: 0.19).cgColor
    sizes.selectedSegment = 0
    sizes.target = self
    sizes.action = #selector(sizeChoice(_:))
    sizes.refusesFirstResponder = true
    for (i, label) in ["保持比例，显示完整画面", "等比铺满，边缘会被裁掉", "非等比铺满，画面会变形", "原始像素，超出屏幕时等比缩小"].enumerated() {
      sizes.setToolTip(label, forSegment: i)
    }
    info.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
    info.textColor = NSColor(srgbRed: 0.52, green: 0.91, blue: 0.83, alpha: 1)
    zoomText.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
    zoomText.alignment = .center
    zoomText.widthAnchor.constraint(equalToConstant: 42).isActive = true
    for b in [trim, sharpen, flip] {
      b.state = b === flip ? .off : .on
      b.target = self
      b.action = #selector(enhancements)
      b.refusesFirstResponder = true
    }
    flip.toolTip = "仅翻转预览的上下方向，原窗口不变。再次点按可恢复。"
    trim.toolTip = "仅在已识别的横屏窗口中隐藏苹果标题栏和边框。关闭即可显示整个原窗口。"
    sharpen.toolTip = "放大时轻微增强文字和轮廓的对比度。"
    for child in [
      info, sizes, trim, sharpen, flip, button("−", "-"), zoomText, button("+", "+"),
      button("原窗点按", "o"),
      button("结束", "x"),
    ] as [NSView] { controls.addArrangedSubview(child) }
    canvas.addSubview(controls)
    controls.translatesAutoresizingMaskIntoConstraints = false
    controls.centerXAnchor.constraint(equalTo: canvas.centerXAnchor).isActive = true
    controls.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -24).isActive = true
    let pill = NSStackView(views: [button("回到大屏", "b"), button("结束", "x")])
    pill.edgeInsets = NSEdgeInsets(top: 7, left: 10, bottom: 7, right: 10)
    pill.wantsLayer = true
    inlay(pill)
    badge.contentView = pill
    badge.title = "镜像放大 · 原窗口"
    badge.isOpaque = false
    badge.backgroundColor = .clear
    feed.prepare()
    feed.notice = { [weak self] in self?.welcome($0) }
    feed.accepted = { [weak self] in self?.welcome("正在接收苹果镜像画面…") }
    feed.geometry = { [weak self] _, rect in self?.show(rect.size) }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(foreground), name: NSWorkspace.didActivateApplicationNotification,
      object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(screenChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    window.center()
    welcome("请先确认苹果原窗画面完整。若有绿块或重影，请断开镜像。")
    NSApp.activate(ignoringOtherApps: true)
  }
  func inlay(_ v: NSView) {
    v.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.95).cgColor
    v.layer?.cornerRadius = 15
  }
  func button(_ label: String, _ key: String) -> NSButton {
    let b = NSButton(title: label, target: self, action: #selector(clicked(_:)))
    b.identifier = NSUserInterfaceItemIdentifier(key)
    b.bezelStyle = .rounded
    b.refusesFirstResponder = true
    return b
  }
  @objc func begin() {
    if session {
      expand()
    } else {
      feed.present()
    }
  }
  @objc func clicked(_ b: NSButton) {
    switch b.identifier?.rawValue {
    case "o":
      if session {
        collapse()
        owner?.activate(options: [])
      } else if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: mirrorID) {
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
      }
    case "b": expand()
    case "x":
      feed.stop()
      welcome("已结束本地预览。")
      NSApp.activate(ignoringOtherApps: true)
    case "+", "-":
      if sizes.selectedSegment == 3 { sizes.selectedSegment = 0 }
      zoom = min(3, max(0.5, zoom + (b.identifier?.rawValue == "+" ? 0.05 : -0.05)))
      applyMode()
    default: break
    }
  }
  @objc func sizeChoice(_ s: NSSegmentedControl) {
    zoom = 1
    applyMode()
  }
  @objc func enhancements() {
    feed.display.flipVertical = flip.state == .on
    feed.display.sharpen = sharpen.state == .on
    feed.display.trim = trim.state == .on
    applyMode()
  }
  func updateReadout() {
    let original = CGRect(origin: .zero, size: phoneSize)
    let phone = Placement.phone(in: original)
    trim.isEnabled = phone != original
    let size = feed.display.trim ? phone.size : phoneSize
    info.stringValue = "\(Int(size.width)) × \(Int(size.height))"
    if session {
      if let screen = target {
        let out = screen.convertRectToBacking(screen.frame).size
        let dest = Placement.target(source: size, view: out, mode: feed.display.mode, zoom: zoom)
        hint.stringValue =
          "来源 \(info.stringValue) → 大屏 \(Int(dest.width.rounded())) × \(Int(dest.height.rounded())) 像素 · 切换应用自动隐藏"
      }
    }
  }
  func applyMode() {
    feed.display.mode = Sizing(rawValue: sizes.selectedSegment) ?? .fit
    feed.display.zoom = zoom
    updateReadout()
    zoomText.stringValue = String(Int((100 * zoom).rounded())) + "%"
    feed.display.drawFrame()
    reveal()
  }
  func expand() {
    guard let app = owner else {
      welcome("请先重新连接 iPhone 镜像。")
      return
    }
    expanded = true
    if app.isActive {
      sync()
    } else {
      NSApp.yieldActivation(to: app)
      app.activate(options: [])
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.sync() }
    }
  }
  func collapse() {
    expanded = false
    sync()
  }
  @objc func foreground() { sync() }
  @objc func spaceChanged() { sync() }
  @objc func screenChanged() {
    refreshMonitors()
    updateReadout()
    sync()
  }
  func sync() {
    guard session, let app = owner, app.isActive,
      NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
      let screen = target ?? NSScreen.main
    else {
      stage.orderOut(nil)
      badge.orderOut(nil)
      return
    }
    let bounds = screen.frame
    if expanded {
      badge.orderOut(nil)
      stage.setFrame(bounds, display: true)
      feed.display.frame = canvas.bounds
      stage.orderFrontRegardless()
      feed.display.drawFrame()
      let pixels = feed.display.convertToBacking(feed.display.bounds).size
      let visible = feed.display.pixels
      if pixels.width > 0 && visible.width > 0 {
        let rect = Placement.target(
          source: visible, view: pixels, mode: feed.display.mode, zoom: zoom)
        hint.stringValue =
          "来源 \(info.stringValue) → 大屏 \(Int(rect.width.rounded())) × \(Int(rect.height.rounded())) 像素 · 切换应用自动隐藏"
      }
      reveal()
    } else {
      stage.orderOut(nil)
      let size = badge.contentView!.fittingSize
      let rect = screen.visibleFrame
      badge.setFrame(
        NSRect(
          x: rect.maxX - size.width - 24, y: rect.minY + 24, width: size.width, height: size.height),
        display: true)
      badge.orderFrontRegardless()
    }
  }
  func welcome(_ message: String) {
    session = false
    expanded = false
    stage.orderOut(nil)
    badge.orderOut(nil)
    phoneSize = .zero
    flip.state = .off
    feed.display.flipVertical = false
    title.stringValue = "全屏看游戏，保留完整画面"
    desc.stringValue = "锁定 iPhone，在苹果的「iPhone 镜像」中打开游戏，把原窗放到最大。\n选择全屏显示器，然后只共享苹果镜像窗口。"
    hint.stringValue = message
    start.title = "选择镜像窗口"
    window.makeKeyAndOrderFront(nil)
  }
  func show(_ size: CGSize) {
    let first = !session
    let rotation = (phoneSize.width > phoneSize.height) != (size.width > size.height)
    phoneSize = size
    updateReadout()
    if first || rotation {
      zoom = 1
      sizes.selectedSegment = 0
      applyMode()
    }
    guard first else { return }
    session = true
    title.stringValue = "镜像已连接"
    desc.stringValue = "「完整」按比例居中，单击画面可唤出工具栏。\n点按和打字请用苹果原窗。可将原窗移到另一块屏幕，或选「原窗点按」。"
    updateReadout()
    start.title = "回到大屏"
    DispatchQueue.main.async { [weak self] in if self?.session == true { self?.expand() } }
  }
  func reveal() {
    guard stage.isVisible else { return }
    idle?.invalidate()
    controls.isHidden = false
    idle = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
      guard let self = self, self.stage.isVisible else { return }
      if self.controls.frame.contains(self.stage.mouseLocationOutsideOfEventStream) {
        self.reveal()
        return
      }
      self.controls.isHidden = true
    }
  }
  func windowWillClose(_ n: Notification) {
    if (n.object as? NSWindow) === window { NSApp.terminate(nil) }
  }
  func applicationWillTerminate(_ n: Notification) { feed.finish() }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = ZoomPlayer()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
