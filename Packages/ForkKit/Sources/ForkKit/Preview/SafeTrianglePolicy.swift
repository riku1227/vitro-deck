import CoreGraphics
import Foundation

struct SafeTrianglePolicy {
    static let gap: CGFloat = 10
    static let edgeInset: CGFloat = 8
    static let bottomExtension: CGFloat = 12
    static let duration: TimeInterval = 0.300

    let origin: CGPoint
    let startedAt: TimeInterval

    var deadline: TimeInterval { startedAt + Self.duration }

    static func panelFrame(size: CGSize, centeredOn x: CGFloat, bar: CGRect, screen: CGRect) -> CGRect {
        let width = min(size.width, max(0, screen.width - 2 * edgeInset))
        let minX = min(max(x - width / 2, screen.minX + edgeInset), screen.maxX - edgeInset - width)
        return CGRect(x: minX, y: bar.maxY + gap, width: width, height: size.height)
    }

    func contains(_ point: CGPoint, panel: CGRect, screen: CGRect, at now: TimeInterval) -> Bool {
        guard now < deadline, screen.contains(point), screen.contains(origin),
              panel.minY > origin.y, point.y > origin.y, point.y <= panel.minY else { return false }
        let progress = (point.y - origin.y) / (panel.minY - origin.y)
        let left = origin.x + progress * (panel.minX - Self.bottomExtension - origin.x)
        let right = origin.x + progress * (panel.maxX + Self.bottomExtension - origin.x)
        return point.x >= left && point.x <= right
    }
}
