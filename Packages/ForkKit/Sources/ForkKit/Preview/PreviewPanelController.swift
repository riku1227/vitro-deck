import AppKit
import Combine
import QuartzCore

public struct PreviewAnchor: Equatable, Sendable {
    public let screenID: UInt32
    public let screenFrame: CGRect
    public let barFrame: CGRect
    public let itemFrame: CGRect
    public let scale: CGFloat
    public let level: Int

    public init(screenID: UInt32, screenFrame: CGRect, barFrame: CGRect, itemFrame: CGRect, scale: CGFloat, level: Int) {
        self.screenID = screenID
        self.screenFrame = screenFrame
        self.barFrame = barFrame
        self.itemFrame = itemFrame
        self.scale = scale
        self.level = level
    }
}

public struct PreviewCandidate: Equatable, Sendable {
    public let subject: PreviewSubject
    public let anchor: PreviewAnchor

    public init(subject: PreviewSubject, anchor: PreviewAnchor) {
        self.subject = subject
        self.anchor = anchor
    }
}

@MainActor
public final class PreviewPanelController: NSObject {
    public struct Host {
        let lease: (Bool) -> Void
        let isCurrent: (PreviewWindowIdentity) -> Bool
        let capabilities: (PreviewWindow) -> Set<PreviewWindowAction>
        let perform: (PreviewWindowAction, PreviewWindow) -> Bool

        public init(lease: @escaping (Bool) -> Void, isCurrent: @escaping (PreviewWindowIdentity) -> Bool,
                    capabilities: @escaping (PreviewWindow) -> Set<PreviewWindowAction>,
                    perform: @escaping (PreviewWindowAction, PreviewWindow) -> Bool) {
            self.lease = lease
            self.isCurrent = isCurrent
            self.capabilities = capabilities
            self.perform = perform
        }
    }

    public enum Interruption {
        case reorder, externalDrop, resize, accessory, menu, lifecycle
    }

    public private(set) var ownerScreenID: UInt32?
    public var isVisible: Bool { current != nil && panel.isVisible }
    public var isKey: Bool { panel.isKeyWindow }

    private let pointerLocation: @MainActor () -> CGPoint
    private var settings: ForkFeatureSettings
    private var settingsSubscription: AnyCancellable?
    private var hosts: [UUID: Host] = [:]
    private var owner: UUID?
    private var leaseActive = false

    private var machine = HoverPreviewStateMachine()
    private var candidate: PreviewCandidate?
    private var current: PreviewCandidate?
    private var triangle: SafeTrianglePolicy?
    private var lastItemPoint: CGPoint?
    private var deadlineTask: Task<Void, Never>?
    private var scheduledDeadline: TimeInterval?
    private var rehit: (() -> Void)?

    private let panel = PreviewWindowPanel()
    private var card: HoverPreviewCardView?
    private var focusReturn: (() -> Void)?
    private var pointerPressed = false
    private var needsRender = false
    private var fading = false
    private var presentationGeneration: UInt64 = 0
    private var monitors: [Any] = []
    private var trackingMenus: Set<ObjectIdentifier> = []
    private var memoryPressure: (any DispatchSourceMemoryPressure)?

    private let cache = ThumbnailCache()
    private var liveWindows: Set<PreviewWindowIdentity> = []
    private let capture = WindowCaptureProvider()
    private var image: CGImage?
    private var capabilities: [PreviewWindowIdentity: Set<PreviewWindowAction>] = [:]
    private var hoverGeneration: UInt64 = 0
    private var settingsGeneration: UInt64 = 0
    private var authorized = false
    private var captureRejected = false
    private var permissionPoll: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?

    public init(store: ForkSettingsStore, pointerLocation: @escaping @MainActor () -> CGPoint = { NSEvent.mouseLocation }) {
        self.pointerLocation = pointerLocation
        settings = store.settings
        super.init()
        panel.onEscape = { [weak self] in self?.reset(restoreFocus: true) }
        panel.onKeyWindowLost = { [weak self] in self?.reset() }
        panel.onPress = { [weak self] pressed in self?.setPanelPress(pressed) }
        panel.moveFocus = { [weak self] direction in self?.moveFocus(direction) }
        panel.performFocusedAction = { [weak self] in self?.performFocusedAction() ?? false }
        settingsSubscription = store.changes.dropFirst().sink { [weak self] in self?.apply($0) }
    }

