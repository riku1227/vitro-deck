import AppKit
import ForkKit
import SwiftUI
import XCTest

final class ForkPanelIntegrationTests: XCTestCase {
    @MainActor
    func testFullWidthResidentPanelsPresentAndRelayoutWithoutCapsule() async throws {
        _ = NSApplication.shared
        let (bridge, store) = fixture()
        let panels = ForkResidentPanels()
        defer {
            bridge.detach()
            panels.removeContent()
        }
        install(panels, appearance: bridge.appearance)
        let dock = try XCTUnwrap(panels.dock)
        let screenFrame = CGRect(x: -900, y: 100, width: 900, height: 1000)
        func layout() {
            panels.commitFloatingFrame(bridge.frame(screenFrame: screenFrame, visibleFrame: screenFrame,
                                                   nativeDockVisible: false, barHeight: 54), display: false)
        }

        panels.present(layout: layout, orderDock: dock.orderFrontRegardless)
        XCTAssertTrue(dock.isVisible)
        XCTAssertNil(panels.capsule)
        XCTAssertEqual(dock.frame, CGRect(x: -890, y: 108, width: 880, height: 54))
        bridge.attach(onAppearanceChange: {}, onGeometryChange: layout)
        store.update { $0.horizontalMargin = 16 }
        XCTAssertEqual(dock.frame, CGRect(x: -884, y: 108, width: 868, height: 54))
        let anchor = try XCTUnwrap(panels.anchor(fullWidth: true, capsuleFrame: nil, shadowInset: 20))
        XCTAssertTrue(dock.frame.contains(anchor.frame))
        XCTAssertEqual(anchor.frame.maxX, -24, accuracy: 0.01)
        XCTAssertEqual(anchor.popupTop, 162, accuracy: 0.01)
    }

    @MainActor
    func testLiveMaterialSwitchesCloseEveryObsoleteBackground() async throws {
        _ = NSApplication.shared
        var accessibility = (false, false)
        let (bridge, store) = fixture(accessibility: { accessibility })
        let panels = ForkResidentPanels()
        defer {
            bridge.detach()
            panels.removeBackground()
            panels.removeContent()
        }

        func rebuild() {
            install(panels, appearance: bridge.appearance)
            panels.present(layout: {}, orderDock: {
                panels.background?.orderFrontRegardless()
                panels.dock?.orderFrontRegardless()
            })
        }
        bridge.attach(onAppearanceChange: rebuild, onGeometryChange: {})
        rebuild()

        var priorBackgrounds: [NSPanel] = []
        for (fullWidth, glass) in [(false, true), (false, false), (true, false), (true, true), (false, true)] {
            if let background = panels.background { priorBackgrounds.append(background) }
            store.update {
                $0.fullWidthFloatingEnabled = fullWidth
                $0.liquidGlassEnabled = glass
            }
            XCTAssertEqual(panels.capsule == nil, fullWidth)
            XCTAssertTrue(panels.dock?.isVisible == true)
            XCTAssertEqual(panels.background?.isVisible == true, bridge.appearance.usesClassicComposite)
            XCTAssertTrue(priorBackgrounds.allSatisfy { !$0.isVisible && $0.contentView == nil })
            if bridge.appearance.material == .visualEffect {
                let view = try XCTUnwrap(panels.dock?.contentView as? NSVisualEffectView)
                XCTAssertEqual(view.material, .hudWindow)
            }
            if #available(macOS 26, *), fullWidth && glass {
                let root = try XCTUnwrap(panels.dock?.contentView as? NSGlassEffectView)
                XCTAssertTrue(root.contentView is NSHostingView<Text>)
                XCTAssertEqual(root.style, .regular)
                store.update { $0.glassStyle = .clear }
                let clear = try XCTUnwrap(panels.dock?.contentView as? NSGlassEffectView)
                XCTAssertEqual(clear.style, .clear)
            }
        }

        if let background = panels.background { priorBackgrounds.append(background) }
        accessibility = (true, false)
        bridge.refreshAccessibility()
        XCTAssertNil(panels.background)
        XCTAssertTrue(priorBackgrounds.allSatisfy { !$0.isVisible && $0.contentView == nil })
        XCTAssertEqual(bridge.appearance.material, .opaque)

