import AppKit
import Combine
import SwiftUI

/// Makes Caffeine the active app and hands focus back. Injectable so tests can check the
/// popover asks for it, since a test host can't actually become active.
struct AppActivation {
    var activate: () -> Void
    var deactivate: () -> Void

    static let system = AppActivation(
        activate: {
            if #available(macOS 14.0, *) {
                NSApp.activate()
            } else {
                NSApp.activate(ignoringOtherApps: true)
            }
        },
        // Hiding a menu-bar-only app hides no windows; it just returns focus to the app
        // the user was in before opening the popover.
        deactivate: { NSApp.hide(nil) }
    )
}

class MenuBarManager: NSObject, NSPopoverDelegate {
    private var statusItem: NSStatusItem
    private(set) var popover: NSPopover
    private let session: CaffeineSession
    private var cancellables = Set<AnyCancellable>()
    private var popoverClosedAt: Date = .distantPast
    private let iconAnimator = IconAnimator()
    private var previousActiveState: Bool? = nil
    private let activation: AppActivation

    init(session: CaffeineSession, activation: AppActivation = .system) {
        self.session = session
        self.activation = activation

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        popover = NSPopover()
        popover.behavior = .transient

        super.init()

        popover.delegate = self

        if let button = statusItem.button {
            button.image = Self.menuBarImage(named: "cup-empty")
            button.action = #selector(statusItemClicked)
            button.target = self
            // Without this the action only fires for left clicks.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        subscribeToChanges()
    }

    private func subscribeToChanges() {
        session.caffeine.$isActive
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in self?.updateIcon(active: active) }
            .store(in: &cancellables)

        session.timer.$remainingSeconds
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateTitle() }
            .store(in: &cancellables)
    }

    private func updateIcon(active: Bool) {
        guard let button = statusItem.button else { return }
        if let prev = previousActiveState, prev != active {
            iconAnimator.animate(toActive: active, button: button)
        } else if previousActiveState == nil {
            button.image = Self.menuBarImage(named: active ? "cup-active" : "cup-empty")
        }
        previousActiveState = active
        updateTitle()
    }

    private static func menuBarImage(named name: String) -> NSImage? {
        guard let image = NSImage(named: name) else { return nil }
        image.isTemplate = true
        image.size = NSSize(width: 16, height: 16)
        return image
    }

    private func updateTitle() {
        guard let button = statusItem.button else { return }
        if let remaining = session.timer.menuBarRemaining {
            // Monospaced digits stop the icons beside us shuffling as the countdown ticks.
            button.attributedTitle = NSAttributedString(
                string: " \(remaining)",
                attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)]
            )
        } else {
            button.attributedTitle = NSAttributedString(string: "")
        }

        let status: String
        if !session.isActive {
            status = "Caffeine: off"
        } else if let spoken = session.timer.spokenRemaining {
            status = "Caffeine: on, \(spoken) left"
        } else {
            status = "Caffeine: on"
        }
        button.toolTip = "\(status)\nClick to toggle, right-click for options"
        button.setAccessibilityLabel(status)
        button.setAccessibilityHelp("Click to toggle. Right-click for options.")
    }

    /// Left click toggles Caffeine. Right click or Control-click opens the popover.
    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if wantsMenu {
            togglePopover()
        } else {
            if popover.isShown { popover.performClose(nil) }
            session.toggle()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if Date().timeIntervalSince(popoverClosedAt) > 0.15, let button = statusItem.button {
            showPopover(relativeTo: button)
        }
    }

    /// Builds fresh popover content and shows it under `anchor`. Internal so tests can
    /// anchor it to their own window.
    func showPopover(relativeTo anchor: NSView) {
        // A menu bar app isn't made active by clicking its icon. While inactive, AppKit draws
        // controls without their accent colour, so an "on" switch looks grey (off) and text
        // fields can't take typing. Activating first makes the popover the key window.
        activation.activate()
        let menuView = MenuView(session: session)
        let hosting = NSHostingController(rootView: menuView)
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = Date()
        activation.deactivate()
    }
}
