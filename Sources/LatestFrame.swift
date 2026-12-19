import CoreVideo
import Foundation

/// Only one pending buffer, even when the window server or the GPU is busy.
/// Never post one main-queue task per captured frame during a display stall.
final class LatestFrame {
  private let lock = NSLock()
  private var pending: CVPixelBuffer?
  private var scheduled = false
  private var enabled = false
  private var generation = 0
  var consume: ((CVPixelBuffer) -> Void)?

  func setEnabled(_ value: Bool) {
    lock.lock()
    enabled = value
    if !value {
      generation &+= 1
      pending = nil
      scheduled = false
    }
    lock.unlock()
  }
  func offer(_ image: CVPixelBuffer) {
    lock.lock()
    guard enabled else {
      lock.unlock()
      return
    }
    pending = image
    guard !scheduled else {
      lock.unlock()
      return
    }
    scheduled = true
    let token = generation
    lock.unlock()
    DispatchQueue.main.async { [weak self] in self?.deliver(token) }
  }
  private func deliver(_ token: Int) {
    lock.lock()
    guard generation == token else {
      lock.unlock()
      return
    }
    let image = pending
    pending = nil
    scheduled = false
    lock.unlock()
    if let image { consume?(image) }
  }
}
