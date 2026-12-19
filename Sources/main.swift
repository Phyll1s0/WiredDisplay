import AVFoundation
import AppKit

let mint = NSColor(srgbRed: 0.38, green: 0.93, blue: 0.79, alpha: 1)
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
    if event.keyCode == 53 {
      press?("esc")
      return
    }
    if let k = event.charactersIgnoringModifiers?.lowercased(),
      ["r", "f", "m", "1", "2", "3", " "].contains(k)
    {
      if !event.isARepeat { press?(k) }
      return
    }
    super.keyDown(with: event)
  }
}
final class Player: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let feed = Stream()
  let view = Surface()
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 940, height: 568),
    styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
    backing: .buffered, defer: false)
  let controls = NSView(), info = NSStackView(), note = NSTextField(labelWithString: ""),
    hint = NSTextField(labelWithString: "")
  let icon = NSImageView()
  let sizes = NSSegmentedControl(
    labels: ["完整", "裁切铺满", "拉伸铺满"], trackingMode: .selectOne, target: nil, action: nil)
  let mute = NSButton(title: "声音开", target: nil, action: nil)
  let full = NSButton(title: "全屏", target: nil, action: nil)
  let retry = NSButton(title: "重连", target: nil, action: nil)
  let meta = NSTextField(labelWithString: "USB")
  private var hiddenTimer: Timer?
  private var live = false, muted = false, first = true
  private var lastState: Feed = .waiting
  private var lock: NSObjectProtocol?
  var isFull: Bool { window.styleMask.contains(.fullScreen) }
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
      withTitle: "退出有线投屏", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    for (title, key) in [
      ("重新连接", "r"), ("全屏 / 窗口", "f"), ("显示完整画面", "1"), ("裁切铺满", "2"), ("拉伸铺满", "3"), ("切换声音", "m"),
    ] {
      let item = actions.addItem(
        withTitle: title, action: #selector(menuCommand(_:)), keyEquivalent: key)
      item.target = self
    }
    actions.addItem(.separator())
    actions.addItem(
      withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    NSApp.mainMenu = menu
    window.delegate = self
    window.title = "有线投屏"
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.minSize = NSSize(width: 630, height: 370)
    window.collectionBehavior = [.fullScreenPrimary]
    window.acceptsMouseMovedEvents = true
    window.backgroundColor = .black
    window.contentView = view
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor.black.cgColor
    view.layer?.addSublayer(feed.layer)
    feed.layer.videoGravity = .resizeAspect
    info.orientation = .vertical
    info.spacing = 14
    icon.contentTintColor = mint
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.widthAnchor.constraint(equalToConstant: 68).isActive = true
    icon.heightAnchor.constraint(equalToConstant: 60).isActive = true
    note.font = .systemFont(ofSize: 23, weight: .semibold)
    hint.font = .systemFont(ofSize: 14)
    hint.textColor = .secondaryLabelColor
    hint.alignment = .center
    hint.maximumNumberOfLines = 3
    for child in [icon, note, hint] { info.addArrangedSubview(child) }
    view.addSubview(info)
    info.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      info.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      info.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 14),
    ])
    view.addSubview(controls)
    controls.wantsLayer = true
    controls.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.94).cgColor
    controls.layer?.cornerRadius = 19
    controls.layer?.borderColor = NSColor(white: 1, alpha: 0.14).cgColor
    controls.layer?.borderWidth = 0.8
    meta.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
    meta.textColor = mint
    meta.alignment = .center
    meta.frame = NSRect(x: 12, y: 17, width: 110, height: 18)
    controls.addSubview(meta)
    sizes.frame = NSRect(x: 128, y: 11, width: 220, height: 30)
    sizes.selectedSegment = 0
    sizes.target = self
    sizes.action = #selector(mode(_:))
    sizes.setToolTip("1  保留画面比例与全部内容", forSegment: 0)
    sizes.setToolTip("2  保留比例，裁去边缘", forSegment: 1)
    sizes.setToolTip("3  铺满窗口，画面比例会改变", forSegment: 2)
    controls.addSubview(sizes)
    for (i, b) in [retry, mute, full].enumerated() {
      b.bezelStyle = .rounded
      b.target = self
      b.action = #selector(button(_:))
      b.toolTip = ["重新连接  R", "切换手机声音  M", "切换全屏  F 或双击"][i]
      b.frame = NSRect(x: 352 + i * 78, y: 10, width: 78, height: 32)
      controls.addSubview(b)
    }
    view.resize = { [weak self] in self?.layout() }
    view.hover = { [weak self] in self?.showBar() }
    view.press = { [weak self] key in self?.key(key) }
    feed.update = { [weak self] state in self?.change(state) }
    layout()
    change(.waiting)
    window.center()
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    NSApp.activate(ignoringOtherApps: true)
    feed.run()
  }
  func layout() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    feed.layer.frame = view.bounds
    controls.frame = NSRect(x: round((view.bounds.width - 600) / 2), y: 26, width: 600, height: 52)
    CATransaction.commit()
  }
  func change(_ state: Feed) {
    lastState = state
    let wasLive = live
    var detail = ""
    var title = ""
    var symbol = "iphone"
    live = false
    switch state {
    case .waiting:
      title = "连接 iPhone"
      symbol = "cable.connector"
      detail = "用数据线连接 Mac，解锁 iPhone，出现提示时选择「信任」。\n识别到手机后会自动显示画面。"
    case .starting:
      title = "正在接收画面"
      symbol = "iphone.and.arrow.forward"
      detail = "请让 iPhone 保持解锁和亮屏，稍等几秒。"
    case .locked, .retrying:
      title = "等待手机画面"
      symbol = "iphone"
      detail = "请解锁 iPhone，打开游戏并保持亮屏。投屏会自动重试。\n若仍然黑屏，关闭其他投屏窗口，再按 R 重连。"
    case .blocked:
      title = "无法读取有线画面"
      symbol = "lock"
      detail = "请检查 Mac 的「隐私与安全性」权限和 iPhone 的信任提示。"
    case .busy:
      title = "无法单独连接 iPhone"
      symbol = "cable.connector"
      detail = "请只连接一台手机，关闭 QuickTime 预览或 iPhone 镜像。\n然后解锁手机，按 R 重连。"
    case .live(let w, let h, let audio):
      live = true
      meta.stringValue = "\(w) × \(h)"
      mute.isEnabled = audio
      mute.title = audio ? (muted ? "已静音" : "声音开") : "无音轨"
    }
    if !live {
      icon.image =
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        ?? NSImage(systemSymbolName: "iphone", accessibilityDescription: nil)
      note.stringValue = title
      hint.stringValue = detail
      meta.stringValue = "USB  ·  等待中"
      mute.isEnabled = false
    }
    info.isHidden = live
    feed.layer.isHidden = !live
    window.title = live ? "有线投屏 · " + meta.stringValue : "有线投屏 · " + title
    if live && !wasLive {
      lock = ProcessInfo.processInfo.beginActivity(
        options: [.idleDisplaySleepDisabled, .userInitiated], reason: "观看有线投屏")
    }
    if !live, let a = lock {
      ProcessInfo.processInfo.endActivity(a)
      lock = nil
    }
    showBar()
    if live && first {
      first = false
      if !isFull && window.isKeyWindow { window.toggleFullScreen(nil) }
    }
  }
  func showBar() {
    hiddenTimer?.invalidate()
    controls.isHidden = false
    if live {
      hiddenTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
        guard let self = self else { return }
        if self.controls.frame.contains(self.window.mouseLocationOutsideOfEventStream) {
          self.showBar()
          return
        }
        self.controls.isHidden = true
        if self.window.isKeyWindow { NSCursor.setHiddenUntilMouseMoves(true) }
      }
    }
  }
  @objc func button(_ sender: NSButton) {
    key(sender === mute ? "m" : sender === retry ? "r" : "f")
  }
  @objc func mode(_ sender: NSSegmentedControl) { key(String(sender.selectedSegment + 1)) }
  @objc func menuCommand(_ sender: NSMenuItem) { key(sender.keyEquivalent) }
  func key(_ key: String) {
    switch key {
    case "r": feed.reconnect()
    case "f", " ":
      first = false
      window.toggleFullScreen(nil)
    case "esc": if isFull { window.toggleFullScreen(nil) }
    case "1", "2", "3":
      let n = (Int(key) ?? 1) - 1
      sizes.selectedSegment = n
      feed.layer.videoGravity = [AVLayerVideoGravity.resizeAspect, .resizeAspectFill, .resize][n]
    case "m":
      if mute.isEnabled {
        muted.toggle()
        feed.volume(muted: muted)
        mute.title = muted ? "已静音" : "声音开"
      }
    default: break
    }
    window.makeFirstResponder(view)
    showBar()
  }
  func windowDidEnterFullScreen(_ notification: Notification) {
    full.title = "退出全屏"
    showBar()
  }
  func windowDidExitFullScreen(_ notification: Notification) {
    full.title = "全屏"
    showBar()
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let player = Player()
app.setActivationPolicy(.regular)
app.delegate = player
app.run()
