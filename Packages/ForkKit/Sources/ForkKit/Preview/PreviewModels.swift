import CoreGraphics
import Foundation

public struct PreviewWindowIdentity: Hashable, Sendable {
    public let windowID: CGWindowID
    public let pid: Int32
    public let trackerGeneration: String

    public init(windowID: CGWindowID, pid: Int32, trackerGeneration: String) {
        self.windowID = windowID
        self.pid = pid
        self.trackerGeneration = trackerGeneration
    }
}

public struct PreviewWindow: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case minimized, otherDesktop
    }

    public let identity: PreviewWindowIdentity
    public let title: String
    public let status: Status?

    public init(identity: PreviewWindowIdentity, title: String, status: Status?) {
        self.identity = identity
        self.title = title
        self.status = status
    }
}

public struct PreviewSubject: Equatable, Sendable {
    public let id: String
    public let appName: String
    public let windowCount: Int
    public let windows: [PreviewWindow]

    public init(id: String, appName: String, windowCount: Int, windows: [PreviewWindow]) {
        self.id = id
        self.appName = appName
        self.windowCount = windowCount
        self.windows = windows
    }
}

public enum PreviewWindowAction: CaseIterable, Sendable {
    case activate, minimize, close
}

struct PreviewCaptureStamp: Equatable, Sendable {
    let window: PreviewWindowIdentity
    let hoverGeneration: UInt64
    let settingsGeneration: UInt64
    let authorized: Bool

    func accepts(_ current: Self?) -> Bool { authorized && self == current }

    func commit(current: () -> Self?, cache: () -> Void, discard: () -> Void, display: () -> Void) {
        guard accepts(current()) else { return }
        cache()
        guard accepts(current()) else {
            discard()
            return
        }
        display()
    }

    static func presentation(mode: ForkPreviewMode, authorized: Bool) -> ForkPreviewMode {
        mode == .thumbnail && !authorized ? .metadataOnly : mode
    }
}
