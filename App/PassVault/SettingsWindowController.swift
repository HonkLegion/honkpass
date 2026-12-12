import AppKit
import DesignKit
import SwiftUI

@MainActor @Observable
final class SettingsState {
    var section: SettingsSection = .general
    var editedShortcut: AppPreferences.Shortcut?
    var asksWhetherWindowIsVisible = false
    var isSettingPin = false
    var startsWithTimeoutList = false
    var startsWithLanguageList = false
    var startsWithHelp = false
    let toasts = ToastCenter()
}

final class SettingsWindow: NSWindow {
    let escapeScope = UUID()

    override func keyDown(with event: NSEvent) {
        guard event.keyCode == 53 else { return super.keyDown(with: event) }
        cancelOperation(nil)
    }

    override func cancelOperation(_ sender: Any?) {
        if !BWEscapeLayers.closeTop(in: escapeScope) { performClose(sender) }
    }
}

/// One independent window per application. Closing it discards all transient editing state.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let preferences: AppPreferences
    let window: SettingsWindow
    private(set) var state = SettingsState()

    init(model: AppModel, preferences: AppPreferences, remembersFrame: Bool) {
        self.model = model
        self.preferences = preferences
        window = SettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 842, height: 592),
                                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                backing: .buffered, defer: false)
        super.init()
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.title = BWText["settings"]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.contentMinSize = NSSize(width: 710, height: 470)
        window.center()
        if remembersFrame { window.setFrameAutosaveName("HonkPassSettingsWindow") }
    }

    func show(_ section: SettingsSection? = nil) {
        guard case .unlocked(let account) = model.state.session else { return }
        if let section { state.section = section }
        if window.contentViewController == nil {
            let view = SettingsView(model: model, state: state, preferences: preferences, account: account)
                .environment(\.bwEscapeScope, window.escapeScope)
                .ignoresSafeArea()
            let host = NSHostingController(rootView: view)
            host.sizingOptions = []
            let frame = window.frame
            window.contentViewController = host
            window.setFrame(frame, display: false)
        }
        window.level = preferences.isAlwaysOnTop ? .floating : .normal
        window.sharingType = preferences.allowsScreenshots ? .readOnly : .none
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        WindowButtons.align(window)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        if state.asksWhetherWindowIsVisible { preferences.allowsScreenshots = true }
        state.toasts.dismissAll()
        window.contentViewController = nil
        preferences.isRecordingShortcut = false
        state = SettingsState()
    }

    func windowDidResize(_ notification: Notification) { WindowButtons.align(window) }
    func windowDidExitFullScreen(_ notification: Notification) { WindowButtons.align(window) }
}
