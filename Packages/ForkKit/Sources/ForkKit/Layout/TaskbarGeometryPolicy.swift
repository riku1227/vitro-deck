import Foundation

public enum TaskbarGeometryPolicy: Sendable {
    public static let horizontalPadding: CGFloat = 8

    public struct Tokens: Sendable {
        public let outerRadius: CGFloat
        public let innerRadius: CGFloat
        public let verticalPadding: CGFloat

        public init(barHeight: CGFloat) {
            outerRadius = min(16, barHeight * 0.35, barHeight / 2)
            verticalPadding = max(4, barHeight * 0.10)
            innerRadius = max(4, outerRadius - verticalPadding)
        }
    }

    public struct CenterZone: Equatable, Sendable {
        public let origin: CGFloat
        public let width: CGFloat
        public let scrolls: Bool
        public var fadeWidth: CGFloat { scrolls ? min(16, width / 2) : 0 }
    }

    public static func frame(
        screenFrame: CGRect, visibleFrame: CGRect, nativeDockVisible: Bool,
        barHeight: CGFloat, horizontalMargin: CGFloat, bottomMargin: CGFloat
    ) -> CGRect {
        let intersection = screenFrame.intersection(visibleFrame)
        let usable = nativeDockVisible && !intersection.isEmpty ? intersection : screenFrame
        let margin = min(horizontalMargin, usable.width / 2)
        return CGRect(x: usable.minX + margin, y: usable.minY + bottomMargin,
                      width: usable.width - 2 * margin, height: barHeight)
    }

    public static func centerZone(
        barWidth: CGFloat, preferredMidX: CGFloat, leftWidth: CGFloat,
        rightWidth: CGFloat, contentWidth: CGFloat
    ) -> CenterZone {
        let left = horizontalPadding + leftWidth
        let right = barWidth - horizontalPadding - rightWidth
        let available = max(0, right - left)
        if contentWidth > available {
            return CenterZone(origin: left, width: available, scrolls: true)
        }
        let preferred = preferredMidX - contentWidth / 2
        let origin = preferred >= left && preferred + contentWidth <= right
            ? preferred : left + (available - contentWidth) / 2
        return CenterZone(origin: origin, width: contentWidth, scrolls: false)
    }

    public static func reservedTop(
        barFrame: CGRect, isVisible: Bool, frozenHeight: CGFloat? = nil, clearance: CGFloat = 0
    ) -> CGFloat? {
        guard isVisible else { return nil }
        return barFrame.minY + (frozenHeight ?? barFrame.height) + clearance
    }

    public static func overlapsReservation(
        windowBottom: CGFloat, reservedTop: CGFloat, wasOverlapping: Bool
    ) -> Bool {
        windowBottom < reservedTop + (wasOverlapping ? 5 : 0)
    }
}
