import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let needsWelcome = WelcomeWindowController.needsFirstWelcome
    let model = AppModel()
    private var welcomeWindowController: WelcomeWindowController?
    private var statusController: StatusItemController?
    private var modulesCoordinator: MenuBarModulesCoordinator?
    private var settingsWindowController: NSWindowController?
    private var isSnappingSettingsWindow = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // AppKit reads this per process when it lays out status items; a
        // registered default keeps any spacing the user set system-wide.
        UserDefaults.standard.register(defaults: ["NSStatusItemSpacing": ModuleSpacingLevel.statusItemSpacing])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if needsWelcome { UserDefaults.standard.set(true, forKey: "hasStartedWelcome") }
        model.presentSettings = { [weak self] tab in
            self?.showSettings(tab: tab)
        }
        model.presentFanControlGuide = { [weak self] in
            self?.showWelcome(fanControlOnly: true)
        }
        model.start()
        UpdateManager.shared.start()
        let statusController = StatusItemController(model: model)
        self.statusController = statusController
        modulesCoordinator = MenuBarModulesCoordinator(model: model, fanItem: statusController)
        if needsWelcome { showWelcome() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.refreshHelperState()
    }

    // applicationWillTerminate cannot host the restore: the process exits
    // before any queued async work (or an XPC round-trip) gets to run, so the
    // quit-time restore must gate termination itself.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.needsHelperCoordinationOnQuit else { return .terminateNow }
        Task {
            await model.coordinateHelperForQuit()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func showWelcome(fanControlOnly: Bool = false) {
        if welcomeWindowController == nil {
            welcomeWindowController = WelcomeWindowController(model: model)
        }
        welcomeWindowController?.show(fanControlOnly: fanControlOnly)
    }

    func showAbout() {
        AboutWindowController.shared.showAbout()
    }

    private func showSettings(tab: SettingsTab) {
        model.refreshHelperState()
        let content = makeSettingsContent(tab: tab)

        if let window = settingsWindowController?.window {
            configureSettingsWindow(window)
            window.contentViewController = content
            window.setContentSize(Self.settingsWindowSize)
            centerSettingsWindow(window)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            clearInitialFocus(of: window)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.settingsWindowSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        configureSettingsWindow(window)
        window.contentViewController = content
        window.setContentSize(Self.settingsWindowSize)
        centerSettingsWindow(window)

        let controller = NSWindowController(window: window)
        settingsWindowController = controller
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        clearInitialFocus(of: window)
    }

    /// Every tab stays mounted, so AppKit would hand the keyboard to the first
    /// text field of a hidden tab and typed digits would edit it unseen.
    private func clearInitialFocus(of window: NSWindow) {
        DispatchQueue.main.async {
            window.makeFirstResponder(nil)
        }
    }

    private func makeSettingsContent(tab: SettingsTab) -> NSViewController {
        let hosting = NSHostingController(
            rootView: SettingsView(
                model: model,
                initialTab: tab,
                onShowWelcome: { [weak self] in self?.showWelcome() },
                onClose: { [weak self] in
                    self?.settingsWindowController?.window?.close()
                }
            )
        )
        // A hosting controller that sizes its own window crashes macOS 26 in
        // _postWindowNeedsUpdateConstraints; the window size is pinned below.
        hosting.sizingOptions = []
        return hosting
    }

    private func configureSettingsWindow(_ window: NSWindow) {
        window.title = "MyFan · " + "popover.settings".localized
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unified
        window.appearance = Theme.HUD.appearance
        window.backgroundColor = NSColor(Theme.HUD.panelTop)
        window.isReleasedWhenClosed = false
        // The SwiftUI content is a fixed size, but the OS can still resize
        // the window programmatically (Sequoia edge tiling, toolbar reshapes),
        // leaving the content floating in dead space. Pinning min == max keeps
        // every resize path honest.
        window.contentMinSize = Self.settingsWindowSize
        window.contentMaxSize = Self.settingsWindowSize
        window.delegate = self
    }

    private func centerSettingsWindow(_ window: NSWindow) {
        guard let screen = screenForSettingsWindow(window) else { return }
        let visibleFrame = screen.visibleFrame
        let windowSize = window.frame.size
        let centeredOrigin = NSPoint(
            x: visibleFrame.midX - windowSize.width / 2,
            y: visibleFrame.midY - windowSize.height / 2
        )

        window.setFrameOrigin(
            NSPoint(
                x: clamp(centeredOrigin.x, lower: visibleFrame.minX, upper: visibleFrame.maxX - windowSize.width),
                y: clamp(centeredOrigin.y, lower: visibleFrame.minY, upper: visibleFrame.maxY - windowSize.height)
            ))
    }

    private func screenForSettingsWindow(_ window: NSWindow) -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens.first { screen in
            screen.frame.contains(mouseLocation)
        } ?? window.screen ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func clamp(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        guard upper >= lower else { return lower }
        return min(max(value, lower), upper)
    }

    private static let settingsWindowSize = NSSize(
        width: SettingsLayout.windowSize.width,
        height: SettingsLayout.windowSize.height
    )
}

extension AppDelegate: NSWindowDelegate {
    // Belt over the min/max pin: programmatic setFrame calls (window tiling,
    // AppKit toolbar reshapes) can bypass contentMin/MaxSize, so any drifted
    // resize snaps straight back to the designed size.
    func windowDidResize(_ notification: Notification) {
        guard !isSnappingSettingsWindow,
            let window = notification.object as? NSWindow,
            window === settingsWindowController?.window,
            let contentSize = window.contentView?.bounds.size,
            contentSize != Self.settingsWindowSize
        else { return }
        isSnappingSettingsWindow = true
        window.setContentSize(Self.settingsWindowSize)
        isSnappingSettingsWindow = false
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
            window === settingsWindowController?.window
        else { return }
        // 同步摘除引用，保证用户在同一次 runloop 内立即重开设置时拿到全新窗口，
        // 不会被下面延后一拍的清理动作误删内容或代理。
        let closingController = settingsWindowController
        settingsWindowController = nil
        window.delegate = nil
        DispatchQueue.main.async {
            window.contentViewController = nil
            _ = closingController
        }
    }
}
