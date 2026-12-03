import AppKit
import ApplicationServices
import Combine
import ForkKit
import SwiftUI

@MainActor
enum ForkPreviewBridge {
    static let controller = PreviewPanelController(store: ForkPreferences.store)
}

@MainActor
final class ForkPreviewAttachment {
    private let id = UUID()
    private weak var panel: NSPanel?
    private let runtime: AppRuntime
    private let shadowInset: () -> CGFloat
    private let enabled: () -> Bool
    private let actions = StrictPreviewAXActions()
    private var observations: Set<AnyCancellable> = []
    private var inputMonitor: Any?
    private var rehit: (() -> Void)?
    private var keyboard: (() -> Bool)?
    private var scrollInProgress = false
    private var reportedCandidate: PreviewCandidate?
    private var confirmedCandidate: PreviewCandidate?
    private var attached = true

    init(panel: NSPanel, unit: PanelCoordinator) {
        self.panel = panel
        runtime = unit.runtime
        shadowInset = { [weak unit] in unit?.dockShadowInset ?? 0 }
        enabled = { [weak unit] in
            guard let unit else { return false }
            return !unit.isSuspendedForPermissionLoss && !unit.layoutChangeActive
                && unit.dragController.draggingPayload == nil && !unit.drawerWantsOpen
                && !unit.folderPopupWantsOpen && !unit.isTaskbarMenuOpen
        }
        ForkPreviewBridge.controller.attach(id, host: .init(
            lease: { [weak unit] in unit?.setAutoHideInhibitor(.hoverPreview, active: $0) },
            isCurrent: { [weak self] in self?.currentRecord($0) != nil },
            capabilities: { [weak self] in self?.capabilities($0) ?? [] },
            perform: { [weak self] in self?.perform($0, window: $1) == true }
        ))

        runtime.$snapshot.sink { snapshot in
            ForkPreviewBridge.controller.updateLiveWindows(Set(snapshot.windows.values.flatMap(\.previewIdentities)))
        }.store(in: &observations)
        runtime.$hasRequiredPermissions.removeDuplicates().sink { [weak self] trusted in
            if !trusted { self?.interrupt(.lifecycle) }
        }.store(in: &observations)
        unit.dragController.$draggingPayload.map { $0 != nil }.removeDuplicates().dropFirst()
            .sink { [weak self] dragging in
                if dragging {
                    self?.interrupt(.reorder, globally: true)
                } else {
                    DispatchQueue.main.async { [weak self] in self?.rehit?() }
                }
            }.store(in: &observations)
        ForkPreferences.store.changes.map(\.previewMode).removeDuplicates().sink { [weak self] mode in
            self?.setInputMonitoring(mode != .off)
        }.store(in: &observations)
    }

    func detach() {
        guard attached else { return }
        attached = false
        observations.removeAll()
        setInputMonitoring(false)
        rehit = nil
        keyboard = nil
        ForkPreviewBridge.controller.detach(id, screenID: nil)
    }

    func interrupt(_ reason: PreviewPanelController.Interruption, globally: Bool = false) {
        ForkPreviewBridge.controller.interrupt(reason, from: globally ? nil : id)
    }

    private var acceptsInput: Bool {
        attached && panel?.isVisible == true && runtime.hasRequiredPermissions && enabled()
    }

