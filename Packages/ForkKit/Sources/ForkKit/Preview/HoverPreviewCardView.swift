import AppKit

@MainActor
final class HoverPreviewCardView: NSView {
    private(set) var actionButtons: [NSButton] = []
    var onPointerBoundary: (() -> Void)?
    private var boundaryArea: NSTrackingArea?
    private weak var thumbnailButton: NSButton?
    override var isFlipped: Bool { true }

    static func size(for subject: PreviewSubject, image: CGImage?) -> CGSize {
        if subject.windowCount > 1 {
            return CGSize(width: 252, height: 46 + 28 * CGFloat(subject.windows.count))
        }
        return image == nil ? CGSize(width: 252, height: 86) : CGSize(width: 260, height: 224)
    }

    init(size: CGSize, subject: PreviewSubject, image: CGImage?,
         capabilities: [PreviewWindowIdentity: Set<PreviewWindowAction>], perform: @escaping (PreviewWindowAction, PreviewWindow) -> Void) {
        super.init(frame: CGRect(origin: .zero, size: size))
        guard let window = subject.windows.first else { return }
        let actions = capabilities[window.identity] ?? []
        if subject.windowCount > 1 {
            addGroup(subject, capabilities: capabilities, perform: perform)
        } else if let image {
            addThumbnail(window, appName: subject.appName, image: image, enabled: actions.contains(.activate), perform: perform)
            addActions(window, y: 188, inset: 8, capabilities: actions, perform: perform)
        } else {
            addMetadata(window, appName: subject.appName)
            addActions(window, y: 50, inset: 10, capabilities: actions, perform: perform)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let boundaryArea { removeTrackingArea(boundaryArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        boundaryArea = area
    }

    override func mouseEntered(with event: NSEvent) { onPointerBoundary?() }
    override func mouseExited(with event: NSEvent) { onPointerBoundary?() }

    func discardThumbnail() {
        thumbnailButton?.image = nil
        thumbnailButton?.isHidden = true
    }

    private func addMetadata(_ window: PreviewWindow, appName: String) {
        addIcon(window, frame: CGRect(x: 10, y: 15, width: 24, height: 24))
        let title = label(window.title, font: .systemFont(ofSize: 12, weight: .semibold))
        title.maximumNumberOfLines = 2
        title.frame = CGRect(x: 42, y: 8, width: bounds.width - 52, height: min(29, titleHeight(title)))
        title.toolTip = window.title
        addSubview(title)
        let occupied = addStatus(window.status, rightEdge: bounds.width - 10, y: 36)
        let app = label(appName, font: .systemFont(ofSize: 10), color: .secondaryLabelColor)
        app.frame = CGRect(x: 42, y: 36, width: max(0, bounds.width - 52 - occupied), height: 14)
        addSubview(app)
    }

    private func titleHeight(_ label: NSTextField) -> CGFloat {
        let measured = label.cell?.cellSize(forBounds: CGRect(x: 0, y: 0, width: bounds.width - 52, height: 100)).height ?? 15
        return max(15, measured)
    }

    private func addThumbnail(
        _ window: PreviewWindow, appName: String, image: CGImage, enabled: Bool,
        perform: @escaping (PreviewWindowAction, PreviewWindow) -> Void
    ) {
        addIcon(window, frame: CGRect(x: 8, y: 16, width: 16, height: 16))
        let occupied = addStatus(window.status, rightEdge: bounds.width - 8, y: 16)
        let title = label(window.title, font: .systemFont(ofSize: 12, weight: .semibold))
        title.frame = CGRect(x: 30, y: 9, width: bounds.width - 38 - occupied, height: 16)
        title.toolTip = window.title
        addSubview(title)

        let app = label(appName, font: .systemFont(ofSize: 10), color: .secondaryLabelColor)
        app.frame = CGRect(x: 30, y: 24, width: bounds.width - 38 - occupied, height: 14)
        addSubview(app)

        let imageFrame = CGRect(x: 8, y: 40, width: bounds.width - 16, height: 148)
        let button = PreviewCardButton(frame: imageFrame) { perform(.activate, window) }
        button.setAccessibilityLabel(actionTitle(.activate, window: window))
        button.isEnabled = enabled
        button.image = NSImage(cgImage: image, size: .zero)
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyUpOrDown
        button.layer?.cornerRadius = 8
        button.layer?.masksToBounds = true
        button.layer?.borderWidth = 1
        button.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        if let status = window.status {
            let shade = DecorativeOverlay(frame: button.bounds)
            shade.wantsLayer = true
            shade.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
            shade.setAccessibilityElement(false)
            let badge = label(statusTitle(status), font: .systemFont(ofSize: 10, weight: .medium), color: .white)
            badge.alignment = .center
            let width = badge.fittingSize.width + 12
            badge.frame = CGRect(x: imageFrame.width - width - 8, y: 8, width: width, height: 16)
            badge.wantsLayer = true
            badge.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
            badge.layer?.cornerRadius = 6
            badge.setAccessibilityElement(false)
            shade.addSubview(badge)
            button.addSubview(shade)
        }
        thumbnailButton = button
        addSubview(button)
    }

    private func addGroup(
        _ subject: PreviewSubject, capabilities: [PreviewWindowIdentity: Set<PreviewWindowAction>],
        perform: @escaping (PreviewWindowAction, PreviewWindow) -> Void
    ) {
        let count = label(NumberFormatter.localizedString(from: NSNumber(value: subject.windowCount), number: .decimal),
                          font: .monospacedDigitSystemFont(ofSize: 11, weight: .medium))
        count.setAccessibilityLabel(String(format: ForkL10n.string("%d windows"), subject.windowCount))
        count.alignment = .center
        let badgeWidth = max(22, count.fittingSize.width + 10)
        count.frame = CGRect(x: bounds.width - 10 - badgeWidth, y: 13, width: badgeWidth, height: 18)
        stylePill(count)
        addSubview(count)

        let name = label(subject.appName, font: .systemFont(ofSize: 13, weight: .semibold))
        name.frame = CGRect(x: 10, y: 12, width: bounds.width - badgeWidth - 28, height: 20)
        addSubview(name)

        for (index, window) in subject.windows.enumerated() {
            let button = PreviewCardButton(frame: CGRect(x: 10, y: 36 + 28 * index,
                                                        width: Int(bounds.width) - 20, height: 26)) {
                perform(.activate, window)
            }
            button.title = window.title
            button.isEnabled = capabilities[window.identity]?.contains(.activate) == true
            button.alignment = .left
            button.font = .systemFont(ofSize: 12)
            button.cell?.lineBreakMode = .byTruncatingTail
            button.toolTip = window.title
            button.setAccessibilityLabel(actionTitle(.activate, window: window))
            actionButtons.append(button)
            addSubview(button)
        }
    }

    private func addActions(
        _ window: PreviewWindow, y: CGFloat, inset: CGFloat, capabilities: Set<PreviewWindowAction>,
        perform: @escaping (PreviewWindowAction, PreviewWindow) -> Void
    ) {
        let actions: [(PreviewWindowAction, String)] = [(.activate, "macwindow"), (.minimize, "minus"), (.close, "xmark")]
        for (index, entry) in actions.enumerated() {
            let (action, symbol) = entry
            let name = actionTitle(action, window: window)
            let button = PreviewCardButton(
                frame: CGRect(x: bounds.width - inset - 90 + CGFloat(index) * 30, y: y, width: 28, height: 28),
                destructive: action == .close
            ) { perform(action, window) }
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
                .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
            button.imagePosition = .imageOnly
            button.isEnabled = capabilities.contains(action)
            button.toolTip = name
            button.setAccessibilityLabel(name)
            actionButtons.append(button)
            addSubview(button)
        }
    }

    private func addIcon(_ window: PreviewWindow, frame: CGRect) {
        let icon = NSRunningApplication(processIdentifier: window.identity.pid)?.icon
        let view = NSImageView(frame: frame)
        view.image = icon ?? NSImage(systemSymbolName: "macwindow", accessibilityDescription: nil)
        view.imageScaling = .scaleProportionallyDown
        view.setAccessibilityElement(false)
        addSubview(view)
    }

    private func addStatus(_ status: PreviewWindow.Status?, rightEdge: CGFloat, y: CGFloat) -> CGFloat {
        guard let status else { return 0 }
        let pill = label(statusTitle(status),
                         font: .systemFont(ofSize: 9, weight: .medium))
        pill.alignment = .center
        let width = pill.fittingSize.width + 10
        pill.frame = CGRect(x: rightEdge - width, y: y, width: width, height: 14)
        stylePill(pill)
        addSubview(pill)
        return width + 5
    }

    private func statusTitle(_ status: PreviewWindow.Status) -> String {
        ForkL10n.string(status == .minimized ? "Minimized" : "Other Desktop")
    }

    private func stylePill(_ label: NSTextField) {
        label.wantsLayer = true
        label.layer?.cornerRadius = 6
        label.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
    }

    private func label(_ text: String, font: NSFont, color: NSColor = .labelColor) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    private func actionTitle(_ action: PreviewWindowAction, window: PreviewWindow) -> String {
        let key: String
        switch action {
        case .activate: key = "Show %@"
        case .minimize: key = "Minimize %@"
        case .close: key = "Close %@"
        }
        return String(format: ForkL10n.string(key), window.title)
    }
}

private final class PreviewCardButton: NSButton {
    private let onPress: () -> Void
    private let destructive: Bool
    private var hoverArea: NSTrackingArea?

    init(frame: CGRect, destructive: Bool = false, onPress: @escaping () -> Void) {
        self.destructive = destructive
        self.onPress = onPress
        super.init(frame: frame)
        title = ""
        isBordered = false
        bezelStyle = .regularSquare
        wantsLayer = true
        layer?.cornerRadius = 6
        target = self
        action = #selector(press)
    }

    required init?(coder: NSCoder) { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard destructive else { return }
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard destructive, isEnabled else { return }
        contentTintColor = .systemRed
        layer?.backgroundColor = NSColor.systemRed.withAlphaComponent(0.18).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        contentTintColor = nil
        layer?.backgroundColor = nil
    }

    @objc private func press() { onPress() }
}

private final class DecorativeOverlay: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
