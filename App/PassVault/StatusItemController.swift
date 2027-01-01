import AppKit
import DesignKit

/// AppKit draws and tracks the native menu. Actions reuse the same
/// commands as the main window and global shortcuts.
@MainActor
final class StatusItemController: NSObject {
    enum WindowAction { case show, toggle }

    private let statusItem: NSStatusItem
    private let handleWindow: (WindowAction) -> Void
    private let opensWindowOnLeftClick: () -> Bool
    private let showQuickAccess: () -> Void
    private let autofill: () -> Void
    private let lockVault: () -> Void
    private let openSettings: () -> Void
    private let isUnlocked: () -> Bool
    private let menu = NSMenu()

    init(opensWindowOnLeftClick: @escaping () -> Bool,
         handleWindow: @escaping (WindowAction) -> Void, showQuickAccess: @escaping () -> Void,
         autofill: @escaping () -> Void, lockVault: @escaping () -> Void,
         openSettings: @escaping () -> Void, isUnlocked: @escaping () -> Bool) {
        self.handleWindow = handleWindow
        self.opensWindowOnLeftClick = opensWindowOnLeftClick
        self.showQuickAccess = showQuickAccess
        self.autofill = autofill
        self.lockVault = lockVault
        self.openSettings = openSettings
        self.isUnlocked = isUnlocked
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        menu.autoenablesItems = false
        statusItem.button?.imageScaling = .scaleNone
        statusItem.button?.imagePosition = .imageOnly
        let icon = Illustration.menuBarBrandMark()
        icon?.accessibilityDescription = BWText.settings.productName
        statusItem.button?.image = icon
        statusItem.button?.toolTip = BWText.settings.productName
        add(.show, "honkpassOpenMainWindow", #selector(show))
        add(.quickAccess, "honkpassOpenQuickAccess", #selector(quickAccess))
        add(.autofill, "autofillVerb", #selector(fill))
        menu.addItem(.separator())
        add(.lock, "lockVault", #selector(lock))
        add(.settings, "preferences", #selector(settings))
        menu.addItem(.separator())
        add(.exit, "exit", #selector(quit))
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(activate(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
    }

    var isInstalled: Bool { statusItem.button?.window != nil }
    #if DEBUG
    var menuActions: [Item] { menu.items.filter { !$0.isSeparatorItem }.compactMap { Item(rawValue: $0.tag) } }
    #endif

    /// The item is in the menu bar. Without "keep running in the background" it is not.
    var isShown: Bool {
        get { statusItem.isVisible }
        set { statusItem.isVisible = newValue }
    }

    enum Item: Int {
        case show = 1, exit, quickAccess, autofill, lock, settings
    }

    /// Does what a click on a menu item does. Returns false when the item is missing or disabled.
    func perform(_ item: Item) -> Bool {
        updateMenuItems()
        guard let index = menu.items.firstIndex(where: { $0.tag == item.rawValue }), menu.items[index].isEnabled else {
            return false
        }
        menu.performActionForItem(at: index)
        return true
    }

    private func add(_ item: Item, _ key: String, _ action: Selector) {
        let menuItem = NSMenuItem(title: BWText[key], action: action, keyEquivalent: "")
        menuItem.target = self
        menuItem.tag = item.rawValue
        menu.addItem(menuItem)
    }

    private func updateMenuItems() {
        let unlocked = isUnlocked()
        menu.item(withTag: Item.lock.rawValue)?.isEnabled = unlocked
        menu.item(withTag: Item.settings.rawValue)?.isEnabled = unlocked
    }

    func toggleWindowIfRequested(by type: NSEvent.EventType, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard type == .leftMouseDown, !modifiers.contains(.control), opensWindowOnLeftClick() else { return false }
        handleWindow(.toggle)
        return true
    }

    @objc private func activate(_ button: NSStatusBarButton) {
        if let event = NSApp.currentEvent, toggleWindowIfRequested(by: event.type, modifiers: event.modifierFlags) { return }
        guard let window = button.window, let screen = window.screen else { return }
        let origin = window.convertPoint(toScreen: button.convert(button.bounds.origin, to: nil))
        // Keep the native leading inset and account for the rim above the menu's content frame.
        let anchor = NSPoint(x: origin.x - 5, y: screen.visibleFrame.maxY - 7)
        updateMenuItems()
        button.highlight(true)
        defer { button.highlight(false) }
        menu.popUp(positioning: nil, at: anchor, in: nil)
    }

    @objc private func quickAccess() {
        showQuickAccess()
    }

    @objc private func fill() { autofill() }
    @objc private func lock() { lockVault() }
    @objc private func settings() { openSettings() }

    @objc private func show() {
        handleWindow(.show)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
