import ForkKit
import SwiftUI

struct ForkStripZones<Left: View, Center: View>: View {
    @ObservedObject var bridge: ForkPanelBridge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isTaskbarLayoutChanging) private var resizing
    @State private var naturalWidths: [Zone: CGFloat] = [:]

    let barHeight: CGFloat
    let left: Left
    let center: Center
    let drawer: ForkIntegratedDrawerButton
    let drawerDropTargeted: Bool

    private enum Zone: Hashable { case left, center }

    private struct Widths: PreferenceKey {
        static var defaultValue: [Zone: CGFloat] { [:] }

        static func reduce(value: inout [Zone: CGFloat], nextValue: () -> [Zone: CGFloat]) {
            value.merge(nextValue(), uniquingKeysWith: max)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let barWidth = proxy.size.width
            let padding = TaskbarGeometryPolicy.horizontalPadding
            let drawerSide = DrawerAnchorPolicy.slotSide(barHeight: barHeight)
            let rightWidth = drawerSide + DrawerAnchorPolicy.dividerWidth + DrawerAnchorPolicy.dividerSpacing
            let leftWidth = min(naturalWidths[.left] ?? 0, max(0, (barWidth - rightWidth - padding * 2) / 3))
            let leftReservation = leftWidth > 0 ? leftWidth + 6 : 0
            let zone = TaskbarGeometryPolicy.centerZone(
                barWidth: barWidth, preferredMidX: bridge.preferredMidX ?? barWidth / 2,
                leftWidth: leftReservation, rightWidth: rightWidth,
                contentWidth: naturalWidths[.center] ?? barWidth
            )
            let tokens = TaskbarGeometryPolicy.Tokens(barHeight: barHeight)
            let leftViewport = CGRect(x: padding, y: 0, width: leftWidth, height: barHeight)
            let centerViewport = CGRect(x: zone.origin, y: 0, width: zone.width, height: barHeight)

            ZStack(alignment: .topLeading) {
                ScrollView(.horizontal, showsIndicators: false) {
                    measured(left, in: .left)
                }
                .frame(width: leftWidth, height: barHeight)
                .clipped()
                .overlay { WheelScrollInterceptorRepresentable() }
                .offset(x: padding)
                .forkClipSlotFrames(to: leftViewport)

                ScrollView(.horizontal, showsIndicators: false) {
                    measured(center, in: .center)
                }
                .compatLeadingScrollAnchor()
                .frame(width: zone.width, height: barHeight)
                .mask {
                    if zone.scrolls {
                        HStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                                .frame(width: zone.fadeWidth)
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: zone.fadeWidth)
                        }
                    } else {
                        Color.black
                    }
                }
                .overlay { WheelScrollInterceptorRepresentable() }
                .offset(x: zone.origin)
                .forkClipSlotFrames(to: centerViewport)
                .animation(reduceMotion || resizing ? nil : .easeInOut(duration: 0.16), value: zone.origin)

                HStack(spacing: DrawerAnchorPolicy.dividerSpacing) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.14))
                        .frame(width: DrawerAnchorPolicy.dividerWidth, height: barHeight * 0.45)
                        .allowsHitTesting(false)
                    drawer.button(dropTargeted: drawerDropTargeted).frame(width: drawerSide, height: drawerSide)
                }
                .frame(height: barHeight)
                .offset(x: max(0, barWidth - padding - rightWidth))
            }
            .environment(\.forkCardRadius, tokens.innerRadius)
        }
        .frame(height: barHeight)
        .environment(\.layoutDirection, .leftToRight)
        .onPreferenceChange(Widths.self) { naturalWidths = $0 }
    }

    private func measured<Content: View>(_ row: Content, in zone: Zone) -> some View {
        row.fixedSize(horizontal: true, vertical: false)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: Widths.self, value: [zone: proxy.size.width])
                }
            }
            .frame(height: barHeight)
    }
}

struct ForkIntegratedDrawerButton {
    let onToggle: () -> Void
    let onDrop: ([URL]) -> Void
    let onHover: (Bool) -> Void
    let anchor: () -> CGRect

    func button(dropTargeted: Bool) -> some View {
        ForkDrawerTrigger(dropTargeted: dropTargeted, onToggle: onToggle)
    }
}

private struct ForkDrawerTrigger: View {
    @State private var hovered = false
    @Environment(\.forkCardRadius) private var radius
    let dropTargeted: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 17, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: radius ?? 8)
                        .fill(dropTargeted ? Color.accentColor.opacity(0.18) : Color.primary.opacity(hovered ? 0.08 : 0))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: radius ?? 8)
                        .strokeBorder(Color.accentColor.opacity(dropTargeted ? 0.45 : 0), lineWidth: 0.5)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ForkL10n.string("App Drawer"))
        .help(ForkL10n.string("App Drawer"))
        .onHover { hovered = $0 }
    }
}

private struct ForkCardRadiusKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var forkCardRadius: CGFloat? {
        get { self[ForkCardRadiusKey.self] }
        set { self[ForkCardRadiusKey.self] = newValue }
    }
}

struct ForkClearGlassLegibility: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let material: GlassAppearancePolicy.Material?

    func body(content: Content) -> some View {
        content.background {
            if material == .liquidGlass(.clear) {
                Capsule().fill(colorScheme == .dark ? Color.black.opacity(0.28) : Color.white.opacity(0.55))
                    .padding(.horizontal, -2)
            }
        }
    }
}

private extension View {
    /// SwiftUI measures the entire scroll document. Publish interactive geometry only for
    /// the part that can receive a pointer in each zone.
    func forkClipSlotFrames(to viewport: CGRect) -> some View {
        transformPreference(ChipFramePreferenceKey.self) { $0 = Self.visibleFrames($0, in: viewport) }
            .transformPreference(StripHoverFramePreferenceKey.self) { $0 = Self.visibleFrames($0, in: viewport) }
            .transformPreference(MessagingChipFramePreferenceKey.self) { $0 = Self.visibleFrames($0, in: viewport) }
            .transformPreference(FolderChipFramePreferenceKey.self) { $0 = Self.visibleFrames($0, in: viewport) }
            .transformPreference(ShelfFramePreferenceKey.self) { $0 = Self.visibleFrame($0, in: viewport) ?? .zero }
            .transformPreference(TrashFramePreferenceKey.self) { $0 = Self.visibleFrame($0, in: viewport) ?? .zero }
    }

    static func visibleFrames(_ frames: [String: CGRect], in viewport: CGRect) -> [String: CGRect] {
        frames.compactMapValues { visibleFrame($0, in: viewport) }
    }

    static func visibleFrame(_ frame: CGRect, in viewport: CGRect) -> CGRect? {
        let visible = frame.intersection(viewport)
        return visible.isEmpty ? nil : visible
    }
}
