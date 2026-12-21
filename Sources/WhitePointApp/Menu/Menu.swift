import AppKit
import ServiceManagement
import WhitePointCore

/// The menu bar icon and its menu: an on/off switch and an intensity slider, like iOS Settings.
@MainActor
final class Menu: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let toggleItem = NSMenuItem(title: "Reduce White Point", action: #selector(toggle), keyEquivalent: "w")
    private let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let slider = NSSlider(
        value: Formula.defaultIntensity * 100,
        minValue: Formula.intensityRange.lowerBound * 100,
        maxValue: Formula.intensityRange.upperBound * 100,
        target: nil, action: nil)
    private let percentLabel = NSTextField(labelWithString: "")

    override init() {
        super.init()
        toggleItem.keyEquivalentModifierMask = [.control, .option, .command]
        toggleItem.target = self
        loginItem.target = self

        slider.target = self
        slider.action = #selector(sliderMoved)
        slider.isContinuous = true
        slider.setAccessibilityLabel("Intensity")

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(toggleItem)
        let sliderItem = NSMenuItem()
        sliderItem.view = sliderRow()
        menu.addItem(sliderItem)
        menu.addItem(.separator())
        menu.addItem(loginItem)
        menu.addItem(NSMenuItem(title: "Quit WhitePoint", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
        refresh()
    }

    /// Re-reads Apple's preference, which the CLI, Voice Control or another Mac app may have changed.
    func refresh() {
        let on = WhitePoint.isEnabled
        toggleItem.state = on ? .on : .off
        slider.doubleValue = WhitePoint.intensity * 100
        slider.isEnabled = on
        percentLabel.stringValue = "\(Int(slider.doubleValue.rounded()))%"
        percentLabel.textColor = on ? .labelColor : .disabledControlTextColor
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        let symbol = on ? "sun.min.fill" : "sun.min"
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Reduce White Point")
    }

    func menuWillOpen(_ menu: NSMenu) { refresh() }

    @objc func toggle() {
        WhitePoint.isEnabled.toggle()
        applyAndRefresh()
    }

    @objc private func sliderMoved() {
        WhitePoint.intensity = slider.doubleValue / 100
        applyAndRefresh()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
        refresh()
    }

    private func applyAndRefresh() {
        do {
            try WhitePoint.apply()
        } catch {
            NSLog("WhitePoint: %@", "\(error)")
        }
        refresh()
    }

    private func sliderRow() -> NSView {
        let title = NSTextField(labelWithString: "Intensity")
        title.font = .menuFont(ofSize: 0)
        percentLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        percentLabel.alignment = .right
        let small = NSImageView(image: NSImage(systemSymbolName: "sun.min", accessibilityDescription: nil)!)
        let large = NSImageView(image: NSImage(systemSymbolName: "sun.max", accessibilityDescription: nil)!)
        let sliderRow = NSStackView(views: [small, slider, large])
        sliderRow.spacing = 6
        let header = NSStackView(views: [title, percentLabel])
        let column = NSStackView(views: [header, sliderRow])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        column.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 6, right: 14)
        column.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 56))
        container.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            column.topAnchor.constraint(equalTo: container.topAnchor),
            column.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            header.widthAnchor.constraint(equalTo: sliderRow.widthAnchor),
            sliderRow.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -28),
        ])
        return container
    }
}
