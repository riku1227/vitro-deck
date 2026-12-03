import CoreGraphics
import Foundation

@MainActor
final class WindowCaptureProvider {
    enum Result {
        case image(CGImage), unavailable, denied
    }

    private struct Request {
        let stamp: PreviewCaptureStamp
        let scale: CGFloat
        let completion: (Result) -> Void
    }

    private let screenshot = SCScreenshotCaptureAdapter()
    private var active: Task<Void, Never>?
    private var activeStamp: PreviewCaptureStamp?
    private var pending: Request?

    func capture(_ stamp: PreviewCaptureStamp, scale: CGFloat, completion: @escaping (Result) -> Void) {
        guard stamp.authorized, activeStamp != stamp, pending?.stamp != stamp else { return }
        pending = Request(stamp: stamp, scale: scale, completion: completion)
        active?.cancel()
        startNext()
    }

    func cancel(discardInventory: Bool = false) {
        pending = nil
        activeStamp = nil
        active?.cancel()
        if discardInventory { screenshot.invalidate() }
    }

    func invalidateInventory() { screenshot.invalidate() }

    private func startNext() {
        guard active == nil, let request = pending else { return }
        pending = nil
        activeStamp = request.stamp
        active = Task {
            let result = await screenshot.capture(request.stamp.window, scale: request.scale)
            let cancelled = Task.isCancelled
            active = nil
            activeStamp = nil
            if !cancelled { request.completion(result) }
            startNext()
        }
    }
}