    public func attach(_ id: UUID, host: Host) {
        if hosts.isEmpty { startLifecycleObservers() }
        hosts[id] = host
    }

    public func detach(_ id: UUID, screenID: UInt32?) {
        if owner == id, screenID == nil || screenID == ownerScreenID { reset() }
        // A delayed detach from the old screen can arrive after the same host moved.
        guard owner != id else { return }
        hosts[id] = nil
        if hosts.isEmpty {
            stopLifecycleObservers()
            purge()
        }
    }

    public func hover(_ next: PreviewCandidate?, from id: UUID, at pointer: CGPoint? = nil) {
        guard settings.previewMode != .off, hosts[id] != nil, trackingMenus.isEmpty else { return }
        guard focusReturn == nil else {
            if owner == id, let next, next.subject.id == current?.subject.id,
               next.subject != current?.subject { present(next) }
            return
        }
        if owner != id || (next != nil && next?.anchor.screenID != ownerScreenID) {
            guard let next else { return }
            reset()
            owner = id
            ownerScreenID = next.anchor.screenID
        }
        candidate = next
        pointerMoved(pointer ?? pointerLocation())
    }

    @discardableResult
    public func openFromKeyboard(_ next: PreviewCandidate, from id: UUID, restoreFocus: @escaping () -> Void) -> Bool {
        guard settings.previewMode != .off, hosts[id] != nil, trackingMenus.isEmpty,
              !(owner == id && machine.isScrolling) else { return false }
        reset()
        owner = id
        ownerScreenID = next.anchor.screenID
        candidate = next
        focusReturn = restoreFocus
        machine.openFromKeyboard(next.subject.id)
        present(next)
        guard isVisible else {
            reset()
            return false
        }
        panel.makeKeyAndOrderFront(nil)
        focus(index: 0)
        updateLease(at: pointerLocation())
        return true
    }

    public func interrupt(_ reason: Interruption, from id: UUID? = nil) {
        guard id == nil || id == owner else { return }
        switch reason {
        case .reorder: machine.interrupt(.reorder)
        case .externalDrop: machine.interrupt(.externalDrop)
        case .resize: machine.interrupt(.resize)
        case .accessory: machine.interrupt(.accessory)
        case .menu: machine.interrupt(.menu)
        case .lifecycle: break
        }
        reset()
    }

    public func scroll(from id: UUID, screenID: UInt32, gestureActive: Bool, rehit: @escaping () -> Void) {
        guard settings.previewMode != .off, hosts[id] != nil, trackingMenus.isEmpty else { return }
        if owner != id || ownerScreenID != screenID {
            reset()
            owner = id
            ownerScreenID = screenID
        }
        candidate = nil
        focusReturn = nil
        machine.scroll(at: now, gestureActive: gestureActive)
        setLease(false)
        hide(animated: false)
        self.rehit = rehit
        scheduleDeadline()
    }

    public func updateLiveWindows(_ live: Set<PreviewWindowIdentity>) {
        if !liveWindows.isSubset(of: live) { capture.invalidateInventory() }
        liveWindows = live
        cache.retainOnly(live)
        guard let subject = current?.subject ?? candidate?.subject,
              subject.windows.allSatisfy({ !live.contains($0.identity) }) else { return }
        reset()
    }

