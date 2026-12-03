import AppKit
import SwiftUI

@MainActor
public enum GlassSurfaceContainer {
    public static func host<Content: View>(
        _ hostingView: NSHostingView<Content>, frame: CGRect,
        material: GlassAppearancePolicy.Material, cornerRadius: CGFloat
    ) -> NSView {
        if #available(macOS 13, *) { hostingView.sizingOptions = [] }
        return host(hostingView as NSView, frame: frame, material: material, cornerRadius: cornerRadius)
    }

    static func host(
        _ contentView: NSView, frame: CGRect,
        material: GlassAppearancePolicy.Material, cornerRadius: CGFloat
    ) -> NSView {
        contentView.frame = CGRect(origin: .zero, size: frame.size)
        contentView.autoresizingMask = [.width, .height]

        if #available(macOS 26, *), case let .liquidGlass(style) = material {
            let glassView = NSGlassEffectView(frame: frame)
            glassView.style = style == .regular ? .regular : .clear
            glassView.tintColor = .windowBackgroundColor.withAlphaComponent(style == .regular ? 0.08 : 0.04)
            glassView.cornerRadius = cornerRadius
            glassView.contentView = contentView
            return glassView
        }

        let surface = backdrop(frame: frame, material: material, cornerRadius: cornerRadius)
        surface.addSubview(contentView)
        return surface
    }

    public static func backdrop(
        frame: CGRect, material: GlassAppearancePolicy.Material, cornerRadius: CGFloat
    ) -> NSView {
        let view: NSView
        if material == .opaque {
            view = OpaqueSurface(frame: frame)
        } else {
            let effect = NSVisualEffectView(frame: frame)
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            view = effect
        }
        view.wantsLayer = true
        updateRadius(cornerRadius, on: view)
        return view
    }

    public static func updateRadius(_ radius: CGFloat, on surface: NSView) {
        if #available(macOS 26, *), let glass = surface as? NSGlassEffectView {
            glass.cornerRadius = radius
        } else {
            surface.layer?.cornerRadius = radius
            surface.layer?.masksToBounds = true
        }
    }
}

private final class OpaqueSurface: NSView {
    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth = 1
    }

    override var wantsUpdateLayer: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
