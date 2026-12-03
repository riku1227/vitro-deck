import CoreGraphics
import Foundation
import ScreenCaptureKit

@MainActor
final class SCScreenshotCaptureAdapter {
    // Store the inventory behind an availability-neutral type for the macOS 12 fallback.
    private var inventory: Any?
    private var inventoryTime = TimeInterval.zero
    private var inventoryGeneration: UInt64 = 0

    func invalidate() {
        inventory = nil
        inventoryGeneration += 1
    }

    func capture(_ target: PreviewWindowIdentity, scale: CGFloat) async -> WindowCaptureProvider.Result {
        guard #available(macOS 14, *) else { return .unavailable }
        guard !Task.isCancelled, CGPreflightScreenCaptureAccess() else { return .denied }
        do {
            let windows: [SCWindow]
            let now = ProcessInfo.processInfo.systemUptime
            if let cached = inventory as? [SCWindow], now - inventoryTime < 1.5 {
                windows = cached
            } else {
                let generation = inventoryGeneration
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard !Task.isCancelled, generation == inventoryGeneration else { return .unavailable }
                guard CGPreflightScreenCaptureAccess() else { return .denied }
                windows = content.windows
                inventory = windows
                inventoryTime = ProcessInfo.processInfo.systemUptime
            }

            guard let window = windows.first(where: {
                $0.windowID == target.windowID && $0.owningApplication?.processID == target.pid
                    && $0.frame.width > 1 && $0.frame.height > 1
            }), !Task.isCancelled else { return .unavailable }
            guard CGPreflightScreenCaptureAccess() else { return .denied }

            let frame = window.frame
            let imageScale = min(244 * scale / frame.width, 148 * scale / frame.height,
                                 520 / max(frame.width, frame.height))
            let configuration = SCStreamConfiguration()
            configuration.width = max(1, Int((frame.width * imageScale).rounded(.down)))
            configuration.height = max(1, Int((frame.height * imageScale).rounded(.down)))
            configuration.showsCursor = false
            if #available(macOS 14.2, *) { configuration.ignoreShadowsSingleWindow = true }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            return .image(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration))
        } catch {
            let failure = error as NSError
            let denialCodes = [SCStreamError.userDeclined, .missingEntitlements, .userStopped].map(\.rawValue)
            if (failure.domain == SCStreamErrorDomain && denialCodes.contains(failure.code))
                || !CGPreflightScreenCaptureAccess() {
                return .denied
            }
            return .unavailable
        }
    }
}
