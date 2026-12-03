import Foundation

public struct DrawerAnchor: Equatable, Sendable {
    public let frame: CGRect
    public let visibleFrame: CGRect
    public let popupTop: CGFloat

    public var popupFrame: CGRect {
        CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
               width: visibleFrame.width, height: popupTop - visibleFrame.minY)
    }
}

public enum DrawerAnchorPolicy: Sendable {
    public static let dividerWidth: CGFloat = 1
    public static let dividerSpacing: CGFloat = 6

    public static func slotSide(barHeight: CGFloat) -> CGFloat {
        max(0, barHeight - 2 * TaskbarGeometryPolicy.Tokens(barHeight: barHeight).verticalPadding)
    }

    public static func integrated(in dockFrame: CGRect) -> DrawerAnchor {
        let side = slotSide(barHeight: dockFrame.height)
        let slot = CGRect(x: dockFrame.maxX - TaskbarGeometryPolicy.horizontalPadding - side,
                          y: dockFrame.midY - side / 2, width: side, height: side)
        return DrawerAnchor(frame: slot, visibleFrame: slot, popupTop: dockFrame.maxY)
    }

    public static func classic(capsuleFrame: CGRect, shadowInset: CGFloat = 0) -> DrawerAnchor {
        let visible = capsuleFrame.insetBy(dx: shadowInset, dy: shadowInset)
        return DrawerAnchor(frame: capsuleFrame, visibleFrame: visible, popupTop: visible.maxY)
    }
}
