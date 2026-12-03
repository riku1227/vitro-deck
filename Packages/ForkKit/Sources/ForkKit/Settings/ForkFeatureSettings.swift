public enum ForkGlassStyle: String, CaseIterable, Sendable {
    case regular
    case clear
}

public enum ForkPreviewMode: String, CaseIterable, Sendable {
    case off
    case metadataOnly
    case thumbnail
}

public struct ForkFeatureSettings: Equatable, Sendable {
    public var fullWidthFloatingEnabled = true
    public var horizontalMargin = 10.0
    public var bottomMargin = 8.0
    public var liquidGlassEnabled = true
    public var glassStyle: ForkGlassStyle = .regular
    public var previewMode: ForkPreviewMode = .metadataOnly
    public var openDelayMs = 280
    public var periodicRefreshEnabled = false

    public init() {}

    mutating func normalize() {
        horizontalMargin = horizontalMargin.isFinite ? min(max(horizontalMargin, 8), 16) : 10
        bottomMargin = bottomMargin.isFinite ? min(max(bottomMargin, 6), 12) : 8
        openDelayMs = min(max(openDelayMs, 150), 500)
    }
}
