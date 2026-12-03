import AppKit
import Combine
import ForkKit

/// Each screen unit owns its registration. The settings store remains shared through AX and screen changes.
@MainActor
final class ForkPanelBridge: ObservableObject {
    private let store: ForkSettingsStore
    private let accessibility: () -> (reduceTransparency: Bool, increaseContrast: Bool)
    private var settingsObserver: AnyCancellable?
    private var accessibilityObserver: AnyCancellable?
    private var onAppearanceChange: (() -> Void)?
    private var onGeometryChange: (() -> Void)?
    private(set) var settings: ForkFeatureSettings
    private(set) var appearance: GlassAppearancePolicy
    @Published private(set) var preferredMidX: CGFloat?

    init(store: ForkSettingsStore,
         accessibility: @escaping () -> (Bool, Bool) = {
             let workspace = NSWorkspace.shared
             return (workspace.accessibilityDisplayShouldReduceTransparency,
                     workspace.accessibilityDisplayShouldIncreaseContrast)
         }) {
        self.store = store
        self.accessibility = accessibility
        settings = store.settings
        appearance = Self.resolve(store.settings, accessibility: accessibility())
    }

    func attach(onAppearanceChange: @escaping () -> Void, onGeometryChange: @escaping () -> Void) {
        self.onAppearanceChange = onAppearanceChange
        self.onGeometryChange = onGeometryChange
        settings = store.settings
        appearance = Self.resolve(settings, accessibility: accessibility())
        settingsObserver = store.changes.dropFirst().sink { [weak self] in self?.apply($0) }
        accessibilityObserver = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshAccessibility() }
    }

    func detach() {
        settingsObserver = nil
        accessibilityObserver = nil
        onAppearanceChange = nil
        onGeometryChange = nil
    }

    func refreshAccessibility() { apply(settings) }

    private func apply(_ newSettings: ForkFeatureSettings) {
        let oldSettings = settings
        let oldAppearance = appearance
        settings = newSettings
        appearance = Self.resolve(settings, accessibility: accessibility())
        if oldAppearance != appearance {
            onAppearanceChange?()
        } else if appearance.fullWidth &&
                    (oldSettings.horizontalMargin != settings.horizontalMargin || oldSettings.bottomMargin != settings.bottomMargin) {
            onGeometryChange?()
        }
    }

    private static func resolve(_ settings: ForkFeatureSettings, accessibility: (Bool, Bool)) -> GlassAppearancePolicy {
        let available: Bool
        if #available(macOS 26, *) { available = true } else { available = false }
        return GlassAppearancePolicy.resolve(
            fullWidth: settings.fullWidthFloatingEnabled, glassEnabled: settings.liquidGlassEnabled,
            glassAvailable: available, style: settings.glassStyle,
            reduceTransparency: accessibility.0, increaseContrast: accessibility.1
        )
    }

    func frame(screenFrame: CGRect, visibleFrame: CGRect, nativeDockVisible: Bool, barHeight: CGFloat) -> CGRect {
        TaskbarGeometryPolicy.frame(
            screenFrame: screenFrame, visibleFrame: visibleFrame, nativeDockVisible: nativeDockVisible,
            barHeight: barHeight, horizontalMargin: settings.horizontalMargin, bottomMargin: settings.bottomMargin
        )
    }

    func placeContent(in frame: CGRect, on screen: NSScreen) {
        let midX = screen.frame.midX - frame.minX
        if preferredMidX != midX { preferredMidX = midX }
    }
}

/// Owns the resident AppKit windows shared by initial presentation, relayout and material changes.
@MainActor
final class ForkResidentPanels {
    var dock: NSPanel?
    var capsule: NSPanel?
    var background: NSPanel?

    func install(
        appearance: GlassAppearancePolicy,
        makeDock: () -> NSPanel,
        makeCapsule: () -> NSPanel,
        makeBackground: () -> NSPanel?
    ) {
        removeBackground()
        removeContent()
        dock = makeDock()
        capsule = appearance.fullWidth ? nil : makeCapsule()
        background = appearance.usesClassicComposite ? makeBackground() : nil
    }

    func present(layout: () -> Void, orderDock: () -> Void) {
        guard let dock else { return }
        dock.layoutIfNeeded()
        capsule?.layoutIfNeeded()
        layout()
        orderDock()
        capsule?.orderFrontRegardless()
    }

    @discardableResult
    func commitFloatingFrame(_ frame: CGRect, display: Bool) -> Bool {
        guard let dock, dock.frame != frame else { return false }
        dock.setFrame(frame, display: display)
        return true
    }

    func anchor(fullWidth: Bool, capsuleFrame: CGRect?, shadowInset: CGFloat) -> DrawerAnchor? {
        if fullWidth { return dock.map { DrawerAnchorPolicy.integrated(in: $0.frame) } }
        return capsuleFrame.map {
            DrawerAnchorPolicy.classic(capsuleFrame: $0, shadowInset: shadowInset)
        }
    }

    func removeBackground() {
        close(background)
        background = nil
    }

    func removeContent() {
        close(dock)
        close(capsule)
        dock = nil
        capsule = nil
    }

    private func close(_ window: NSPanel?) {
        window?.orderOut(nil)
        window?.contentView = nil
        window?.close()
    }
}
