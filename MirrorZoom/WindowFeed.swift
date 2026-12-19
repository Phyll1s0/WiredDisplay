import AVFoundation
import AppKit
import ScreenCaptureKit

let mirrorID = "com.apple.ScreenContinuity"

final class WindowFeed: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCStreamOutput {
  let display = PixelView(frame: .zero)
  private(set) var owner: pid_t?
  private let picker = SCContentSharingPicker.shared
  private var current: SCStream?
  private var lastContent = CGRect.zero
  private var timeout: Timer?
  var geometry: ((CGSize, CGRect) -> Void)?
  var notice: ((String) -> Void)?
  var accepted: (() -> Void)?
  func prepare() {
    var config = SCContentSharingPickerConfiguration()
    config.allowedPickerModes = [.singleWindow]
    config.excludedBundleIDs = [Bundle.main.bundleIdentifier!]
    config.allowsChangingSelectedContent = false
    picker.defaultConfiguration = config
    picker.add(self)
    picker.isActive = true
  }
  func present() { picker.present(using: .window) }
  func finish() {
    stop()
    picker.remove(self)
    picker.isActive = false
  }
  func stop() {
    timeout?.invalidate()
    let previous = current
    current = nil
    previous?.stopCapture(completionHandler: nil)
    display.clear()
    owner = nil
    lastContent = .zero
  }
  func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
    DispatchQueue.main.async { if self.current == nil { self.notice?("已取消选择。请重新选择镜像窗口。") } }
  }
  func contentSharingPickerStartDidFailWithError(_ error: Error) {
    DispatchQueue.main.async { if self.current == nil { self.notice?("系统选取器未能启动，请再次点「选择镜像窗口」。") } }
  }
  func contentSharingPicker(
    _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
  ) {
    DispatchQueue.main.async { self.start(filter) }
  }
  private func start(_ filter: SCContentFilter) {
    stop()
    guard filter.style == .window, filter.includedWindows.count == 1,
      filter.includedWindows[0].owningApplication?.bundleIdentifier == mirrorID
    else {
      notice?("请选择苹果的「iPhone 镜像」窗口。其他窗口不会显示。")
      return
    }
    owner = filter.includedWindows[0].owningApplication?.processID
    accepted?()
    let config = SCStreamConfiguration()
    let pointSize = filter.contentRect.size
    let natural = max(pointSize.width, pointSize.height) * CGFloat(filter.pointPixelScale)
    // Reserve enough space for the maximum iPhone 15 Pro landscape
    // window on macOS 27 even when sharing starts in portrait.
    let minimum = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? 2586 : 2048
    let side = min(4096, max(minimum, Int(ceil(natural / 2)) * 2))
    config.width = side
    config.height = side
    config.captureResolution = .best
    config.scalesToFit = false
    config.preservesAspectRatio = true
    config.ignoreShadowsSingleWindow = true
    config.showsCursor = false
    config.capturesAudio = false
    config.queueDepth = 3
    config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
    config.pixelFormat = kCVPixelFormatType_32BGRA
    let s = SCStream(filter: filter, configuration: config, delegate: self)
    current = s
    do {
      try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
    } catch {
      stop()
      notice?("未能建立预览，请重新选择镜像窗口。")
      return
    }
    timeout = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
      guard let self = self, self.lastContent == .zero else { return }
      self.stop()
      self.notice?("没有收到画面。请确认原窗口已连接且没有最小化，然后重选。")
    }
    s.startCapture { [weak self, weak s] error in
      guard error != nil else { return }
      DispatchQueue.main.async {
        guard let self = self, let s = s, self.current === s else { return }
        self.stop()
        self.notice?("系统未能开始共享此窗口，请再次点「选择镜像窗口」。")
      }
    }
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    DispatchQueue.main.async {
      guard self.current === stream else { return }
      self.stop()
      self.notice?("窗口共享已结束。请重新选择镜像窗口。")
    }
  }
  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard current === stream, type == .screen, sample.isValid,
      let buffer = sample.imageBuffer,
      let info =
        (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
        as? [[SCStreamFrameInfo: Any]])?.first,
      let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete
    else { return }
    let size = CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))
    guard let rawRect = info[.contentRect] as? NSDictionary,
      let area = CGRect(dictionaryRepresentation: rawRect), !area.isEmpty
    else { return }
    let scale = (info[.scaleFactor] as? NSNumber)?.doubleValue ?? 1
    let pixels = Placement.crop(area: area, scale: scale, surface: size)
    guard !pixels.isEmpty else { return }
    if lastContent != pixels {
      timeout?.invalidate()
      lastContent = pixels
      geometry?(size, pixels)
    }
    display.display(buffer, content: pixels)
  }
}