        let activeDock = panels.dock
        bridge.detach()
        store.update { $0.fullWidthFloatingEnabled.toggle() }
        XCTAssertTrue(activeDock === panels.dock)
    }

    @MainActor
    private func fixture(accessibility: @escaping () -> (Bool, Bool) = { (false, false) })
        -> (ForkPanelBridge, ForkSettingsStore) {
        let suite = "test-fork-panels-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let store = ForkSettingsStore(defaults: defaults)
        return (ForkPanelBridge(store: store, accessibility: accessibility), store)
    }

    @MainActor
    private func install(_ panels: ForkResidentPanels, appearance: GlassAppearancePolicy) {
        let frame = NSRect(x: 60, y: 60, width: 480, height: 54)
        func panel() -> NSPanel {
            let panel = NonConstrainingPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                             backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            return panel
        }
        panels.install(appearance: appearance, makeDock: {
            let dock = panel()
            dock.contentView = GlassSurfaceContainer.host(
                NSHostingView(rootView: Text(verbatim: "")), frame: CGRect(origin: .zero, size: frame.size),
                material: appearance.material, cornerRadius: 16
            )
            return dock
        }, makeCapsule: panel, makeBackground: panel)
    }
}

extension ForkPanelIntegrationTests {
    func testPreviewCloseAfterRecordResolutionNeverOperatesOnSimilarSibling() {
        struct AXCandidate {
            let identity: StrictPreviewAXIdentity
            let title = "Same title"
            let bounds = CGRect(x: 10, y: 10, width: 300, height: 200)
        }
        let a = AXCandidate(identity: .init(pid: 200, windowID: 41))
        let b = AXCandidate(identity: .init(pid: 200, windowID: 42))
        var windows = [a, b]
        let target = windows[0].identity
        XCTAssertEqual(a.title, b.title)
        XCTAssertEqual(a.bounds, b.bounds)
        var calls: [StrictPreviewAXIdentity] = []
        let performed = StrictPreviewAXIdentity.perform(target, resolve: {
            windows.removeFirst()
            return windows.first
        }, identify: { $0.identity }, act: {
            calls.append($0.identity)
            return true
        })
        XCTAssertFalse(performed)
        XCTAssertTrue(calls.isEmpty)
    }

    @MainActor
    func testDelayedDetachCannotReleaseThePreviewOrLeaseOnAnotherScreen() {
        _ = NSApplication.shared
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let store = ForkSettingsStore(defaults: defaults)
        let pointer = CGPoint(x: 160, y: 120)
        let controller = PreviewPanelController(store: store, pointerLocation: { pointer })
        let a = UUID()
        let b = UUID()
        var leaseA = false
        var leaseB = false
        controller.attach(a, host: previewHost { leaseA = $0 })
        controller.attach(b, host: previewHost { leaseB = $0 })
        defer { controller.detach(b, screenID: 2) }

        XCTAssertTrue(controller.openFromKeyboard(previewCandidate(screenID: 1, at: pointer), from: a, restoreFocus: {}))
        XCTAssertTrue(leaseA)
        XCTAssertTrue(controller.openFromKeyboard(previewCandidate(screenID: 2, at: pointer), from: b, restoreFocus: {}))
        XCTAssertFalse(leaseA)
        XCTAssertTrue(leaseB)
        controller.detach(a, screenID: 1)
        controller.detach(b, screenID: 1)
        XCTAssertEqual(controller.ownerScreenID, 2)
        XCTAssertTrue(controller.isVisible)
        XCTAssertTrue(leaseB)

        store.update { $0.previewMode = .off }
        XCTAssertNil(controller.ownerScreenID)
        XCTAssertFalse(controller.isVisible)
        XCTAssertFalse(leaseB)
    }

