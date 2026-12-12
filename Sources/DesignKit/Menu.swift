import SwiftUI

public struct BWMenuItem {
    public enum Kind: Sendable { case primary, danger }

    let title: String
    let systemImage: String?
    let badgeTint: Color?
    let kind: Kind
    let isEnabled: Bool
    let action: () -> Void
    var isDivider = false

    public static var divider: BWMenuItem {
        var item = BWMenuItem("", isEnabled: false) {}
        item.isDivider = true
        return item
    }

    public init(_ title: String, systemImage: String? = nil, badgeTint: Color? = nil,
                kind: Kind = .primary, isEnabled: Bool = true, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.badgeTint = badgeTint
        self.kind = kind
        self.isEnabled = isEnabled
        self.action = action
    }
}

public extension View {
    /// The nearest menu host draws the panel above the surrounding scroll views.
    func bwMenu(isOpen: Binding<Bool>, items: @escaping () -> [BWMenuItem]) -> some View {
        anchorPreference(key: BWMenuPreference.self, value: .bounds) { anchor in
            guard isOpen.wrappedValue else { return nil }
            return BWMenuRequest(anchor: anchor, items: items(), dismiss: { isOpen.wrappedValue = false })
        }
    }

    func bwMenuHost(quickAccess: Bool = false) -> some View {
        overlayPreferenceValue(BWMenuPreference.self) { request in
            GeometryReader { proxy in
                if let request {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture(perform: request.dismiss)
                        MenuPlacement(trigger: proxy[request.anchor], quickAccess: quickAccess) {
                            BWMenuPanel(items: request.items, dismiss: request.dismiss)
                        }
                    }
                    .onExitCommand(perform: request.dismiss)
                    .bwEscapeLayer(close: request.dismiss)
                }
            }
        }
    }
}

private struct BWMenuRequest {
    let anchor: Anchor<CGRect>
    let items: [BWMenuItem]
    let dismiss: () -> Void
}

private struct BWMenuPreference: PreferenceKey {
    static var defaultValue: BWMenuRequest? { nil }

    static func reduce(value: inout BWMenuRequest?, nextValue: () -> BWMenuRequest?) {
        value = value ?? nextValue()
    }
}

/// Keep the panel on the same side of the inspector boundary as its trigger.
private struct MenuPlacement: Layout {
    let trigger: CGRect
    let quickAccess: Bool

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let menu = subviews.first else { return }
        let inset: CGFloat = 8
        let gap: CGFloat = 6
        let width = min(menu.sizeThatFits(.unspecified).width, max(0, bounds.width - 2 * inset))
        let size = menu.sizeThatFits(.init(width: width, height: nil))
        let start = trigger.minX, end = trigger.maxX - size.width
        let alignEnd = quickAccess ? start + size.width > bounds.width : end >= inset
        let x = min(alignEnd ? end : start, bounds.width - inset - size.width)
        let below = trigger.maxY + gap, above = trigger.minY - gap - size.height
        let fitsBelow = below + size.height <= bounds.height - inset
        let y = fitsBelow || (above < inset && trigger.midY < bounds.height / 2) ? below : above
        let origin = CGPoint(x: max(inset, x), y: max(inset, min(y, bounds.height - inset - size.height)))
        menu.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: ProposedViewSize(size))
    }
}

/// Shared by action menus and the choices in a vault form.
public struct VaultMenuSurface: View {
    public init() {}

    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        Group {
            if opaque {
                shape.fill(.theme(.vaultCard))
            } else {
                shape.fill(Color.theme(.vaultCard).opacity(PopupGlass.menuFillOpacity))
                    .glassEffect(.regular, in: shape)
            }
        }
        .overlay(shape.strokeBorder(contrast == .increased ? Color.secondary : Color.primary.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.09), radius: 9, y: 4)
    }
}

struct VaultMenuLabel<Icon: View>: View {
    let title: String
    let highlighted: Bool
    var danger = false
    @ViewBuilder let icon: () -> Icon

    var body: some View {
        HStack(spacing: 9) {
            icon()
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(highlighted ? Color.white : danger ? Color.theme(.vaultDanger) : Color.theme(.vaultSymbol))
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: 13))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(highlighted ? Color.white : danger ? Color.theme(.vaultDanger) : Color.primary)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 31, alignment: .leading)
        .background(highlighted ? (danger ? Color.red : Color.accentColor) : .clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
    }
}

private struct BWMenuPanel: View {
    let items: [BWMenuItem]
    let dismiss: () -> Void
    @State private var active: Int?
    @State private var showsActive = false
    @State private var hovered: Int?
    @State private var keyboardPointer = NSEvent.mouseLocation
    @FocusState private var hasFocus: Bool

    private var canChoose: [Bool] { items.map { !$0.isDivider && $0.isEnabled } }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if item.isDivider {
                    separator
                } else {
                    if item.kind == .danger, index > 0, !items[index - 1].isDivider {
                        separator
                    }
                    row(item, at: index)
                }
            }
        }
        .frame(minWidth: 190, alignment: .leading)
        // Arrows wrap past disabled items. Escape and Tab close the menu.
        .focusable(interactions: .edit)
        .focusEffectDisabled()
        .focused($hasFocus)
        .onAppear {
            active = KeyboardList.step(from: nil, by: 1, canChoose: canChoose)
            showsActive = NSApp.currentEvent?.type == .keyDown
            hasFocus = true
        }
        // A request that comes too early is not honoured: the menu asks until it has the keyboard.
        .task {
            for _ in 0..<6 where !Task.isCancelled {
                if !hasFocus { hasFocus = true }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        .onKeyPress { press in
            // The shortcuts of the application menu stay what they are.
            guard !press.modifiers.contains(.command) else { return .ignored }
            switch press.key {
            case .downArrow: move(1)
            case .upArrow: move(-1)
            case .return, .space: choose()
            case .escape, .tab: dismiss()
            default: break
            }
            return .handled
        }
        .padding(6)
        .background { VaultMenuSurface() }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }

    private var separator: some View {
        Divider()
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
    }

    private func row(_ item: BWMenuItem, at index: Int) -> some View {
        let highlighted = item.isEnabled && (showsActive ? active == index : hovered == index)
        return Button {
            dismiss()
            item.action()
        } label: {
            VaultMenuLabel(title: item.title, highlighted: highlighted, danger: item.kind == .danger) {
                if let image = item.systemImage {
                    if let tint = item.badgeTint {
                        VaultBadge(image, tint: tint, size: 20)
                    } else {
                        Image(systemName: image)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!item.isEnabled)
        .onContinuousHover { phase in
            if case .active = phase {
                guard NSEvent.mouseLocation != keyboardPointer else { return }
                if hovered != index { hovered = index }
                showsActive = false
            } else if hovered == index {
                hovered = nil
            }
        }
        .accessibilityLabel(item.title)
    }

    /// The first item has the focus from the start, so the first arrow down goes to the second one.
    private func move(_ step: Int) {
        keyboardPointer = NSEvent.mouseLocation
        active = KeyboardList.step(from: active, by: step, canChoose: canChoose)
        showsActive = true
    }

    private func choose() {
        guard let active = showsActive ? active : hovered ?? active, canChoose.indices.contains(active), canChoose[active] else { return }
        dismiss()
        items[active].action()
    }
}
