import Foundation

struct HoverPreviewStateMachine {
    enum Conflict: CaseIterable {
        case reorder, externalDrop, resize, accessory, menu
    }

    private enum Phase {
        case idle, pending(String, TimeInterval), visible(String), closing(String, grace: TimeInterval, protection: TimeInterval?)
    }

    private var phase = Phase.idle
    private var pressed = false
    private var scrolling = false
    private var scrollDeadline: TimeInterval?

    var visibleID: String? {
        switch phase {
        case .visible(let id), .closing(let id, _, _): return id
        default: return nil
        }
    }

    var deadline: TimeInterval? {
        switch phase {
        case .pending(_, let time): return time
        case .closing(_, let grace, let protection): return max(grace, protection ?? grace)
        default: return scrollDeadline
        }
    }

    var isScrolling: Bool { scrolling || scrollDeadline != nil }

    mutating func hover(_ id: String, at now: TimeInterval, delay: TimeInterval, protected: Bool = false) {
        guard !isScrolling, !pressed, !protected else { return }
        if visibleID != nil || delay == 0 {
            phase = .visible(id)
        } else if case .pending(let pendingID, _) = phase, pendingID == id {
            return
        } else {
            phase = .pending(id, now + delay)
        }
    }

    mutating func leave(at now: TimeInterval, protectedUntil: TimeInterval? = nil) {
        guard !pressed else { return }
        switch phase {
        case .pending: phase = .idle
        case .visible(let id): phase = .closing(id, grace: now + 0.150, protection: protectedUntil)
        case .closing(let id, let grace, _): phase = .closing(id, grace: grace, protection: protectedUntil)
        case .idle: break
        }
    }

    mutating func keepVisible() {
        if let id = visibleID { phase = .visible(id) }
    }

    mutating func openFromKeyboard(_ id: String) {
        guard !isScrolling else { return }
        phase = .visible(id)
    }

    mutating func panelPressed() {
        guard visibleID != nil else { return }
        pressed = true
        keepVisible()
    }

    mutating func panelReleased() { pressed = false }

    mutating func interrupt(_ conflict: Conflict) {
        phase = .idle
        pressed = false
    }

    mutating func scroll(at now: TimeInterval, gestureActive: Bool) {
        phase = .idle
        pressed = false
        scrolling = gestureActive
        scrollDeadline = gestureActive ? nil : now + 0.180
    }

    mutating func advance(to now: TimeInterval) {
        guard let deadline, now >= deadline else { return }
        if scrollDeadline != nil { scrollDeadline = nil }
        switch phase {
        case .pending(let id, _): phase = .visible(id)
        case .closing: phase = .idle
        default: break
        }
    }
}