    @MainActor
    func testKeyboardPreviewReturnsFocusAndPointerPreviewStaysNonKey() async throws {
        let app = NSApplication.shared
        let origin = PreviewTestTaskbar(contentRect: CGRect(x: 100, y: 100, width: 160, height: 80),
                                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        origin.becomesKeyOnlyIfNeeded = true
        origin.isReleasedWhenClosed = false
        let originatingButton = NSButton(title: "Window", target: nil, action: nil)
        origin.contentView = originatingButton
        origin.makeKeyAndOrderFront(nil)
        origin.makeFirstResponder(originatingButton)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        let store = ForkSettingsStore(defaults: defaults)
        store.update { $0.openDelayMs = 150 }
        let pointer = CGPoint(x: 160, y: 120)
        let controller = PreviewPanelController(store: store, pointerLocation: { pointer })
        let host = UUID()
        controller.attach(host, host: previewHost { _ in })
        defer { controller.detach(host, screenID: 1); origin.close() }
        let candidate = previewCandidate(screenID: 1, at: pointer)
        controller.hover(candidate, from: host)
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        while !controller.isVisible && ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(controller.isVisible)
        XCTAssertFalse(controller.isKey)
        XCTAssertTrue(origin.isKeyWindow)
        XCTAssertTrue(controller.openFromKeyboard(candidate, from: host) {
            origin.makeKey()
            origin.makeFirstResponder(originatingButton)
        })
        let panel = try XCTUnwrap(app.windows.first { $0.isKeyWindow && $0 !== origin })
        let first = try XCTUnwrap(panel.firstResponder as? NSButton)
        XCTAssertEqual(first.accessibilityLabel(), String(format: ForkL10n.string("Show %@"), "Window"))
        let tab = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                                characters: "\t", charactersIgnoringModifiers: "\t",
                                                isARepeat: false, keyCode: 48))
        panel.sendEvent(tab)
        XCTAssertEqual((panel.firstResponder as? NSButton)?.accessibilityLabel(),
                       String(format: ForkL10n.string("Minimize %@"), "Window"))
        let escape = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                   timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                                   characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                   isARepeat: false, keyCode: 53))
        panel.sendEvent(escape)
        XCTAssertTrue(origin.isKeyWindow)
        XCTAssertTrue(origin.firstResponder === originatingButton)
        XCTAssertFalse(controller.isVisible)
    }

    func testSelfProcessWindowActivateFromBackgroundQueueRunsSafelyOnMainThread() {
        var window: NSWindow!
        var windowNumber: Int = 0
        let setup = expectation(description: "setup self window")
        DispatchQueue.main.async {
            let created = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 240, height: 140),
                                   styleMask: [.titled, .closable, .miniaturizable],
                                   backing: .buffered, defer: false)
            created.isReleasedWhenClosed = false
            created.title = "VitroDeck Self-Window Regression"
            created.orderBack(nil)
            window = created
            windowNumber = created.windowNumber
            setup.fulfill()
        }
        wait(for: [setup], timeout: 5)
        defer {
            if Thread.isMainThread {
                window.close()
            } else {
                DispatchQueue.main.sync { window.close() }
            }
        }

        let pid = ProcessInfo.processInfo.processIdentifier
        let windowID = WindowID(rawValue: "self-\(windowNumber)")
        let appID = AppID(rawValue: "com.sorabana.vitro-deck")
        let record = WindowRecord(
            id: windowID,
            appID: appID,
            pid: pid,
            bundleIdentifier: "com.sorabana.vitro-deck",
            title: "VitroDeck Self-Window Regression",
            bounds: CGRect(x: 100, y: 100, width: 240, height: 140),
            status: .inactive,
            cgWindowID: windowNumber > 0 ? CGWindowID(windowNumber) : nil
        )
        let snapshot = DockSnapshot(
            windows: [windowID: record],
            orderedWindowIDs: [windowID]
        )
        let request = PlatformActionRequest(kind: .activateWindow, windowID: windowID)

        let executed = expectation(description: "background self-window activate")
        var result = false
        DispatchQueue.global(qos: .userInitiated).async {
            result = PlatformActionExecutor().execute(
                request,
                snapshot: snapshot,
                forcedMinimizedPrior: false,
                onHandoffActivePrediction: nil
            )
            executed.fulfill()
        }
        wait(for: [executed], timeout: 5)
        XCTAssertTrue(result)
    }

    @MainActor
    private func previewHost(lease: @escaping (Bool) -> Void) -> PreviewPanelController.Host {
        .init(lease: lease, isCurrent: { _ in true }, capabilities: { _ in [.activate, .minimize, .close] },
              perform: { _, _ in true })
    }

    private func previewCandidate(screenID: UInt32, at pointer: CGPoint) -> PreviewCandidate {
        let frame = CGRect(x: pointer.x - 30, y: pointer.y - 12, width: 60, height: 25)
        let geometry = PreviewAnchor(screenID: screenID, screenFrame: frame.insetBy(dx: -800, dy: -500),
                                     barFrame: frame.insetBy(dx: -200, dy: -4), itemFrame: frame, scale: 2,
                                     level: NSWindow.Level.floating.rawValue)
        let window = PreviewWindow(identity: .init(windowID: 41, pid: 200, trackerGeneration: "window"),
                                   title: "Window", status: nil)
        return PreviewCandidate(subject: .init(id: "chip", appName: "App", windowCount: 1, windows: [window]), anchor: geometry)
    }
}

private final class PreviewTestTaskbar: NSPanel {
    override var canBecomeKey: Bool { true }
}
