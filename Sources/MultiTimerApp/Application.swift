import AppKit
import SwiftUI
import TimerCore

@main
struct MultiTimerApplication {
    @MainActor static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var model: AppModel!
    private var statusItem: NSStatusItem!
    private var toggleItem: NSMenuItem!
    private var summaryItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments
        let directory: URL
        if let index = args.firstIndex(of: "--data-directory"), args.indices.contains(index + 1) {
            directory = URL(fileURLWithPath: args[index + 1], isDirectory: true)
        } else {
            directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("MultiTimer", isDirectory: true)
        }
        model = AppModel(store: SessionStore(fileURL: directory.appendingPathComponent("session.json")))
        buildApplicationMenu()
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = "MultiTimer"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = NSSize(width: 340, height: 420)
        window.contentMaxSize = NSSize(width: 600, height: 1400)
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: ContentView(model: model))
        window.setFrameAutosaveName("MultiTimerWindow")
        if !window.setFrameUsingName("MultiTimerWindow") { window.center() }
        model.onPinChange = { [weak self] pinned in self?.window.level = pinned ? .floating : .normal }
        window.level = model.isPinned ? .floating : .normal
        buildStatusMenu()
        model.onStatusChange = { [weak self] in self?.updateStatusMenu() }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil
        )
        model.beginObserving()
        updateStatusMenu()
        showWindow()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) { model?.prepareToQuit() }

    @objc private func showWindow() {
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func didWake() { model.tick() }

    @objc private func togglePause() {
        if model.session.phase == .running { model.pause() }
        else { model.startOrResume() }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    private func buildStatusMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "MultiTimer")
        statusItem.button?.toolTip = "MultiTimer"
        let menu = NSMenu()
        summaryItem = NSMenuItem(title: "Ready", action: nil, keyEquivalent: "")
        menu.addItem(summaryItem)
        menu.addItem(.separator())
        let show = NSMenuItem(title: "Show MultiTimer", action: #selector(showWindow), keyEquivalent: "")
        show.target = self
        menu.addItem(show)
        toggleItem = NSMenuItem(title: "Pause", action: #selector(togglePause), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit MultiTimer", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        menu.autoenablesItems = false
        summaryItem.isEnabled = false
        statusItem.menu = menu
    }

    private func updateStatusMenu() {
        guard summaryItem != nil else { return }
        let session = model.session
        if let timer = session.activeTimer {
            summaryItem.title = "\(session.mode.title) · \(session.phase == .paused ? "Paused" : "Timing"): \(timer.title)"
        } else {
            summaryItem.title = "\(session.mode.title) · \(session.phase == .ended ? "Session ended" : "Ready when you are")"
        }
        toggleItem.title = session.phase == .paused ? "Resume" : "Pause"
        toggleItem.isEnabled = session.phase == .running || session.phase == .paused
        statusItem.button?.toolTip = "MultiTimer — \(summaryItem.title)"
    }

    private func buildApplicationMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About MultiTimer", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide MultiTimer", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit MultiTimer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
}
