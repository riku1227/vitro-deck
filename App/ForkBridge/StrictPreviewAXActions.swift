import ApplicationServices

struct StrictPreviewAXIdentity: Equatable {
    let pid: pid_t
    let windowID: CGWindowID

    static func perform<Element>(
        _ target: Self, resolve: () -> Element?, identify: (Element) -> Self?, act: (Element) -> Bool
    ) -> Bool {
        guard let element = resolve(), identify(element) == target else { return false }
        return act(element)
    }
}

struct StrictPreviewAXActions {
    private let reader = AXWindowReader()
    private let focusExecutor = AccessibilityWindowActionExecutor()

    enum Action {
        case activate, minimize, close
    }

    func capabilities(pid: pid_t, windowID: CGWindowID) -> (activate: Bool, minimize: Bool, close: Bool) {
        guard let element = strictPreviewElement(pid: pid, windowID: windowID),
              strictPreviewIdentity(of: element) == StrictPreviewAXIdentity(pid: pid, windowID: windowID) else {
            return (false, false, false)
        }
        let minimized = reader.boolAttribute(kAXMinimizedAttribute as CFString, from: element, maxAttempts: 1)
        var settable = DarwinBoolean(false)
        let canMinimize = minimized == false &&
            AXUIElementIsAttributeSettable(element, kAXMinimizedAttribute as CFString, &settable) == .success &&
            settable.boolValue
        let canClose = previewCloseButton(of: element).map {
            reader.boolAttribute(kAXEnabledAttribute as CFString, from: $0, maxAttempts: 1) != false
        } ?? false
        return (true, canMinimize, canClose)
    }

    /// Every mutating call goes through this identity check. Recovery by title, bounds or app
    /// activation could hit a sibling if the window disappears while the request is in flight.
    func perform(_ action: Action, pid: pid_t, windowID: CGWindowID) -> Bool {
        guard let element = strictPreviewElement(pid: pid, windowID: windowID) else { return false }
        let target = StrictPreviewAXIdentity(pid: pid, windowID: windowID)
        func withExactWindow(_ act: (AXUIElement) -> Bool) -> Bool {
            StrictPreviewAXIdentity.perform(target, resolve: { element }, identify: strictPreviewIdentity, act: act)
        }
        switch action {
        case .activate:
            if reader.boolAttribute(kAXMinimizedAttribute as CFString, from: element, maxAttempts: 1) == true {
                guard withExactWindow({
                    AXUIElementSetAttributeValue($0, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success
                }) else { return false }
            }
            let focused = withExactWindow { _ in focusExecutor.focusWindowEarly(pid: pid, cgWindowID: windowID) }
            let raised = withExactWindow { AXUIElementPerformAction($0, kAXRaiseAction as CFString) == .success }
            return focused || raised
        case .minimize:
            return withExactWindow {
                AXUIElementSetAttributeValue($0, kAXMinimizedAttribute as CFString, kCFBooleanTrue) == .success
            }
        case .close:
            guard let button = previewCloseButton(of: element) else { return false }
            var buttonPID: pid_t = 0
            guard AXUIElementGetPid(button, &buttonPID) == .success, buttonPID == pid else { return false }
            // A button has no CGWindowID. Re-read its owning window and compare its current
            // close button just before pressing to pin the operation to that same AX element.
            return withExactWindow { exactWindow in
                guard let latest = previewCloseButton(of: exactWindow), CFEqual(latest, button) else { return false }
                return withExactWindow { _ in
                    AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
                }
            }
        }
    }

    private func previewCloseButton(of element: AXUIElement) -> AXUIElement? {
        reader.elementAttribute(kAXCloseButtonAttribute as CFString, from: element, maxAttempts: 1)
    }

    private func strictPreviewElement(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
        guard AXIsProcessTrusted() else { return nil }
        if let cached = AXElementCache.shared.element(pid: pid, cgWindowID: windowID),
           strictPreviewIdentity(of: cached) == StrictPreviewAXIdentity(pid: pid, windowID: windowID) {
            return cached
        }
        return reader.captureHandle(forPID: pid, cgWindowID: windowID, messagingTimeout: 0.05)?.element
    }

    private func strictPreviewIdentity(of element: AXUIElement) -> StrictPreviewAXIdentity? {
        var pid: pid_t = 0
        guard AXIsProcessTrusted(), AXUIElementGetPid(element, &pid) == .success else { return nil }
        AXUIElementSetMessagingTimeout(element, 0.05)
        guard let windowID = AXWindowReader.cgWindowID(for: element), windowID != 0 else { return nil }
        return StrictPreviewAXIdentity(pid: pid, windowID: windowID)
    }
}
