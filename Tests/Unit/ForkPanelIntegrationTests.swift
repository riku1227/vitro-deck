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
