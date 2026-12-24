import AppKit

// A button inside the menu keeps it open while the request runs.
final class IPCheckButton: NSButton {
    private let service: IPService
    private let inset: CGFloat = 16
    private let menuFont = NSFont.menuFont(ofSize: 0)
    private var hovered = false

    init(service: IPService) {
        self.service = service
        super.init(frame: .zero)
        autoresizingMask = [.width]
        font = menuFont
        isBordered = false
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
            owner: self
        ))
        target = self
        action = #selector(check)
        setTitle("Check IP on \(service.rawValue)")
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let selected = isEnabled && (hovered || isHighlighted)
        if selected {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 7, yRadius: 7).fill()
        }

        let color: NSColor = selected ? .selectedMenuItemTextColor : .labelColor
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        let label = NSAttributedString(string: title, attributes: [
            .font: menuFont,
            .foregroundColor: isEnabled ? color : NSColor.disabledControlTextColor,
            .paragraphStyle: style
        ])
        let height = ceil(label.size().height)
        let rect = NSRect(
            x: inset, y: floor((bounds.height - height) / 2),
            width: bounds.width - 2 * inset, height: height
        )
        label.draw(in: rect)
    }

    @objc private func check() {
        guard isEnabled else { return }
        isEnabled = false
        setTitle("\(service.rawValue) · Checking…")
        service.requestAddress { [weak self] result in
            // AppKit runs a nested event loop while the menu is open.
            RunLoop.main.perform(inModes: [.common, .eventTracking]) {
                MainActor.assumeIsolated {
                    self?.show(result)
                }
            }
        }
    }

    private func show(_ result: Result<String, Error>) {
        isEnabled = true
        switch result {
        case .success(let address):
            setTitle("\(service.rawValue) · \(address)")
            toolTip = "\(address) · Check IP again"
        case .failure(let error):
            let message = (error as? URLError)?.code == .timedOut ? "Timed out" : "Error"
            setTitle("\(service.rawValue) · \(message). Retry")
            toolTip = "Check IP again"
        }
    }

    private func setTitle(_ text: String) {
        title = text
        if window == nil { fitToTitle() }
        needsDisplay = true
    }

    // AppKit stretches the view to the menu width. Only measure it between openings.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hovered = false
        if window == nil { fitToTitle() }
    }

    private func fitToTitle() {
        // Reserve room for an IPv4 result so the title fits without resizing an open menu.
        let sample = "\(service.rawValue) · 255.255.255.255"
        let label = (title as NSString).size(withAttributes: [.font: menuFont])
        let address = (sample as NSString).size(withAttributes: [.font: menuFont])
        let width = ceil(max(label.width, address.width)) + 2 * inset
        setFrameSize(NSSize(width: width, height: 28))
    }
}
