import XCTest
import ForkKit

final class GlassAppearancePolicyTests: XCTestCase {
    func testEveryCombinationOnModernAndOlderSystems() {
        for fullWidth in [false, true] {
            for enabled in [false, true] {
                for available in [false, true] {
                    let result = GlassAppearancePolicy.resolve(
                        fullWidth: fullWidth, glassEnabled: enabled, glassAvailable: available, style: .clear
                    )
                    XCTAssertEqual(result.fullWidth, fullWidth)
                    XCTAssertEqual(result.material, enabled && available ? .liquidGlass(.clear) : .visualEffect)
                    XCTAssertEqual(result.usesClassicComposite, !fullWidth && enabled && available)
                    XCTAssertEqual(result.protectsLegibility, enabled && available)
                }
            }
        }
    }

    func testEitherAccessibilityPreferenceOverridesAllCombinations() {
        for fullWidth in [false, true] {
            for enabled in [false, true] {
                for (reduce, contrast) in [(true, false), (false, true), (true, true)] {
                    let result = GlassAppearancePolicy.resolve(
                        fullWidth: fullWidth, glassEnabled: enabled, glassAvailable: true, style: .regular,
                        reduceTransparency: reduce, increaseContrast: contrast
                    )
                    XCTAssertEqual(result.material, .opaque)
                    XCTAssertEqual(result.fullWidth, fullWidth)
                    XCTAssertFalse(result.usesClassicComposite)
                    XCTAssertFalse(result.protectsLegibility)
                }
            }
        }
    }
}
