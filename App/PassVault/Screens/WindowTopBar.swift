import AppKit
import DesignKit
import Engine
import SwiftUI
import VaultModel

/// Branding and drag region above the locked vault.
struct WindowTopBar: View {
    @State private var isFullScreen = false

    var body: some View {
        HStack(spacing: 8) {
            Illustration(.brandMark).foregroundStyle(.theme(.vaultSymbol)).frame(width: 20, height: 20)
            Text(verbatim: "HonkPass").font(.system(size: 19, weight: .bold, design: .serif))
            Spacer()
        }
        .padding(.leading, isFullScreen ? 16 : 98)
        .frame(height: Metric.windowStripHeight)
        .background { WindowDragRegion() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { notification in
            if notification.object is MainWindow { isFullScreen = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { notification in
            if notification.object is MainWindow { isFullScreen = false }
        }
    }

}

struct VaultNewButton: View {
    let model: AppModel
    @Bindable var navigation: VaultNavigation

    /// vault-new-cipher-menu and tools-new-send-dropdown-v2: "add" with the menu of the item
    /// types and "folder", or "create" with the two types of a Send.
    @ViewBuilder var body: some View {
        if navigation.page == .sends {
            VaultCircleButton("plus", label: BWText["create"]) {
                navigation.isNewSendMenuOpen = true
            }
            .bwMenu(isOpen: $navigation.isNewSendMenuOpen) {
                let actions = SendActions(model: model, navigation: navigation)
                return [
                    BWMenuItem(BWText["sendTypeText"], systemImage: "doc.text", badgeTint: .theme(.vaultLogin)) { actions.add(.text) },
                    BWMenuItem(BWText["sendTypeFile"], systemImage: "doc", badgeTint: .theme(.vaultIdentity)) { actions.add(.file) },
                ]
            }
        } else {
            VaultCircleButton("plus", label: BWText["add"]) {
                navigation.isNewMenuOpen = true
            }
            .bwMenu(isOpen: $navigation.isNewMenuOpen) { newMenuItems }
        }
    }

    private var newMenuItems: [BWMenuItem] {
        [
            newItem("typeLogin", .login), newItem("typeCard", .card), newItem("typeIdentity", .identity),
            newItem("typeNote", .secureNote),
            newItem("typeSshKey", .sshKey),
            .divider,
            BWMenuItem(BWText["folder"], systemImage: "folder") { navigation.folderDialog = .add },
        ]
    }

    private func newItem(_ key: String, _ type: ItemType) -> BWMenuItem {
        let badge = ItemRowIcon.badge(for: type)
        return BWMenuItem(BWText[key], systemImage: badge.symbol, badgeTint: badge.tint) {
            ItemActions(model: model, navigation: navigation).add(type)
        }
    }
}

/// Detail and editor share the same fixed toolbar and scroll margins.
struct VaultInspector<Header: View, Content: View>: View {
    let startsAtEnd: Bool
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7, content: header)
                .padding(.horizontal, 18)
                .frame(height: 61)
                .background { WindowDragRegion() }
            BWScrollView(startsAtEnd: startsAtEnd) {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 7)
                    .padding(.bottom, 24)
            }
        }
        .environment(\.vaultInspector, true)
        .environment(\.iconButtonGlyphSize, 15)
    }
}

/// Only the empty strip receives mouse events. Buttons and modal overlays keep their own events.
struct WindowDragRegion: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragView { WindowDragView() }
    func updateNSView(_ view: WindowDragView, context: Context) {}
}

final class WindowDragView: NSView {
    private var frameBeforeFill: NSRect?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 1 { window?.performDrag(with: event) }
    }

    override func mouseUp(with event: NSEvent) {
        guard event.clickCount == 2 else { return }
        performDoubleClickAction(UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick"))
    }

    func performDoubleClickAction(_ action: String?) {
        guard let window, !window.styleMask.contains(.fullScreen) else { return }
        switch action {
        case "Minimize": window.performMiniaturize(nil)
        case "Fill":
            guard let screen = window.screen else { return }
            if window.frame == screen.visibleFrame, let previous = frameBeforeFill {
                window.setFrame(previous, display: true, animate: true)
                frameBeforeFill = nil
            } else {
                frameBeforeFill = window.frame
                window.setFrame(screen.visibleFrame, display: true, animate: true)
            }
        case nil, "Maximize": window.performZoom(nil)
        default: break
        }
    }
}