    /// Called by the settings UI after its explicit authorization action.
    public func recheckAfterPermissionRequest() {
        captureRejected = false
        recheckAuthorization()
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func probePointer() {
        pointerMoved(pointerLocation())
    }

    private func pointerMoved(_ point: CGPoint) {
        if let current, panel.frame.contains(point), current.anchor.screenFrame.contains(point) {
            triangle = nil
            machine.keepVisible()
        } else if focusReturn == nil, !pointerPressed {
            let time = now
            if let current, current.anchor.itemFrame.contains(point) {
                lastItemPoint = point
                triangle = nil
                machine.keepVisible()
            } else if let origin = lastItemPoint {
                triangle = SafeTrianglePolicy(origin: origin, startedAt: time)
                lastItemPoint = nil
            }
            if let next = candidate, next.anchor.barFrame.contains(point),
               next.anchor.itemFrame.insetBy(dx: -4, dy: 0).contains(point) {
                let protected = current?.subject.id != next.subject.id && inTriangle(point, at: time)
                if protected {
                    machine.leave(at: time, protectedUntil: triangle?.deadline)
                } else {
                    machine.hover(next.subject.id, at: time, delay: Double(settings.openDelayMs) / 1000)
                    if machine.visibleID == next.subject.id { present(next) }
                }
            } else {
                let protected = inTriangle(point, at: time)
                machine.leave(at: time, protectedUntil: protected ? triangle?.deadline : nil)
            }
        }
        updateLease(at: point)
        scheduleDeadline()
    }

    private func inTriangle(_ point: CGPoint, at time: TimeInterval) -> Bool {
        guard let current else { return false }
        return triangle?.contains(point, panel: panel.frame, screen: current.anchor.screenFrame, at: time) == true
    }

    private func scheduleDeadline() {
        let deadline = machine.deadline
        guard scheduledDeadline != deadline else { return }
        deadlineTask?.cancel()
        deadlineTask = nil
        scheduledDeadline = deadline
        guard let deadline else { return }
        let nanoseconds = UInt64(max(0, (deadline - now) * 1_000_000_000).rounded(.up))
        deadlineTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: nanoseconds) } catch { return }
            self?.deadlineReached()
        }
    }

    private func deadlineReached() {
        scheduledDeadline = nil
        deadlineTask = nil
        let pointer = pointerLocation()
        let wasScrolling = machine.isScrolling
        let wasVisible = machine.visibleID != nil
        machine.advance(to: now)
        if wasScrolling, !machine.isScrolling {
            let rehit = self.rehit
            self.rehit = nil
            rehit?()
        } else if wasVisible, machine.visibleID == nil {
            if let next = candidate, next.anchor.itemFrame.insetBy(dx: -4, dy: 0).contains(pointer) {
                machine.hover(next.subject.id, at: now, delay: 0)
                present(next)
            } else if let current, panel.frame.contains(pointer) {
                machine.openFromKeyboard(current.subject.id)
            } else {
                reset(animated: true)
                return
            }
        } else if let candidate, machine.visibleID == candidate.subject.id {
            if candidate.anchor.itemFrame.insetBy(dx: -4, dy: 0).contains(pointer) {
                present(candidate)
            } else {
                reset()
            }
        }
        updateLease(at: pointerLocation())
        scheduleDeadline()
    }

    private func present(_ next: PreviewCandidate) {
        guard let owner, let host = hosts[owner],
              let first = next.subject.windows.first,
              next.subject.windows.contains(where: { host.isCurrent($0.identity) }) else {
            reset()
            return
        }
        guard next != current else { return }
        let previous = current
        let stateChanged = previous?.subject.windows.first?.status != first.status
        let changed = previous?.subject.id != next.subject.id ||
            previous?.subject.windows.map(\.identity) != next.subject.windows.map(\.identity)
        if changed {
            stopCapture()
            hoverGeneration += 1
            lastItemPoint = nil
            triangle = nil
        }
        if stateChanged && !changed {
            capture.cancel()
            hoverGeneration += 1
        }
        current = next
        recheckAuthorization(updatePresentation: false)
        if changed || stateChanged {
            capabilities = Dictionary(uniqueKeysWithValues: next.subject.windows.map { ($0.identity, host.capabilities($0)) })
            image = cachedImage()
        }

        let slide = changed ? previous.map { next.anchor.itemFrame.midX >= $0.anchor.itemFrame.midX ? 1 : -1 } : nil
        render(opening: previous == nil, slide: slide)
        if changed || stateChanged {
            startCaptureIfEligible()
        }
        let pointer = pointerLocation()
        if next.anchor.itemFrame.contains(pointer) { lastItemPoint = pointer }
        startPointerMonitors()
    }

    private func render(opening: Bool = false, slide: Int? = nil) {
        guard let current else { return }
        if pointerPressed {
            needsRender = true
            return
        }
        needsRender = false
        let size = HoverPreviewCardView.size(for: current.subject, image: image)
        let frame = SafeTrianglePolicy.panelFrame(size: size, centeredOn: current.anchor.itemFrame.midX,
                                                  bar: current.anchor.barFrame, screen: current.anchor.screenFrame)
        let priorFocus = focusedIndex
        let card = HoverPreviewCardView(size: frame.size, subject: current.subject, image: image, capabilities: capabilities) {
            [weak self] action, window in self?.perform(action, window: window)
        }
        let appearance = NSWorkspace.shared
        let glassAvailable: Bool
        if #available(macOS 26, *) { glassAvailable = true } else { glassAvailable = false }
        let material = GlassAppearancePolicy.resolve(
            fullWidth: false, glassEnabled: settings.liquidGlassEnabled, glassAvailable: glassAvailable,
            style: settings.glassStyle, reduceTransparency: appearance.accessibilityDisplayShouldReduceTransparency,
            increaseContrast: appearance.accessibilityDisplayShouldIncreaseContrast
        ).material
        presentationGeneration += 1
        fading = false
        self.card = card
        card.onPointerBoundary = { [weak self] in self?.probePointer() }
        panel.keyboardInteraction = focusReturn != nil
        panel.contentView = GlassSurfaceContainer.host(card, frame: CGRect(origin: .zero, size: frame.size),
                                                       material: material, cornerRadius: 14)
        panel.level = NSWindow.Level(rawValue: current.anchor.level + 1)
        panel.ignoresMouseEvents = false
        panel.setFrame(frame, display: true)
        let duration = opening ? 0.140 : 0.100
        panel.alphaValue = opening ? 0 : 1
        if !panel.isVisible { panel.orderFrontRegardless() }

        let motion = !appearance.accessibilityDisplayShouldReduceMotion
        if opening || slide != nil {
            let animation: CABasicAnimation
            if opening && motion {
                animation = CABasicAnimation(keyPath: "transform.scale")
                animation.fromValue = 0.97
                animation.toValue = 1
            } else if let slide, motion {
                animation = CABasicAnimation(keyPath: "transform.translation.x")
                animation.fromValue = CGFloat(slide) * 12
                animation.toValue = 0
            } else {
                animation = CABasicAnimation(keyPath: "opacity")
                animation.fromValue = opening ? 1 : 0.55
                animation.toValue = 1
            }
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            card.wantsLayer = true
            card.layer?.add(animation, forKey: "previewAppearance")
        }
        if opening {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        }
        if panel.isKeyWindow { focus(index: priorFocus ?? 0) }
    }

    private func perform(_ action: PreviewWindowAction, window: PreviewWindow) {
        guard let owner, let host = hosts[owner],
              current?.subject.windows.contains(window) == true, host.isCurrent(window.identity) else { return }
        if host.perform(action, window), action != .minimize { reset() }
    }

    private var enabledButtons: [NSButton] { card?.actionButtons.filter(\.isEnabled) ?? [] }
    private var focusedIndex: Int? { enabledButtons.firstIndex { $0 === panel.firstResponder } }

    private func focus(index: Int) {
        let buttons = enabledButtons
        guard !buttons.isEmpty else { return }
        let button = buttons[min(index, buttons.count - 1)]
        if panel.makeFirstResponder(button) {
            NSAccessibility.post(element: button, notification: .focusedUIElementChanged)
        }
    }

    private func moveFocus(_ direction: Int) {
        let count = enabledButtons.count
        guard count > 0 else { return }
        let index = focusedIndex ?? (direction > 0 ? -1 : 0)
        focus(index: (index + direction + count) % count)
    }

    private func performFocusedAction() -> Bool {
        guard let button = panel.firstResponder as? NSButton, button.isEnabled else { return false }
        button.performClick(nil)
        return true
    }

    private func setPanelPress(_ pressed: Bool) {
        guard current != nil else { return }
        pointerPressed = pressed
        if pressed {
            machine.panelPressed()
            scheduleDeadline()
        } else {
            machine.panelReleased()
            if needsRender { render() }
            probePointer()
        }
    }

    private func updateLease(at pointer: CGPoint) {
        if let current {
            let inScreen = current.anchor.screenFrame.contains(pointer)
            setLease(pointerPressed || (inScreen &&
                (current.anchor.barFrame.contains(pointer) || panel.frame.contains(pointer) || inTriangle(pointer, at: now))))
        } else {
            setLease(!machine.isScrolling && candidate?.anchor.barFrame.contains(pointer) == true)
        }
    }

    private func setLease(_ active: Bool) {
        guard active != leaseActive else { return }
        leaseActive = active
        if let owner { hosts[owner]?.lease(active) }
    }

    private func reset(restoreFocus: Bool = false, animated: Bool = false) {
        let restore = restoreFocus ? focusReturn : nil
        focusReturn = nil
        deadlineTask?.cancel()
        deadlineTask = nil
        scheduledDeadline = nil
        machine = HoverPreviewStateMachine()
        candidate = nil
        rehit = nil
        setLease(false)
        owner = nil
        ownerScreenID = nil
        hide(animated: animated)
        if animated && cache.totalBytes > 0 { startPermissionPoll() }
        restore?()
    }

    private func hide(animated: Bool) {
        let hadCard = current != nil
        current = nil
        card = nil
        capabilities = [:]
        triangle = nil
        lastItemPoint = nil
        pointerPressed = false
        needsRender = false
        image = nil
        stopCapture()
        stopPointerMonitors()
        panel.ignoresMouseEvents = true
        panel.keyboardInteraction = false
        presentationGeneration += 1
        if animated, hadCard, panel.isVisible {
            let generation = presentationGeneration
            fading = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.100
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.presentationGeneration == generation else { return }
                    self.orderOut()
                }
            }
        } else if hadCard || fading || panel.isVisible {
            orderOut()
        }
    }

    private func orderOut() {
        fading = false
        panel.orderOut(nil)
        panel.contentView = nil
    }

    private func startPointerMonitors() {
        guard monitors.isEmpty else { return }
        panel.acceptsMouseMovedEvents = true
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.probePointer() }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            self?.probePointer()
            return event
        }) { monitors.append(monitor) }
    }

    private func stopPointerMonitors() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
    }

    private func apply(_ update: ForkFeatureSettings) {
        settings = update
        settingsGeneration += 1
        stopCapture(discardInventory: update.previewMode != .thumbnail)
        if update.previewMode != .thumbnail {
            cache.removeAll()
            card?.discardThumbnail()
        }
        if update.previewMode == .off {
            reset()
        } else {
            recheckAuthorization(updatePresentation: false)
            image = cachedImage()
            render()
            startCaptureIfEligible()
        }
    }

    private func recheckAuthorization(updatePresentation: Bool = true) {
        var preflight = false
        if #available(macOS 14, *), settings.previewMode == .thumbnail {
            preflight = CGPreflightScreenCaptureAccess()
            if !preflight { captureRejected = false }
        }
        let next = preflight && !captureRejected
        guard next != authorized else { return }
        authorized = next
        settingsGeneration += 1
        if !authorized { purge() }
        if updatePresentation {
            image = cachedImage()
            render()
            startCaptureIfEligible()
        }
    }

    private var effectiveMode: ForkPreviewMode {
        PreviewCaptureStamp.presentation(mode: settings.previewMode, authorized: authorized)
    }

    private func cachedImage() -> CGImage? {
        guard effectiveMode == .thumbnail, let subject = current?.subject, subject.windowCount == 1,
              let window = subject.windows.first else { return nil }
        return cache.image(for: window.identity)
    }

    private func stamp() -> PreviewCaptureStamp? {
        guard effectiveMode == .thumbnail, let current, current.subject.windowCount == 1,
              let window = current.subject.windows.first, let owner,
              hosts[owner]?.isCurrent(window.identity) == true else { return nil }
        return PreviewCaptureStamp(window: window.identity, hoverGeneration: hoverGeneration,
                                   settingsGeneration: settingsGeneration, authorized: authorized)
    }

    private func requestCapture() {
        guard let stamp = stamp(), let current, current.subject.windows.first?.status == nil else { return }
        capture.capture(stamp, scale: current.anchor.scale) { [weak self] result in self?.received(result, stamp: stamp) }
    }

    private func received(_ result: WindowCaptureProvider.Result, stamp: PreviewCaptureStamp) {
        recheckAuthorization()
        guard stamp.accepts(self.stamp()) else { return }
        switch result {
        case .denied:
            captureRejected = true
            recheckAuthorization()
            return
        case .unavailable:
            image = current?.subject.windows.first?.status == nil ? nil : cachedImage()
        case .image(let thumbnail):
            stamp.commit(current: {
                CGPreflightScreenCaptureAccess() ? self.stamp() : nil
            }, cache: {
                cache.insert(thumbnail, for: stamp.window)
            }, discard: {
                cache.remove(stamp.window)
            }, display: {
                image = thumbnail
                render()
            })
            recheckAuthorization()
            return
        }
        render()
    }

    private func startCaptureIfEligible() {
        guard settings.previewMode == .thumbnail, current != nil else { return }
        startPermissionPoll()
        requestCapture()
        refreshTask?.cancel()
        refreshTask = nil
        if authorized, settings.periodicRefreshEnabled, current?.subject.windowCount == 1 {
            refreshTask = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 1_500_000_000) } catch { return }
                    self?.recheckAuthorization()
                    self?.requestCapture()
                }
            }
        }
    }

    private func startPermissionPoll() {
        guard permissionPoll == nil else { return }
        permissionPoll = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 500_000_000) } catch { return }
                guard let self else { return }
                guard self.current != nil || self.cache.totalBytes > 0 else {
                    self.permissionPoll = nil
                    return
                }
                self.recheckAuthorization()
            }
        }
    }

    private func stopCapture(discardInventory: Bool = false) {
        capture.cancel(discardInventory: discardInventory)
        permissionPoll?.cancel()
        permissionPoll = nil
        refreshTask?.cancel()
        refreshTask = nil
    }

    private func purge() {
        hoverGeneration += 1
        stopCapture(discardInventory: true)
        cache.removeAll()
        card?.discardThumbnail()
        image = nil
    }

    private func startLifecycleObservers() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(environmentChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(clearSensitiveState), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(clearSensitiveState), name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(clearSensitiveState), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(appearanceChanged), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(authorizationMayHaveChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(environmentChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(clearSensitiveState),
                                               name: NSApplication.willTerminateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuTrackingBegan(_:)),
                                               name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(menuTrackingEnded(_:)),
                                               name: NSMenu.didEndTrackingNotification, object: nil)
        let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        pressure.setEventHandler { [weak self] in
            guard let self else { return }
            self.purge()
            self.render()
        }
        pressure.resume()
        memoryPressure = pressure
    }

    private func stopLifecycleObservers() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        memoryPressure?.cancel()
        memoryPressure = nil
        trackingMenus.removeAll()
    }

    @objc private func environmentChanged() { reset() }
    @objc private func clearSensitiveState() {
        reset()
        purge()
    }
    @objc private func appearanceChanged() { render() }
    @objc private func menuTrackingBegan(_ notification: Notification) {
        if let menu = notification.object as? NSMenu { trackingMenus.insert(ObjectIdentifier(menu)) }
        interrupt(.menu)
    }

    @objc private func menuTrackingEnded(_ notification: Notification) {
        if let menu = notification.object as? NSMenu { trackingMenus.remove(ObjectIdentifier(menu)) }
    }
    @objc private func authorizationMayHaveChanged() { recheckAuthorization() }
}

private final class PreviewWindowPanel: NSPanel {
    var keyboardInteraction = false
    var onEscape: (() -> Void)?
    var onKeyWindowLost: (() -> Void)?
    var onPress: ((Bool) -> Void)?
    var moveFocus: ((Int) -> Void)?
    var performFocusedAction: (() -> Bool)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isFloatingPanel = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { keyboardInteraction }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func resignKey() {
        super.resignKey()
        if keyboardInteraction { onKeyWindowLost?() }
    }

    override func sendEvent(_ event: NSEvent) {
        if keyboardInteraction, event.type == .keyDown {
            switch event.keyCode {
            case 53: onEscape?(); return
            case 48: moveFocus?(event.modifierFlags.contains(.shift) ? -1 : 1); return
            case 123, 126: moveFocus?(-1); return
            case 124, 125: moveFocus?(1); return
            case 36, 49, 76:
                if performFocusedAction?() == true { return }
            default: break
            }
        }
        if event.type == .leftMouseDown {
            onPress?(true)
            defer { onPress?(false) }
            super.sendEvent(event)
        } else {
            super.sendEvent(event)
        }
    }
}
