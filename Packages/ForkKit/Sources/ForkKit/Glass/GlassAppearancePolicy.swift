public struct GlassAppearancePolicy: Equatable, Sendable {
    public enum Material: Equatable, Sendable {
        case liquidGlass(ForkGlassStyle)
        case visualEffect
        case opaque
    }

    public let fullWidth: Bool
    public let material: Material

    public var usesClassicComposite: Bool {
        if case .liquidGlass = material { return !fullWidth }
        return false
    }

    public var protectsLegibility: Bool { material == .liquidGlass(.clear) }

    public static func resolve(
        fullWidth: Bool, glassEnabled: Bool, glassAvailable: Bool, style: ForkGlassStyle,
        reduceTransparency: Bool = false, increaseContrast: Bool = false
    ) -> Self {
        let material: Material
        if reduceTransparency || increaseContrast {
            material = .opaque
        } else if glassEnabled && glassAvailable {
            material = .liquidGlass(style)
        } else {
            material = .visualEffect
        }
        return Self(fullWidth: fullWidth, material: material)
    }
}
