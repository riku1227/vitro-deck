import AppKit
import SwiftUI

@MainActor
public struct ForkSettingsView: View {
    @ObservedObject private var store: ForkSettingsStore
    @State private var captureAllowed = false

    private let barHeight: Binding<Double>?
    private let barHeightRange: ClosedRange<Double>
    private let defaultBarHeight: Double
    private let captureStatus: () -> Bool
    private let requestCaptureAccess: () -> Void
    private let openCaptureSettings: () -> Void

    public init(store: ForkSettingsStore,
                barHeight: Binding<Double>? = nil,
                barHeightRange: ClosedRange<Double> = 32...120,
                defaultBarHeight: Double = 54,
                captureStatus: @escaping () -> Bool,
                requestCaptureAccess: @escaping () -> Void, openCaptureSettings: @escaping () -> Void) {
        self.store = store
        self.barHeight = barHeight
        self.barHeightRange = barHeightRange
        self.defaultBarHeight = defaultBarHeight
        self.captureStatus = captureStatus
        self.requestCaptureAccess = requestCaptureAccess
        self.openCaptureSettings = openCaptureSettings
    }

    public var body: some View {
        Group {
            if #available(macOS 13, *) {
                Form {
                    Section(ForkL10n.string("Layout")) { layoutControls }
                    Section(ForkL10n.string("Material")) { materialControls }
                    Section(ForkL10n.string("Hover window previews")) { previewControls }
                }
                .formStyle(.grouped)
                .scrollDisabled(true)
                .fixedSize(horizontal: false, vertical: true)
                .padding([.horizontal, .top], 8)
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    legacyGroup("Layout") { layoutControls }
                    legacyGroup("Material") { materialControls }
                    legacyGroup("Hover window previews") { previewControls }
                }
                .padding(28)
            }
        }
        .onAppear(perform: refreshPermission)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermission()
        }
    }

    @ViewBuilder
    private var layoutControls: some View {
        Toggle(ForkL10n.string("Full-width floating dock"), isOn: binding(\.fullWidthFloatingEnabled))
        if let barHeight {
            HStack {
                Slider(value: barHeight, in: barHeightRange, step: 1) {
                    Text(ForkL10n.string("Bar height"))
                }
                Text(String(format: ForkL10n.string("%@ pt"),
                            barHeight.wrappedValue.formatted(.number.precision(.fractionLength(0)))))
                    .monospacedDigit()
                    .fixedSize()
                if abs(barHeight.wrappedValue - defaultBarHeight) >= 0.5 {
                    Button(ForkL10n.string("Reset")) {
                        barHeight.wrappedValue = defaultBarHeight
                    }
                    .controlSize(.small)
                }
            }
        }
        margin("Horizontal margin", key: \.horizontalMargin, range: 8...16)
        margin("Bottom margin", key: \.bottomMargin, range: 6...12)
    }

    @ViewBuilder
    private var materialControls: some View {
        Toggle(ForkL10n.string("Liquid Glass"),
               isOn: glassAvailable ? binding(\.liquidGlassEnabled) : .constant(false))
            .disabled(!glassAvailable)
        if !glassAvailable {
            note("This version of macOS uses the frosted material.")
        }
        Picker(ForkL10n.string("Glass style"), selection: binding(\.glassStyle)) {
            Text(ForkL10n.string("Regular")).tag(ForkGlassStyle.regular)
            Text(ForkL10n.string("Clear")).tag(ForkGlassStyle.clear)
        }
        .pickerStyle(.segmented)
        .disabled(!glassAvailable || !store.settings.liquidGlassEnabled)
        note("Reduce Transparency and Increase Contrast take priority automatically.")
    }

    @ViewBuilder
    private var previewControls: some View {
        Picker(ForkL10n.string("Preview mode"), selection: previewMode) {
            Text(ForkL10n.string("Off")).tag(ForkPreviewMode.off)
            Text(ForkL10n.string("Metadata only (no permission required)")).tag(ForkPreviewMode.metadataOnly)
            Text(ForkL10n.string("With thumbnails (screen recording permission)"))
                .tag(ForkPreviewMode.thumbnail)
                .disabled(!thumbnailAvailable)
        }
        if #unavailable(macOS 14) {
            note("Thumbnail previews require macOS 14 or later.")
        }
        if previewMode.wrappedValue != .off {
            let value = store.settings.openDelayMs
            Stepper(
                String(format: ForkL10n.string("Show delay: %d ms"), locale: .current, value),
                onIncrement: value < 500 ? { setDelay(min(500, (value / 25 + 1) * 25)) } : nil,
                onDecrement: value > 150 ? { setDelay(max(150, (value - 1) / 25 * 25)) } : nil
            )
        }
        if previewMode.wrappedValue == .thumbnail {
            Toggle(ForkL10n.string("Refresh while visible (every 1.5 seconds)"),
                   isOn: binding(\.periodicRefreshEnabled))
            LabeledPermissionStatus(allowed: captureAllowed)
            if !captureAllowed {
                Button(ForkL10n.string("Request Screen Recording Permission")) {
                    requestCaptureAccess()
                    refreshPermission()
                }
            }
            Button(ForkL10n.string("Open System Settings"), action: openCaptureSettings)
        }
    }

    private var glassAvailable: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }

    private var thumbnailAvailable: Bool {
        if #available(macOS 14, *) { return true }
        return false
    }

    private var previewMode: Binding<ForkPreviewMode> {
        Binding {
            let mode = store.settings.previewMode
            if #unavailable(macOS 14), mode == .thumbnail { return .metadataOnly }
            return mode
        } set: { mode in
            guard mode != .thumbnail || thumbnailAvailable else { return }
            store.update { $0.previewMode = mode }
        }
    }

    private func binding<Value>(_ key: WritableKeyPath<ForkFeatureSettings, Value>) -> Binding<Value> {
        Binding { store.settings[keyPath: key] } set: { value in
            store.update { $0[keyPath: key] = value }
        }
    }

    private func margin(_ label: String, key: WritableKeyPath<ForkFeatureSettings, Double>,
                        range: ClosedRange<Double>) -> some View {
        let value = binding(key)
        return HStack {
            Slider(value: value, in: range, step: 1) {
                Text(ForkL10n.string(label))
            }
            Text(String(format: ForkL10n.string("%@ pt"),
                        value.wrappedValue.formatted(.number.precision(.fractionLength(0...1)))))
                .monospacedDigit()
                .fixedSize()
        }
        .disabled(!store.settings.fullWidthFloatingEnabled)
    }

    private func setDelay(_ value: Int) { store.update { $0.openDelayMs = value } }
    private func refreshPermission() { captureAllowed = captureStatus() }

    private func note(_ key: String) -> some View {
        Text(ForkL10n.string(key))
            .font(.caption)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func legacyGroup<Content: View>(_ key: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ForkL10n.string(key)).font(.headline).padding(.leading, 4)
            VStack(alignment: .leading, spacing: 10, content: content)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
        }
    }
}

private struct LabeledPermissionStatus: View {
    let allowed: Bool

    var body: some View {
        HStack {
            Text(ForkL10n.string("Screen Recording"))
            Spacer()
            Label(ForkL10n.string(allowed ? "Allowed" : "Not allowed"),
                  systemImage: allowed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.caption.weight(.medium))
                .foregroundColor(allowed ? .green : .orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background((allowed ? Color.green : Color.orange).opacity(0.14), in: Capsule())
        }
    }
}
