import AppKit
import OSLog
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let menu = NSMenu()
    private let otherItem = NSMenuItem(title: "More", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
    private let quitItem = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "VPNMan", category: "VPN")
    private var statusItem: NSStatusItem?
    private var configurations: [VPNConfiguration]?
    private var pollingTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var isSwitching = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        menu.autoenablesItems = false
        setupOtherMenu()
        quitItem.target = NSApp
        menu.addItem(otherItem)
        menu.addItem(quitItem)
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem?.menu = menu
        updateIcon()

        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(2), tolerance: .milliseconds(200))
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollingTask?.cancel()
    }

    private func setupOtherMenu() {
        let submenu = NSMenu(title: otherItem.title)
        submenu.autoenablesItems = false
        for service in IPService.allCases {
            let button = IPCheckButton(service: service)
            let item = NSMenuItem(title: button.title, action: nil, keyEquivalent: "")
            item.view = button
            submenu.addItem(item)
        }
        submenu.addItem(.separator())
        loginItem.target = self
        submenu.addItem(loginItem)
        otherItem.submenu = submenu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off

        // Keep the menu height stable while AppKit tracks the open menu.
        menu.removeAllItems()

        if let configurations, !configurations.isEmpty {
            for configuration in configurations {
                let item = NSMenuItem(title: configuration.name, action: #selector(toggleVPN(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = configuration.id
                menu.addItem(item)
            }
        } else {
            let title = configurations == nil ? "VPN status unavailable" : "No VPN configurations"
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(otherItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
        updateVPNItems()
    }

    private func updateVPNItems() {
        for item in menu.items {
            guard let id = item.representedObject as? String else { continue }
            let status = configurations?.first { $0.id == id }?.status ?? .unavailable
            item.isEnabled = !isSwitching && status.canToggle
            switch status {
            case .connected: item.state = .on
            case .connecting, .disconnecting: item.state = .mixed
            case .disconnected, .unavailable: item.state = .off
            }
        }
    }

    private func refresh() {
        guard refreshTask == nil, !isSwitching else { return }
        refreshTask = Task {
            await readConfigurations()
            refreshTask = nil
        }
    }

    private func readConfigurations() async {
        do {
            let latest = try await VPNService.configurations()
            guard configurations != latest else { return }
            configurations = latest
            updateIcon()
            updateVPNItems()
        } catch {
            logger.error("Could not read VPN configurations: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func updateIcon() {
        let symbol: String
        let label: String
        if let configurations {
            let connected = configurations.contains { $0.status == .connected }
            symbol = connected ? "circle.fill" : "circle"
            label = connected ? "VPN connected" : "No VPN connected"
        } else {
            symbol = "questionmark.circle"
            label = "VPN status unavailable"
        }
        statusItem?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    }

    @objc private func toggleVPN(_ sender: NSMenuItem) {
        guard !isSwitching, let id = sender.representedObject as? String else { return }
        let connect = sender.state == .off
        isSwitching = true
        updateVPNItems()
        Task {
            await refreshTask?.value
            let failure: Error?
            do {
                try await VPNService.setConnected(connect, id: id)
                failure = nil
            } catch {
                failure = error
            }
            await readConfigurations()
            isSwitching = false
            updateVPNItems()
            if let failure {
                showError(connect ? "Could not connect VPN" : "Could not disconnect VPN", error: failure)
            }
        }
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            let service = SMAppService.mainApp
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            showError("Could not change Launch at Login", error: error)
        }
    }

    private func showError(_ title: String, error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
