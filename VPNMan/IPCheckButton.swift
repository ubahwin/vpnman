import AppKit

// A button inside the menu keeps it open while the request runs.
final class IPCheckButton: NSButton {
    private let service: IPService

    init(service: IPService) {
        self.service = service
        super.init(frame: .zero)
        font = .menuFont(ofSize: 0)
        alignment = .left
        bezelStyle = .rounded
        showsBorderOnlyWhileMouseInside = true
        target = self
        action = #selector(check)
        setTitle("Check IP on \(service.rawValue)")
    }

    required init?(coder: NSCoder) {
        return nil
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
        toolTip = "Check IP again"
        switch result {
        case .success(let address):
            setTitle("\(service.rawValue) · \(address)")
        case .failure(let error):
            let message = (error as? URLError)?.code == .timedOut ? "Timed out" : "Error"
            setTitle("\(service.rawValue) · \(message). Retry")
        }
    }

    private func setTitle(_ text: String) {
        title = text
        setFrameSize(NSSize(width: ceil(intrinsicContentSize.width), height: 28))
    }
}