    private var screenID: UInt32? {
        (panel?.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    func candidate(subject: PreviewSubject, frame: CGRect) -> PreviewCandidate? {
        guard let panel, let screen = panel.screen, let screenID, !frame.isEmpty else { return nil }
        let bar = panel.frame.insetBy(dx: shadowInset(), dy: shadowInset())
        let anchor = PreviewAnchor(screenID: screenID, screenFrame: screen.frame, barFrame: bar, itemFrame: frame,
                                   scale: screen.backingScaleFactor, level: panel.level.rawValue)
        return PreviewCandidate(subject: subject, anchor: anchor)
    }

    func hover(_ candidate: PreviewCandidate?) {
        reportedCandidate = candidate
        confirmedCandidate = candidate.map(confirmStates)
        ForkPreviewBridge.controller.hover(acceptsInput ? confirmedCandidate : nil, from: id)
    }

    func pointerMoved(_ pointer: CGPoint?, itemID: String?) {
        guard let pointer, let candidate = reportedCandidate, candidate.subject.id == itemID,
              candidate.anchor.screenID == screenID, acceptsInput else {
            ForkPreviewBridge.controller.hover(nil, from: id)
            return
        }
        let controller = ForkPreviewBridge.controller
        if controller.ownerScreenID != candidate.anchor.screenID { confirmedCandidate = confirmStates(in: candidate) }
        controller.hover(confirmedCandidate, from: id, at: pointer)
    }

    func openFromKeyboard(_ candidate: PreviewCandidate, restoreFocus: @escaping () -> Void) -> Bool {
        guard acceptsInput else { return false }
        return ForkPreviewBridge.controller.openFromKeyboard(confirmStates(in: candidate), from: id) { [weak self] in
            guard self?.acceptsInput == true else { return }
            self?.panel?.makeKey()
            restoreFocus()
        }
    }

    func connectInput(rehit: @escaping () -> Void, keyboard: @escaping () -> Bool) {
        self.rehit = rehit
        self.keyboard = keyboard
    }

    func disconnectInput() {
        rehit = nil
        keyboard = nil
    }

    private func setInputMonitoring(_ enabled: Bool) {
        if enabled && inputMonitor == nil {
            inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .keyDown]) { [weak self] event in
                self?.routeInput(event) == true ? nil : event
            }
        } else if !enabled {
            if let inputMonitor { NSEvent.removeMonitor(inputMonitor) }
            inputMonitor = nil
            scrollInProgress = false
            reportedCandidate = nil
            confirmedCandidate = nil
        }
    }

    private func routeInput(_ event: NSEvent) -> Bool {
        guard acceptsInput, ForkPreferences.store.settings.previewMode != .off else {
            scrollInProgress = false
            return false
        }
        if event.type == .keyDown {
            guard event.window === panel, panel?.isKeyWindow == true,
                  event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
                  event.keyCode == 126 || event.keyCode == 49 else { return false }
            return keyboard?() == true
        }

        guard let screenID, let panel else { return false }
        let phase = event.momentumPhase.isEmpty ? event.phase : event.momentumPhase
        let continued = scrollInProgress && !phase.isEmpty && ForkPreviewBridge.controller.ownerScreenID == screenID
        guard continued || event.window === panel else { return false }
        let active = !phase.intersection([.began, .changed, .stationary]).isEmpty
        let horizontal = event.scrollingDeltaX != 0 ||
            (!event.hasPreciseScrollingDeltas && event.scrollingDeltaY != 0)
        guard horizontal || scrollInProgress else { return false }
        scrollInProgress = active
        ForkPreviewBridge.controller.scroll(from: id, screenID: screenID, gestureActive: active) { [weak self] in
            self?.rehit?()
        }
        return false
    }

    private func confirmStates(in candidate: PreviewCandidate) -> PreviewCandidate {
        let subject = candidate.subject
        let confirmed = subject.windows.map { window in
            if window.status == .minimized { return window }
            let status: PreviewWindow.Status? = LiveAbsentSeatProber.confirmsOtherDesktop(for: window.identity.windowID)
                ? .otherDesktop : nil
            return PreviewWindow(identity: window.identity, title: window.title, status: status)
        }
        return PreviewCandidate(subject: PreviewSubject(id: subject.id, appName: subject.appName,
                                                        windowCount: subject.windowCount, windows: confirmed),
                                anchor: candidate.anchor)
    }

    private func currentRecord(_ identity: PreviewWindowIdentity) -> WindowRecord? {
        let windows = runtime.snapshot.windows
        let key = WindowID(rawValue: "cgw-\(identity.windowID)")
        if let record = windows[key] {
            return record.previewIdentity == identity ? record : nil
        }
        return windows.values.first {
            $0.pid == identity.pid && $0.groupID == identity.trackerGeneration &&
                $0.previewIdentities.contains(identity)
        }
    }

