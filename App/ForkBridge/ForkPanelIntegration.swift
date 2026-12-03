import AppKit
import CoreGraphics
import ForkKit
import SwiftUI

@MainActor
enum ForkPreferences {
    static let store = ForkSettingsStore()

    static func settingsView(appSettings: AppSettingsStore) -> some View {
        let barHeight = Binding<Double>(
            get: { Double(appSettings.dockPanelHeight.points) },
            set: { appSettings.setDockPanelHeight(DockPanelHeight(clamping: CGFloat($0))) }
        )
        return VStack(alignment: .leading, spacing: 0) {
            Text(ForkL10n.string("VitroDeck Extensions"))
                .font(.headline)
                .padding(.horizontal, 28)
            ForkSettingsView(
                store: store,
                barHeight: barHeight,
                barHeightRange: Double(DockPanelHeight.minimum)...Double(DockPanelHeight.maximum),
                defaultBarHeight: Double(DockPanelHeight.default.points),
                captureStatus: CGPreflightScreenCaptureAccess,
                requestCaptureAccess: {
                    _ = CGRequestScreenCaptureAccess()
                    ForkPreviewBridge.controller.recheckAfterPermissionRequest()
                },
                openCaptureSettings: {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
            )
        }
    }
}

extension ForkPanelBridge {
    func frame(on screen: NSScreen, barHeight: CGFloat) -> CGRect {
        let visible = screen.visibleFrame
        let frame = screen.frame
        // The menu bar only affects maxY. A hidden native Dock may leave a small activation inset.
        let hasDockInset = visible.minY > frame.minY || visible.minX > frame.minX || visible.maxX < frame.maxX
        let dockVisible = hasDockInset && NativeDockPreferencesService.readAutohideStateFromSystem()?.enabled != true
        return self.frame(screenFrame: frame, visibleFrame: visible, nativeDockVisible: dockVisible, barHeight: barHeight)
    }
}

extension PanelCoordinator {
    var dockShadowInset: CGFloat { forkPanel.appearance.fullWidth ? 0 : Self.shadowPadding }

    func startForkResidentPanels() {
        forkPanel.attach(onAppearanceChange: { [weak self] in self?.rebuildForkResidentPanels() },
                         onGeometryChange: { [weak self] in self?.relayout(animated: false) })
        installForkResidentPanels()
        presentInitialPanels()
    }

    func rebuildForkResidentPanels() {
        guard let dockPanel, !isSuspendedForPermissionLoss else { return }
        let screen = panelCurrentScreen(panel: dockPanel)
        cancelSpringTimers()
        externalDragSpring = .init()
        closeDrawerImmediately()
        closeFolderPopup(immediately: true)
        dismissWindowTitleTooltip()
        cancelInteractiveResize()
        tearDownTaskbarGlassBackground()
        drawerPanel?.contentView = nil
        drawerPanel?.close()
        dockContentHost = nil
        capsuleContentHost = nil
        drawerPanel = nil
        drawerHosting = nil
        drawerContentHost = nil
        drawerHostedLimits = nil
        lastDockTargetFrame = .zero
        lastClassicCapsuleFrame = .zero
        lastCommittedFrames = []
        animatedFramesUntil = 0

        installForkResidentPanels(on: screen)
        if panelsAreVisible {
            presentInitialPanels()
        } else {
            relayout(animated: false)
        }
        pinResidentPanelsIfNeeded()
        prewarmDrawerHost()
    }

    func drawerAnchor(live: Bool = false) -> DrawerAnchor? {
        let capsuleFrame = !live && lastClassicCapsuleFrame != .zero ? lastClassicCapsuleFrame : capsulePanel?.frame
        return residentPanels.anchor(fullWidth: forkPanel.appearance.fullWidth,
                                     capsuleFrame: capsuleFrame, shadowInset: Self.shadowPadding)
    }

    func integratedDrawerButton() -> ForkIntegratedDrawerButton {
        ForkIntegratedDrawerButton(
            onToggle: { [weak self] in self?.toggleDrawer() },
            onDrop: { [weak self] urls in self?.stashDroppedApplications(urls, placement: .front) },
            onHover: { [weak self] over in self?.externalDragHover(.capsule, over) },
            anchor: { [weak self] in self?.drawerAnchor(live: true)?.frame ?? .null }
        )
    }
}

struct ForkSurfaceMaterialKey: EnvironmentKey {
    static let defaultValue: GlassAppearancePolicy.Material? = nil
}

extension EnvironmentValues {
    var forkSurfaceMaterial: GlassAppearancePolicy.Material? {
        get { self[ForkSurfaceMaterialKey.self] }
        set { self[ForkSurfaceMaterialKey.self] = newValue }
    }
}

struct ForkSurfaceBackdrop: NSViewRepresentable {
    let material: GlassAppearancePolicy.Material
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSView {
        GlassSurfaceContainer.backdrop(frame: .zero, material: material, cornerRadius: cornerRadius)
    }

    func updateNSView(_ view: NSView, context: Context) {
        GlassSurfaceContainer.updateRadius(cornerRadius, on: view)
    }
}
