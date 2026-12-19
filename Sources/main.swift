import AVFoundation
import AppKit
import Metal

let mint = NSColor(srgbRed: 0.38, green: 0.93, blue: 0.79, alpha: 1)
final class Player: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let feed = Stream()
  let view = Surface()
  private let enhanced = MTLCreateSystemDefaultDevice() == nil ? nil : PixelView(frame: .zero)
  private let quality = NSSegmentedControl(
    labels: ["原始", "清晰", "加强", "AI 超分"], trackingMode: .selectOne, target: nil, action: nil)
  private var comparison = 1
  private let qualityKey = "wired.quality.v15"
  private var neural: NeuralScaler?
  private var timingID = 0
  private var samples = [(gpu: Double, wall: Double)]()
  private var warming = 0
  private var lastAI: Bool?
  private let performance = NSTextField(labelWithString: "")
  private var sourceSize = CGSize.zero
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 940, height: 568),
    styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
    backing: .buffered, defer: false)
  let controls = NSView(), info = NSStackView(), note = NSTextField(labelWithString: ""),
    hint = NSTextField(labelWithString: "")
  let icon = NSImageView()
  let sizes = NSSegmentedControl(
    labels: ["完整", "裁切", "拉伸", "原像素"], trackingMode: .selectOne, target: nil, action: nil)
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
      ("重新连接", "r"), ("全屏 / 窗口", "f"), ("显示完整画面", "1"), ("裁切铺满", "2"), ("拉伸铺满", "3"), ("原像素", "4"),
      ("切换声音", "m"), ("原始画质", "o"), ("清晰画质", "c"), ("加强画质", "e"),
      ("对比 AI 超分", "a"),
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
    window.minSize = NSSize(width: 870, height: 370)
    window.collectionBehavior = [.fullScreenPrimary]
    window.acceptsMouseMovedEvents = true
    window.backgroundColor = .black
    window.contentView = view
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor.black.cgColor
    view.layer?.addSublayer(feed.layer)
    feed.layer.videoGravity = .resizeAspect
    if let enhanced {
      if let url = Bundle.main.url(forResource: "Upscale", withExtension: "metal"),
        enhanced.gpu.supportsFamily(.apple4)
      {
        neural = try? NeuralScaler(device: enhanced.gpu, sourceURL: url)
      }
      enhanced.frame = view.bounds
      enhanced.trim = false
      enhanced.limitLatency = true
      enhanced.isHidden = true
      view.addSubview(enhanced)
      enhanced.renderFailed = { [weak self] in
        guard let self else { return }
        self.quality.selectedSegment = 0
        self.qualityChanged()
      }
      feed.frames.consume = { [weak self] image in
        guard let self, self.useEnhancement, let enhanced = self.enhanced else { return }
        let frame = CGRect(
          x: 0, y: 0, width: CVPixelBufferGetWidth(image),
          height: CVPixelBufferGetHeight(image))
        enhanced.isHidden = false
        enhanced.display(image, content: frame)
      }
    }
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
    meta.frame = NSRect(x: 12, y: 24, width: 110, height: 18)
    controls.addSubview(meta)
    performance.frame = NSRect(x: 8, y: 8, width: 118, height: 15)
    performance.alignment = .center
    performance.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
    performance.textColor = .secondaryLabelColor
    controls.addSubview(performance)
    sizes.frame = NSRect(x: 124, y: 11, width: 232, height: 30)
    sizes.selectedSegment = 0
    sizes.target = self
    sizes.action = #selector(mode(_:))
    sizes.setToolTip("1  保留画面比例与全部内容", forSegment: 0)
    sizes.setToolTip("2  保留比例，裁去边缘", forSegment: 1)
    sizes.setToolTip("3  铺满窗口，画面比例会改变", forSegment: 2)
    sizes.setToolTip("4  单个源像素对应单个屏幕像素，空间不够时等比缩小", forSegment: 3)
    controls.addSubview(sizes)
    quality.frame = NSRect(x: 366, y: 11, width: 235, height: 30)
    if neural == nil { quality.segmentCount = 3 }
    for (index, tip) in [
      "O  系统原始画面", "C  轻度锐化", "E  加强文字和轮廓的对比",
      "A  对比带局部锐化的 AI 超分与上次画质。两个方向均放大超过 1.2 倍时启动 CNN。",
    ].enumerated()
    where index < quality.segmentCount {
      quality.setToolTip(tip, forSegment: index)
    }
    quality.target = self
    quality.action = #selector(qualityChanged)
    quality.refusesFirstResponder = true
    let saved = UserDefaults.standard.object(forKey: qualityKey) as? Int ?? (neural == nil ? 1 : 3)
    quality.selectedSegment =
      enhanced == nil ? 0 : ((0..<quality.segmentCount).contains(saved) ? saved : 1)
    if quality.selectedSegment != 3 { comparison = quality.selectedSegment }
    controls.addSubview(quality)
    for (i, b) in [retry, mute, full].enumerated() {
      b.bezelStyle = .rounded
      b.target = self
      b.action = #selector(button(_:))
      b.toolTip = ["重新连接  R", "切换手机声音  M", "切换全屏  F 或双击"][i]
      b.frame = NSRect(x: 604 + i * 80, y: 10, width: 80, height: 32)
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
    let screen = view.convertToBacking(view.bounds)
    feed.layer.contentsScale = window.backingScaleFactor
    if sizes.selectedSegment == 3 && sourceSize.width > 0 {
      let native = Placement.target(source: sourceSize, view: screen.size, mode: .native)
      feed.layer.frame = view.convertFromBacking(native)
    } else {
      feed.layer.frame = view.bounds
    }
    enhanced?.frame = view.bounds
    controls.frame = NSRect(x: round((view.bounds.width - 856) / 2), y: 26, width: 856, height: 52)
    CATransaction.commit()
  }
  private var useEnhancement: Bool {
    live && enhanced != nil && sizes.selectedSegment != 3 && quality.selectedSegment > 0
  }
  @objc func qualityChanged() {
    if quality.selectedSegment != 3 { comparison = quality.selectedSegment }
    UserDefaults.standard.set(quality.selectedSegment, forKey: qualityKey)
    configureVideo()
    window.makeFirstResponder(view)
    showBar()
  }
  private func configureVideo() {
    timingID &+= 1
    let token = timingID
    warming = 8
    samples.removeAll(keepingCapacity: true)
    lastAI = nil
    if live { window.title = "有线投屏 · " + meta.stringValue }
    performance.stringValue = sizes.selectedSegment == 3 ? "按 1 恢复画质" : ""
    performance.toolTip = nil
    enhanced?.customRender = nil
    enhanced?.onTiming = nil
    if !useEnhancement || quality.selectedSegment != 3 { neural?.clear() }
    quality.isEnabled = enhanced != nil && sizes.selectedSegment != 3
    feed.frames.setEnabled(useEnhancement)
    if useEnhancement {
      enhanced?.mode = Sizing(rawValue: sizes.selectedSegment) ?? .fit
      enhanced?.strength = quality.selectedSegment == 2 ? 0.68 : 0.36
      if quality.selectedSegment == 3, let neural {
        enhanced?.customRender = { image, context, texture, mode, cmd in
          neural.encode(image, context: context, into: texture, mode: mode, on: cmd)
        }
      }
      enhanced?.onTiming = { [weak self] applied, gpu, wall in
        guard let self, self.timingID == token else { return }
        self.recordTiming(applied, gpu, wall)
      }
    } else {
      enhanced?.isHidden = true
      enhanced?.clear()
    }
    layout()
    if useEnhancement { enhanced?.drawFrame() }
  }
  private func recordTiming(_ ai: Bool, _ gpu: Double, _ wall: Double) {
    guard gpu > 0 && gpu.isFinite && wall.isFinite else { return }
    if lastAI != ai {
      lastAI = ai
      samples.removeAll(keepingCapacity: true)
      warming = 8
      performance.stringValue = ai ? "AI 运行中" : (quality.selectedSegment == 2 ? "加强缩放" : "清晰缩放")
    }
    if warming > 0 {
      warming -= 1
      return
    }
    samples.append((gpu, wall))
    guard samples.count == 90 else { return }
    let g = samples.map { $0.gpu }.sorted()
    let e = samples.map { $0.wall }.sorted()
    samples.removeAll(keepingCapacity: true)
    let name = ai ? "AI" : (quality.selectedSegment == 2 ? "加强" : "清晰")
    performance.stringValue = name + String(format: " GPU %.1f ms", g[45])
    let detail = String(
      format: "90 帧 GPU 中位 %.2f ms，P95 %.2f ms。提交前至完成中位 %.2f ms，P95 %.2f ms。未含 USB 传输和显示扫描。", g[45],
      g[85], e[45], e[85])
    performance.toolTip =
      (!ai && quality.selectedSegment == 3 ? "AI 暂未启用，当前使用清晰缩放。请放大窗口或全屏。\n" : "") + detail
    window.title = "有线投屏 · " + meta.stringValue + " · " + name + " · " + detail
  }
  func windowDidChangeBackingProperties(_ notification: Notification) { layout() }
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
      sourceSize = CGSize(width: w, height: h)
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
    configureVideo()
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
    case "o", "c", "e", "a", "q":
      if quality.isEnabled {
        switch key {
        case "o": quality.selectedSegment = 0
        case "c": quality.selectedSegment = 1
        case "e": quality.selectedSegment = 2
        case "a":
          guard neural != nil else { return }
          quality.selectedSegment = quality.selectedSegment == 3 ? comparison : 3
        default: quality.selectedSegment = (quality.selectedSegment + 1) % quality.segmentCount
        }
        qualityChanged()
      }
    case "1", "2", "3", "4":
      let n = (Int(key) ?? 1) - 1
      sizes.selectedSegment = n
      feed.layer.videoGravity =
        [AVLayerVideoGravity.resizeAspect, .resizeAspectFill, .resize, .resizeAspect][n]
      configureVideo()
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