    private func capabilities(_ window: PreviewWindow) -> Set<PreviewWindowAction> {
        guard currentRecord(window.identity) != nil else { return [] }
        let supported = actions.capabilities(pid: window.identity.pid, windowID: window.identity.windowID)
        var result: Set<PreviewWindowAction> = []
        if supported.activate { result.insert(.activate) }
        if supported.minimize { result.insert(.minimize) }
        if supported.close { result.insert(.close) }
        return result
    }

    private func perform(_ action: PreviewWindowAction, window: PreviewWindow) -> Bool {
        guard acceptsInput, let record = currentRecord(window.identity) else { return false }
        let strictAction: StrictPreviewAXActions.Action
        switch action {
        case .activate: strictAction = .activate
        case .minimize: strictAction = .minimize
        case .close: strictAction = .close
        }
        return actions.perform(strictAction, pid: record.pid, windowID: window.identity.windowID)
    }
}

extension WindowRecord {
    fileprivate var previewIdentity: PreviewWindowIdentity? {
        guard let cgWindowID, cgWindowID != 0, status != .closedPending, status != .disappeared else { return nil }
        // The tracker assigns a new seat token when a physical window is admitted. The current
        // CGWindowID separates active tabs in the same seat.
        return PreviewWindowIdentity(windowID: cgWindowID, pid: pid, trackerGeneration: groupID)
    }

    fileprivate var previewIdentities: [PreviewWindowIdentity] {
        guard let previewIdentity else { return [] }
        return [previewIdentity] + backgroundTabs.map { tab in
            PreviewWindowIdentity(windowID: tab.windowID, pid: pid, trackerGeneration: groupID)
        }
    }
}

extension DockStripView {
    func previewSubject(for entry: StripEntry) -> PreviewSubject? {
        guard forkPreview != nil, forkPreviewSettings.settings.previewMode != .off else { return nil }
        let snapshot = runtime.snapshot
        let records: [WindowRecord]
        switch entry {
        case .window(let item) where !item.isAppLevelFallback:
            let ids = [item.actionWindowID] + item.memberWindowIDs.filter { $0 != item.actionWindowID }
            records = ids.compactMap { snapshot.windows[WindowID(rawValue: $0)] }
        case .window(let item):
            records = snapshot.orderedWindowIDs.compactMap { snapshot.windows[$0] }.filter { $0.pid == item.pid }
        case .messagingApp(let bundleID, let main):
            let mainID = main.map { WindowID(rawValue: $0.actionWindowID) }
            let ids = [mainID].compactMap { $0 } + snapshot.orderedWindowIDs.filter { $0 != mainID }
            records = ids.compactMap { snapshot.windows[$0] }.filter { $0.bundleIdentifier == bundleID }
        case .keptApp(let bundleID):
            records = snapshot.orderedWindowIDs.compactMap { snapshot.windows[$0] }.filter { $0.bundleIdentifier == bundleID }
        default:
            return nil
        }
        let live = records.filter { $0.previewIdentity != nil }
        guard let first = live.first else { return nil }
        let appName = first.bundleIdentifier.map(AppDisplayNameResolver.displayName(for:)) ?? first.appID.rawValue
        var identities = Set<PreviewWindowIdentity>()
        var windows: [PreviewWindow] = []
        for record in live {
            let titles = [record.title] + record.backgroundTabs.map(\.title)
            for (index, pair) in zip(record.previewIdentities, titles).enumerated() {
                let (identity, title) = pair
                guard identities.insert(identity).inserted, windows.count < 3 else { continue }
                let status: PreviewWindow.Status? = index == 0 && record.status == .minimized ? .minimized : nil
                let name = WindowDisplayTitle.resolve(rawTitle: title, fallbackName: appName)
                windows.append(PreviewWindow(identity: identity, title: name, status: status))
            }
        }
        return PreviewSubject(id: entry.id, appName: appName, windowCount: identities.count, windows: windows)
    }

