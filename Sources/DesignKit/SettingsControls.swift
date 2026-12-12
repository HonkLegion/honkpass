import SwiftUI

/// The settings sidebar shares the vault's glass and neutral background.
public struct SettingsSidebar<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme
    @Environment(\.pixelLength) private var pixelLength
    private let content: Content

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        let shape = Rectangle()
        content
            .padding(.horizontal, 14)
            .frame(width: 212, alignment: .leading)
            .frame(maxHeight: .infinity)
            .background {
                if opaque {
                    shape.fill(Color(nsColor: .controlBackgroundColor))
                } else {
                    shape.fill(scheme == .dark ? Color.black.opacity(0.28) : Color.accentColor.opacity(0.06))
                        .glassEffect(.regular, in: shape)
                }
            }
            .clipped()
            .overlay(alignment: .trailing) {
                Rectangle().fill(.separator).frame(width: pixelLength).allowsHitTesting(false)
            }
    }
}

public struct SettingsSidebarLink: View {
    let title: String
    let icon: String
    let tint: Color
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    public init(_ title: String, icon: String, tint: Color, selected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.tint = tint
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VaultBadge(icon, tint: tint, size: 23)
                Text(title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 37, alignment: .leading)
            .background(selected ? Color.accentColor.opacity(0.17) : Color.primary.opacity(hovered ? 0.06 : 0),
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                if selected && contrast == .increased {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

public struct SettingsGroup<Content: View>: View {
    let title: String?
    let content: Content

    public init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title).font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        if row.id != rows.first?.id { Divider() }
                        row
                            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                            .padding(.vertical, 11)
                    }
                }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 16)
            .background(.theme(.vaultCard), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.theme(.vaultLine)).allowsHitTesting(false))
            .environment(\.inSettingsGroup, true)
        }
    }
}

extension EnvironmentValues {
    @Entry var inSettingsGroup = false
}

public struct SettingsRow<Control: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let hint: String?
    let control: Control

    public init(_ title: String, hint: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.hint = hint
        self.control = control()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 14) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                control
            }
            if let hint {
                Text(hint).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

public struct SettingsToggle: View {
    let title: String
    @Binding var isOn: Bool
    let hint: String?

    public init(_ title: String, isOn: Binding<Bool>, hint: String? = nil) {
        self.title = title
        _isOn = isOn
        self.hint = hint
    }

    public var body: some View {
        SettingsRow(title, hint: hint) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

/// A miniature vault window for the three appearance choices.
public struct SettingsThemeChoice: View {
    let title: String
    let scheme: ColorScheme?
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    public init(_ title: String, scheme: ColorScheme?, selected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.scheme = scheme
        self.selected = selected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack {
                    sample(dark: scheme == .dark)
                    if scheme == nil {
                        sample(dark: true).mask {
                            HStack(spacing: 0) { Color.clear; Color.black }
                        }
                    }
                }
                .frame(height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.14)))
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(hovered ? 0.22 : 0), lineWidth: 2))
                HStack(spacing: 4) {
                    if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.theme(.vaultSymbol)) }
                    Text(title).font(.system(size: 12, weight: selected ? .semibold : .regular))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func sample(dark: Bool) -> some View {
        let ink = dark ? Color.white : .black
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 2) {
                    ForEach([Color.red, .orange, .green], id: \.self) { color in
                        Circle().fill(color).frame(width: 4, height: 4)
                    }
                }
                .padding(.bottom, 3)
                ForEach(0..<3) { i in
                    Capsule().fill(i == 0 ? Color.blue.opacity(0.65) : ink.opacity(0.18)).frame(height: 4)
                }
                Spacer(minLength: 0)
            }
            .padding(7).frame(width: 39)
            .background(Color.blue.opacity(0.13))
            VStack(spacing: 7) {
                ForEach(0..<3) { i in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 3).fill([Color.blue, .teal, .orange][i]).frame(width: 10, height: 10)
                        Capsule().fill(ink.opacity(0.17)).frame(height: 4)
                    }
                }
            }
            .padding(.horizontal, 10)
        }
        .background(dark ? Color(white: 0.15) : Color.white)
        .accessibilityHidden(true)
    }
}
