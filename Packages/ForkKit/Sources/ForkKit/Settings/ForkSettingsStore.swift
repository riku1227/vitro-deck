import Combine
import Foundation

@MainActor
public final class ForkSettingsStore: ObservableObject {
    private enum Key {
        static let fullWidthFloatingEnabled = "fork.layout.fullWidthFloatingEnabled"
        static let horizontalMargin = "fork.layout.horizontalMargin"
        static let bottomMargin = "fork.layout.bottomMargin"
        static let liquidGlassEnabled = "fork.glass.liquidGlassEnabled"
        static let glassStyle = "fork.glass.style"
        static let previewMode = "fork.preview.mode"
        static let openDelayMs = "fork.preview.openDelayMs"
        static let periodicRefreshEnabled = "fork.preview.periodicRefreshEnabled"
        static let settingsGeneration = "fork.settingsGeneration"
    }

    private struct Snapshot {
        let settings: ForkFeatureSettings
        let generation: UInt64
    }

    private let defaults: UserDefaults
    @Published private var snapshot: Snapshot

    public var settings: ForkFeatureSettings { snapshot.settings }
    public var changes: AnyPublisher<ForkFeatureSettings, Never> { $snapshot.map(\.settings).eraseToAnyPublisher() }
    public var settingsGeneration: UInt64 { snapshot.generation }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var settings = ForkFeatureSettings()
        settings.fullWidthFloatingEnabled = defaults.object(forKey: Key.fullWidthFloatingEnabled) as? Bool ?? settings.fullWidthFloatingEnabled
        settings.horizontalMargin = defaults.object(forKey: Key.horizontalMargin) as? Double ?? settings.horizontalMargin
        settings.bottomMargin = defaults.object(forKey: Key.bottomMargin) as? Double ?? settings.bottomMargin
        settings.liquidGlassEnabled = defaults.object(forKey: Key.liquidGlassEnabled) as? Bool ?? settings.liquidGlassEnabled
        if let style = defaults.string(forKey: Key.glassStyle).flatMap(ForkGlassStyle.init(rawValue:)) {
            settings.glassStyle = style
        }
        if let mode = defaults.string(forKey: Key.previewMode).flatMap(ForkPreviewMode.init(rawValue:)) {
            settings.previewMode = mode
        }
        settings.openDelayMs = defaults.object(forKey: Key.openDelayMs) as? Int ?? settings.openDelayMs
        settings.periodicRefreshEnabled = defaults.object(forKey: Key.periodicRefreshEnabled) as? Bool ?? settings.periodicRefreshEnabled
        settings.normalize()
        snapshot = Snapshot(settings: settings, generation: Self.persistedGeneration(in: defaults))
    }

    /// Applies one edit as a single settings change. Reapplying the current values keeps the generation.
    public func update(_ edit: (inout ForkFeatureSettings) -> Void) {
        var updated = settings
        edit(&updated)
        updated.normalize()
        guard updated != settings else { return }

        let generation = max(settingsGeneration, Self.persistedGeneration(in: defaults)) + 1
        defaults.set(updated.fullWidthFloatingEnabled, forKey: Key.fullWidthFloatingEnabled)
        defaults.set(updated.horizontalMargin, forKey: Key.horizontalMargin)
        defaults.set(updated.bottomMargin, forKey: Key.bottomMargin)
        defaults.set(updated.liquidGlassEnabled, forKey: Key.liquidGlassEnabled)
        defaults.set(updated.glassStyle.rawValue, forKey: Key.glassStyle)
        defaults.set(updated.previewMode.rawValue, forKey: Key.previewMode)
        defaults.set(updated.openDelayMs, forKey: Key.openDelayMs)
        defaults.set(updated.periodicRefreshEnabled, forKey: Key.periodicRefreshEnabled)
        // A decimal string preserves the complete UInt64 range in the property list.
        defaults.set(String(generation), forKey: Key.settingsGeneration)
        snapshot = Snapshot(settings: updated, generation: generation)
    }

    private static func persistedGeneration(in defaults: UserDefaults) -> UInt64 {
        defaults.string(forKey: Key.settingsGeneration).flatMap(UInt64.init) ?? 0
    }
}
