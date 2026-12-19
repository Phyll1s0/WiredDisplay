import AVFoundation
import CoreMediaIO
import Foundation
import QuartzCore

// Stay local. Only the muxed iOS display is eligible, never a webcam or microphone.
enum Feed: Equatable {
  case waiting, starting, locked, retrying, busy, blocked
  case live(Int, Int, Bool)
}
final class Stream: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  let layer = AVSampleBufferDisplayLayer()
  let frames = LatestFrame()
  private let queue = DispatchQueue(label: "local.display.ios", qos: .userInteractive)
  private var session: AVCaptureSession?
  private var video: AVCaptureVideoDataOutput?
  private var speaker: AVCaptureAudioPreviewOutput?
  private var source: AVCaptureDevice?
  private var timer: DispatchSourceTimer?
  private var state: Feed?
  private var quiet = false
  private var lastFrame = 0.0, lastVisible = 0.0, lastCheck = 0.0, started = 0.0, retryAt = 0.0
  private var failures = 0, dark = false, good = false
  var update: ((Feed) -> Void)?
  private var now: Double { ProcessInfo.processInfo.systemUptime }
  func run() {
    queue.async { [self] in
      var prop = CMIOObjectPropertyAddress(
        mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
        mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal), mElement: 0)
      var yes: UInt32 = 1
      CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil, 4, &yes)
      let t = DispatchSource.makeTimerSource(queue: queue)
      t.schedule(deadline: .now(), repeating: .seconds(1))
      t.setEventHandler { [weak self] in self?.poll() }
      timer = t
      t.resume()
    }
  }
  private func status(_ next: Feed) {
    if state == next { return }
    state = next
    DispatchQueue.main.async { [weak self] in self?.update?(next) }
  }
  func reconnect() {
    queue.async { [self] in
      failures = 0
      status(.retrying)
      stop()
      retryAt = now + 0.35
    }
  }
  func volume(muted: Bool) {
    queue.async { [self] in
      quiet = muted
      speaker?.volume = muted ? 0 : 0.65
    }
  }
  private func stop() {
    video?.setSampleBufferDelegate(nil, queue: nil)
    session?.stopRunning()
    video = nil
    speaker = nil
    source = nil
    session = nil
    layer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
  }
  private func retry(_ next: Feed) {
    stop()
    failures += 1
    retryAt = now + min(9.0, Double(failures))
    status(next)
  }
  private func poll() {
    let t = now
    if t < retryAt { return }
    if let s = session, let phone = source {
      if !phone.isConnected {
        stop()
        failures = 0
        status(.waiting)
        return
      }
      if !s.isRunning || phone.isSuspended {
        if t - started > 5 { retry(.retrying) }
        return
      }
      let silent = t - max(lastFrame, started)
      let blank = dark && t - max(lastVisible, started) > 3.0
      if silent > 4 || blank {
        status(.locked)
        if silent > 10 || (blank && t - max(lastVisible, started) > 12) { retry(.locked) }
      }
      return
    }
    let phones = AVCaptureDevice.DiscoverySession(
      deviceTypes: [.external], mediaType: .muxed, position: .unspecified
    ).devices.filter {
      $0.isConnected && !$0.isContinuityCamera && $0.modelID == "iOS Device"
        && $0.manufacturer.hasPrefix("Apple")
    }
    guard let phone = phones.first else {
      status(.waiting)
      failures = 0
      return
    }
    if phones.count > 1 || phone.isInUseByAnotherApplication {
      status(.busy)
      return
    }
    status(.starting)
    do {
      let input = try AVCaptureDeviceInput(device: phone)
      let s = AVCaptureSession()
      s.beginConfiguration()
      if s.canSetSessionPreset(.high) { s.sessionPreset = .high }
      guard s.canAddInput(input) else {
        s.commitConfiguration()
        retry(.busy)
        return
      }
      s.addInput(input)
      let out = AVCaptureVideoDataOutput()
      out.alwaysDiscardsLateVideoFrames = true
      if out.availableVideoPixelFormatTypes.contains(
        kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
      {
        out.videoSettings = [
          kCVPixelBufferPixelFormatTypeKey as String:
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ]
      }
      guard s.canAddOutput(out) else {
        s.commitConfiguration()
        retry(.retrying)
        return
      }
      s.addOutput(out)
      out.setSampleBufferDelegate(self, queue: queue)
      let audio = AVCaptureAudioPreviewOutput()
      if s.canAddOutput(audio) {
        s.addOutput(audio)
        audio.volume = quiet ? 0 : 0.65
        speaker = audio
      }
      s.commitConfiguration()
      session = s
      video = out
      source = phone
      dark = false
      good = false
      lastVisible = 0
      lastCheck = 0
      lastFrame = 0
      started = now
      s.startRunning()
      started = now
    } catch {
      let code = (error as NSError).code
      retry(code == AVError.applicationIsNotAuthorizedToUseDevice.rawValue ? .blocked : .busy)
    }
  }
  // Only sample sparse brightness values for black-frame recovery. No screenshots or recordings.
  private func isDark(_ p: CVPixelBuffer) -> Bool {
    let format = CVPixelBufferGetPixelFormatType(p)
    let yuv =
      format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
      || format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
    guard yuv || format == kCVPixelFormatType_32BGRA else { return false }
    guard CVPixelBufferLockBaseAddress(p, .readOnly) == kCVReturnSuccess else { return false }
    defer { CVPixelBufferUnlockBaseAddress(p, .readOnly) }
    let w = CVPixelBufferGetWidth(p)
    let h = CVPixelBufferGetHeight(p)
    guard w > 32 && h > 32,
      let base = yuv ? CVPixelBufferGetBaseAddressOfPlane(p, 0) : CVPixelBufferGetBaseAddress(p)
    else { return false }
    let strideBytes =
      yuv ? CVPixelBufferGetBytesPerRowOfPlane(p, 0) : CVPixelBufferGetBytesPerRow(p)
    let bytes = base.assumingMemoryBound(to: UInt8.self)
    let limit: UInt8 = format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ? 23 : 8
    for j in 1..<24 {
      let row = bytes.advanced(by: (h * j / 24) * strideBytes)
      for i in 1..<32 {
        let x = w * i / 32
        if yuv {
          if row[x] > limit { return false }
        } else if max(row[4 * x], row[4 * x + 1], row[4 * x + 2]) > limit {
          return false
        }
      }
    }
    return true
  }
  func captureOutput(
    _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard output === video, let p = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    let t = now
    lastFrame = t
    if t - lastCheck > (dark ? 0.13 : 0.5) || !good {
      lastCheck = t
      dark = isDark(p)
      if !dark {
        lastVisible = t
        good = true
        failures = 0
      }
    }
    let renderer = layer.sampleBufferRenderer
    if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
    if renderer.isReadyForMoreMediaData {
      if let arr = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true)
        as? [NSMutableDictionary], let first = arr.first
      {
        first[kCMSampleAttachmentKey_DisplayImmediately] = true
      }
      renderer.enqueue(sampleBuffer)
    }
    if !dark {
      status(
        .live(
          CVPixelBufferGetWidth(p), CVPixelBufferGetHeight(p),
          speaker?.connection(with: .audio) != nil))
    }
    if good { frames.offer(p) }
  }
}