    func hoveredPreview(in projection: StripProjection) -> PreviewCandidate? {
        guard !isTaskbarLayoutChanging, dragController.draggingPayload == nil, !externalDropHoverActive,
              let hoveredEntryID, let hoveredAnchor,
              let entry = projection.entries.first(where: { $0.id == hoveredEntryID }),
              let subject = previewSubject(for: entry) else { return nil }
        return forkPreview?.candidate(subject: subject, frame: hoveredAnchor)
    }

    private func openKeyboardPreview(id: String, voiceOver: Bool) -> Bool {
        guard let forkPreview, !externalDropHoverActive,
              let entry = freshProjection().entries.first(where: { $0.id == id }),
              let subject = previewSubject(for: entry), let frame = stripHoverFrames[id],
              stripRootScreenRect != .zero else { return false }
        let origin = stripRootScreenRect
        let screenFrame = CGRect(x: origin.minX + frame.minX, y: origin.maxY - frame.maxY,
                                 width: frame.width, height: frame.height)
        guard let candidate = forkPreview.candidate(subject: subject, frame: screenFrame) else { return false }
        return forkPreview.openFromKeyboard(candidate) {
            previewFocusID = id
            if voiceOver { previewAccessibilityFocusID = id }
        }
    }

    func previewInput(in projection: StripProjection) -> some View {
        ForkPreviewStripInput(attachment: forkPreview, rehit: {
            let pointer = NSEvent.mouseLocation
            let origin = stripRootScreenRect
            guard origin.contains(pointer), !externalDropHoverActive else { return }
            let point = CGPoint(x: pointer.x - origin.minX, y: origin.maxY - pointer.y)
            let id = StripHoverResolution.chip(at: point, frames: stripHoverFrames,
                                               gapBridge: StripHoverResolution.defaultGapBridge * dockScale)
            guard let id, let frame = stripHoverFrames[id],
                  let entry = freshProjection().entries.first(where: { $0.id == id }),
                  let subject = previewSubject(for: entry) else {
                forkPreview?.hover(nil)
                return
            }
            let screenFrame = CGRect(x: origin.minX + frame.minX, y: origin.maxY - frame.maxY,
                                     width: frame.width, height: frame.height)
            forkPreview?.hover(forkPreview?.candidate(subject: subject, frame: screenFrame))
        }, keyboard: {
            guard let previewFocusID else { return false }
            return openKeyboardPreview(id: previewFocusID, voiceOver: false)
        })
        .onChange(of: hoveredPreview(in: projection)) { forkPreview?.hover($0) }
    }

    @ViewBuilder
    func previewFocusable<Content: View>(_ content: Content, entry: StripEntry) -> some View {
        if previewSubject(for: entry) != nil {
            content
                .focusable()
                .forkFocusEffectDisabled()
                .focused($previewFocusID, equals: entry.id)
                .accessibilityElement(children: .combine)
                .accessibilityFocused($previewAccessibilityFocusID, equals: entry.id)
                .accessibilityAction(named: Text(ForkL10n.string("Show Window Preview"))) {
                    _ = openKeyboardPreview(id: entry.id, voiceOver: true)
                }
        } else {
            content
        }
    }
}

private struct ForkPreviewStripInput: NSViewRepresentable {
    let attachment: ForkPreviewAttachment?
    let rehit: () -> Void
    let keyboard: () -> Bool

    func makeNSView(context: Context) -> NSView { InputBackground() }

    private final class InputBackground: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func updateNSView(_ nsView: NSView, context: Context) {
        attachment?.connectInput(rehit: rehit, keyboard: keyboard)
    }
}

extension View {
    @ViewBuilder
    func forkFocusEffectDisabled() -> some View {
        if #available(macOS 14.0, *) {
            focusEffectDisabled()
        } else {
            self
        }
    }

    @ViewBuilder
    func forkTitleHelp(_ title: String, suppressed: Bool) -> some View {
        if suppressed { self } else { help(title) }
    }
}
