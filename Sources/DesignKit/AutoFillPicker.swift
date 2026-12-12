import SwiftUI

/// One background for the full system AutoFill request, including its state changes.
public struct AutoFillPanel<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22)
        content
            .environment(\.vaultInspector, true)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if reduceTransparency || contrast == .increased {
                    shape.fill(Color(nsColor: .windowBackgroundColor))
                } else {
                    shape.fill(Color(nsColor: .windowBackgroundColor).opacity(PopupGlass.fillOpacity))
                        .glassEffect(.regular, in: shape)
                }
            }
            .clipShape(shape)
    }
}

/// The credential provider supplies the accounts and the system supplies the window.
public struct AutoFillPicker<Accounts: View>: View {
    private let host: String?
    @Binding private var search: String
    private let move: (Int) -> Void
    private let fill: () -> Void
    private let cancel: () -> Void
    private let accounts: Accounts
    @FocusState private var searchFocused: Bool

    public init(host: String?, search: Binding<String>, move: @escaping (Int) -> Void,
                fill: @escaping () -> Void, cancel: @escaping () -> Void, @ViewBuilder accounts: () -> Accounts) {
        self.host = host
        _search = search
        self.move = move
        self.fill = fill
        self.cancel = cancel
        self.accounts = accounts()
    }

    public var body: some View {
        VStack(spacing: 0) {
            PickerSearchField(text: $search, isFocused: $searchFocused, prompt: BWText["searchVault"],
                              height: Metric.autoFillHeaderHeight, iconStyle: .primary) {
                AutoFillCloseButton(action: cancel)
            }
            .onSubmit(fill)

            HStack(spacing: 12) {
                Text(BWText["hpFillLogin"])
                    .fontWeight(.semibold)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let host {
                    Text(host)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(host)
                }
            }
            .font(QuickAccessStyle.subtitle)
            .foregroundStyle(.primary)
            .padding(.bottom, 10)
            .overlay(alignment: .bottom) { Divider() }
            .padding(.horizontal, Metric.quickAccessInset)

            accounts.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            AutoFillFooter(BWText["hpChooseAccount"])
        }
        .onKeyPress(.upArrow) { move(-1); searchFocused = true; return .handled }
        .onKeyPress(.downArrow) { move(1); searchFocused = true; return .handled }
        .onAppear { searchFocused = true }
    }
}

public struct AutoFillCloseButton: View {
    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Label(BWText["close"], systemImage: "xmark")
                .labelStyle(.iconOnly)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
        }
        .buttonStyle(QuickAccessButtonStyle(isCircular: true))
        .onKeyPress(.return) { action(); return .handled }
        .help(BWText["close"])
    }
}

public struct AutoFillFooter: View {
    private let instruction: String

    public init(_ instruction: String) {
        self.instruction = instruction
    }

    public var body: some View {
        HStack(spacing: 14) {
            Label(instruction, systemImage: "arrow.up.arrow.down")
                .foregroundStyle(.primary.opacity(0.8))
                .accessibilityHidden(true)
            Spacer()
            Illustration(.brandMark)
                .foregroundStyle(.theme(.vaultSymbol))
                .frame(width: 15, height: 15)
        }
        .font(.system(size: 11))
        .padding(.horizontal, 22)
        .frame(height: 34)
    }
}

public struct AutoFillAccountRow: View {
    private let title: String
    private let username: String
    private let isSelected: Bool
    private let isProtected: Bool
    private let icon: BWIcon
    private let actionLabel: String
    private let action: () -> Void
    @State private var isHovered = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    public init(_ title: String, username: String, isSelected: Bool, isProtected: Bool,
                icon: BWIcon = .globe, actionLabel: String = BWText["fill"], action: @escaping () -> Void) {
        self.title = title
        self.username = username
        self.isSelected = isSelected
        self.isProtected = isProtected
        self.icon = icon
        self.actionLabel = actionLabel
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VaultBadge(isProtected ? "lock.fill" : icon.systemName,
                           tint: .theme(isProtected ? .vaultKey : .pickerBadge), size: 29)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if !username.isEmpty { Text(username).font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
                Spacer(minLength: 6)
                if isSelected, !isProtected {
                    HStack(spacing: 5) {
                        Text(actionLabel)
                        Image(systemName: "return").font(.system(size: 10)).accessibilityHidden(true)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: Metric.autoFillAccountRowHeight, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 10)
                if isSelected {
                    shape.fill(QuickAccessStyle.selection)
                    if contrast == .increased || differentiateWithoutColor { shape.strokeBorder(.primary, lineWidth: 2) }
                } else if isHovered && !isProtected { shape.fill(.secondary.opacity(0.10)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onKeyPress(.return) {
            guard !isProtected else { return .ignored }
            action()
            return .handled
        }
        .disabled(isProtected)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityHint(isProtected ? BWText["masterPasswordRequired"] : "")
        .help(isProtected ? BWText["masterPasswordRequired"] : [title, username].filter { !$0.isEmpty }.joined(separator: "\n"))
    }
}

public struct AutoFillOtherAccounts: View {
    private let isExpanded: Bool
    private let toggle: () -> Void

    public init(isExpanded: Bool, toggle: @escaping () -> Void) {
        self.isExpanded = isExpanded
        self.toggle = toggle
    }

    public var body: some View {
        Button(action: toggle) {
            HStack(spacing: 9) {
                Image(systemName: "rectangle.stack")
                Text(BWText["hpOtherVaultAccounts"]).font(.system(size: 13, weight: .medium))
                Spacer()
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            DisclosureGroup(BWText["hpOtherVaultAccounts"], isExpanded: Binding(get: { isExpanded }, set: {
                if $0 != isExpanded { toggle() }
            })) { EmptyView() }
        }
        .onKeyPress(.return) { toggle(); return .handled }
    }
}
