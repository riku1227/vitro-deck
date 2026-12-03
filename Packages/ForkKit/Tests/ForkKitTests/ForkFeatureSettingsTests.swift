import Foundation
import XCTest
import ForkKit

final class ForkFeatureSettingsTests: XCTestCase {
    @MainActor
    func testFreshStoreUsesPhaseOneDefaults() async {
        withDefaults { defaults in
            let store = ForkSettingsStore(defaults: defaults)
            XCTAssertTrue(store.settings.fullWidthFloatingEnabled)
            XCTAssertEqual(store.settings.horizontalMargin, 10)
            XCTAssertEqual(store.settings.bottomMargin, 8)
            XCTAssertTrue(store.settings.liquidGlassEnabled)
            XCTAssertEqual(store.settings.glassStyle, .regular)
            XCTAssertEqual(store.settings.previewMode, .metadataOnly)
            XCTAssertEqual(store.settings.openDelayMs, 280)
            XCTAssertFalse(store.settings.periodicRefreshEnabled)
            XCTAssertEqual(store.settingsGeneration, 0)
        }
    }

    @MainActor
    func testUpdatesPersistUnderTheDocumentedKeys() async {
        withDefaults { defaults in
            let store = ForkSettingsStore(defaults: defaults)
            store.update {
                $0.fullWidthFloatingEnabled = false
                $0.horizontalMargin = 16
                $0.bottomMargin = 6
                $0.liquidGlassEnabled = false
                $0.glassStyle = .clear
                $0.previewMode = .thumbnail
                $0.openDelayMs = 150
                $0.periodicRefreshEnabled = true
            }
            XCTAssertEqual(defaults.object(forKey: "fork.layout.fullWidthFloatingEnabled") as? Bool, false)
            XCTAssertEqual(defaults.double(forKey: "fork.layout.horizontalMargin"), 16)
            XCTAssertEqual(defaults.double(forKey: "fork.layout.bottomMargin"), 6)
            XCTAssertEqual(defaults.object(forKey: "fork.glass.liquidGlassEnabled") as? Bool, false)
            XCTAssertEqual(defaults.string(forKey: "fork.glass.style"), "clear")
            XCTAssertEqual(defaults.string(forKey: "fork.preview.mode"), "thumbnail")
            XCTAssertEqual(defaults.integer(forKey: "fork.preview.openDelayMs"), 150)
            XCTAssertTrue(defaults.bool(forKey: "fork.preview.periodicRefreshEnabled"))

            let reloaded = ForkSettingsStore(defaults: defaults)
            XCTAssertEqual(reloaded.settings, store.settings)
            XCTAssertEqual(reloaded.settingsGeneration, 1)
            reloaded.update { $0.openDelayMs = 500 }
            XCTAssertEqual(reloaded.settingsGeneration, 2)
        }
    }

    @MainActor
    func testFullWidthAndGlassPreferencesAreIndependent() async {
        withDefaults { defaults in
            let store = ForkSettingsStore(defaults: defaults)
            for (fullWidth, glass) in [(true, false), (false, false), (false, true), (true, true)] {
                store.update {
                    $0.fullWidthFloatingEnabled = fullWidth
                    $0.liquidGlassEnabled = glass
                }
                XCTAssertEqual(store.settings.fullWidthFloatingEnabled, fullWidth)
                XCTAssertEqual(store.settings.liquidGlassEnabled, glass)
            }
            XCTAssertEqual(store.settingsGeneration, 4)
        }
    }

    @MainActor
    func testReturningToThumbnailStillAdvancesGeneration() async {
        withDefaults { defaults in
            let store = ForkSettingsStore(defaults: defaults)
            for (index, mode) in [ForkPreviewMode.thumbnail, .off, .thumbnail, .metadataOnly].enumerated() {
                store.update { $0.previewMode = mode }
                XCTAssertEqual(store.settings.previewMode, mode)
                XCTAssertEqual(store.settingsGeneration, UInt64(index + 1))
                store.update { $0.previewMode = mode }
                XCTAssertEqual(store.settingsGeneration, UInt64(index + 1))
            }
        }
    }

    @MainActor
    func testUnreadableEnumsAndOutOfRangeNumbersAreNormalized() async {
        withDefaults { defaults in
            defaults.set("future-style", forKey: "fork.glass.style")
            defaults.set("future-mode", forKey: "fork.preview.mode")
            defaults.set(7.0, forKey: "fork.layout.horizontalMargin")
            defaults.set(13.0, forKey: "fork.layout.bottomMargin")
            defaults.set(999, forKey: "fork.preview.openDelayMs")
            let store = ForkSettingsStore(defaults: defaults)
            XCTAssertEqual(store.settings.glassStyle, .regular)
            XCTAssertEqual(store.settings.previewMode, .metadataOnly)
            XCTAssertEqual(store.settings.horizontalMargin, 8)
            XCTAssertEqual(store.settings.bottomMargin, 12)
            XCTAssertEqual(store.settings.openDelayMs, 500)
        }
    }

    @MainActor
    private func withDefaults(_ body: (UserDefaults) -> Void) {
        let suite = "ForkFeatureSettingsTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        body(defaults)
    }
}
