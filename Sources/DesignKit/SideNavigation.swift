import SwiftUI

/// A filter, folder or collapsible group in the vault sidebar.
public struct NavItem<Trailing: View>: View {
    public enum Chevron: Sendable {
        case open, closed
    }

    private let icon: BWIcon
    private let text: String
    private let depth: Int
    private let isActive: Bool
    private let chevron: Chevron?
    private let onToggle: () -> Void
    private let action: () -> Void
    private let trailing: Trailing
    @Environment(\.reservesSidebarDisclosureSpace) private var reservesDisclosureSpace
    @Environment(\.colorScheme) private var appearance
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isSideNavigationCollapsed) private var isCollapsed

    @Environment(\.sidebarPreview) private var preview

    public init(_ text: String, icon: BWIcon, depth: Int = 0, isActive: Bool = false, chevron: Chevron? = nil,
                onToggle: @escaping () -> Void = {}, action: @escaping () -> Void,
                @ViewBuilder trailing: () -> Trailing) {
        self.text = text
        self.icon = icon
        self.depth = depth
        self.isActive = isActive
        self.chevron = chevron
        self.onToggle = onToggle
        self.action = action
        self.trailing = trailing()
    }

    private var indentation: CGFloat {
        if depth == 0 {
            if preview { return 0 }
            return chevron != nil || reservesDisclosureSpace ? 22 : 11
        }
        return 22 + CGFloat(depth) * 15
    }

    public var body: some View {
        if isCollapsed {
            if depth == 0 { rail }
        } else {
            row
        }
    }

    private var rail: some View {
        Button(action: action) {
            IconView(icon, size: 15)
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .foregroundStyle(Color.theme(isActive ? .sidebarSelection : .vaultSymbol))
                .background(RoundedRectangle(cornerRadius: 9).fill(background))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .onHover { isHovered = $0 }
        .pointerStyle(isEnabled ? .link : .default)
        .opacity(isEnabled ? 1 : 0.5)
        .help(text)
        .accessibilityLabel(text)
        .padding(.horizontal, 4)
    }

    private var row: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: Metric.space(2)) {
                    IconView(icon, size: 15).frame(width: 17).foregroundStyle(Color.theme(.vaultSymbol))
                        .padding(.leading, preview && depth == 0 ? 9 : 0)
                    Text(text)
                        .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(isActive && contrast == .standard ? Color.theme(.sidebarSelection) : Color.primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if Trailing.self != EmptyView.self {
                trailing.padding(.trailing, Metric.space(2))
            }
            if preview, depth == 0, let chevron {
                disclosure(chevron).padding(.trailing, 5)
            }
        }
        .padding(.leading, indentation)
        .frame(height: 30)
        .foregroundStyle(Color.primary)
        .background(RoundedRectangle(cornerRadius: 9).fill(background))
        // Keep the marker at the row edge, independent of the disclosure button's hit area.
        .overlay(alignment: .leading) {
            if isActive {
                Capsule().fill(.theme(.sidebarSelection)).frame(width: 2, height: 13)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .overlay(alignment: .leading) {
            if let chevron, !preview || depth != 0 {
                disclosure(chevron).offset(x: indentation - 20)
            }
        }
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .onHover { isHovered = $0 }
        .pointerStyle(isEnabled ? .link : .default)
        .opacity(isEnabled ? 1 : 0.5)
        .padding(.horizontal, preview && depth == 0 ? 4 : 10)
    }

    private func disclosure(_ chevron: Chevron) -> some View {
        NavIconButton(.downSolid, label: BWText["toggleCollapse"] + " " + text, size: .xsmall, action: onToggle)
            .rotationEffect(.degrees(chevron == .closed ? -90 : 0))
    }

    private var background: Color {
        if isActive {
            if contrast == .increased { return appearance == .dark ? .black : .white }
            return Color.theme(.sidebarSelectedFill)
        }
        return isHovered && isEnabled ? Color.primary.opacity(0.07) : .clear
    }
}

public extension NavItem where Trailing == EmptyView {
    init(_ text: String, icon: BWIcon, depth: Int = 0, isActive: Bool = false, chevron: Chevron? = nil,
         onToggle: @escaping () -> Void = {}, action: @escaping () -> Void) {
        self.init(text, icon: icon, depth: depth, isActive: isActive, chevron: chevron, onToggle: onToggle,
                  action: action) { EmptyView() }
    }
}

private extension EnvironmentValues {
    @Entry var sidebarPreview = false
}

public extension EnvironmentValues {
    /// Align leaf icons with expandable siblings without moving the row's selection background.
    @Entry var reservesSidebarDisclosureSpace = false

    /// Whether the side navigation is the narrow rail. `SideNavigation` sets it for its items.
    @Entry var isSideNavigationCollapsed = false
}

/// `bitIconButton` with buttonType "side-nav": "!tw-text-fg-nav tw-border-transparent tw-bg-transparent hover:tw-bg-bg-nav-hover".
public struct NavIconButton: View {
    public enum Size: Sendable {
        /// A smaller disclosure symbol inside the original 21-point target.
        case xsmall
        /// "tw-text-xl tw-size-8", "tw-rounded-xl"
        case small
    }

    private let icon: BWIcon
    private let label: String
    private let size: Size
    private let action: () -> Void
    @State private var isHovered = false

    public init(_ icon: BWIcon, label: String, size: Size = .small, action: @escaping () -> Void) {
        self.icon = icon
        self.label = label
        self.size = size
        self.action = action
    }

    public var body: some View {
        let box = size == .xsmall ? Metric.space(6) : Metric.space(8)
        let radius = Metric.containerCornerRadius
        Button(action: action) {
            IconView(icon, size: size == .xsmall ? Metric.navigationChevronSize : 1.25 * Metric.rem)
                .frame(width: box, height: box)
                .foregroundStyle(Color.primary)
                .background(RoundedRectangle(cornerRadius: radius).fill(Color.primary.opacity(isHovered ? 0.07 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointerStyle(.link)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The button of the strip at the top of the window that closes and opens the side
/// navigation. PassVault's own, in place of the arrow at the bottom of the navigation
/// (PLAN.md, "Differences from the reference"): the symbol macOS has for a sidebar, in the
/// colours of an icon button of the navigation.
public struct SidebarToggleButton: View {
    private let label: String
    private let action: () -> Void
    @State private var isHovered = false

    public init(label: String, action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    public var body: some View {
        let box = Metric.space(8)
        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 15, weight: .regular))
                .frame(width: box, height: box)
                .foregroundStyle(Color.primary)
                .background(BWControlShape().fill(Color.primary.opacity(isHovered ? 0.07 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointerStyle(.link)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The full account row opens the switcher. The rail shows only its avatar.
public struct NavAccountButton: View {
    private let name: String?
    private let email: String
    private let id: String?
    private let image: NSImage?
    private let action: () -> Void
    @Environment(\.isSideNavigationCollapsed) private var isCollapsed

    /// - Parameters:
    ///   - name: the name of the account; without one the address stands in its place.
    ///   - action: opens the menu of the accounts.
    public init(name: String?, email: String, id: String?, image: NSImage? = nil, action: @escaping () -> Void) {
        let normalized = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = normalized?.isEmpty == false ? normalized : nil
        self.email = email
        self.id = id
        self.image = image
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                BWAvatar(text: name ?? email, id: id, image: image)
                if !isCollapsed {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name ?? email).font(.system(size: 12))
                        if let name, name.caseInsensitiveCompare(email) != .orderedSame {
                            Text(email).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                }
            }
            .padding(.leading, isCollapsed ? 0 : 4)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: isCollapsed ? .center : .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name ?? email)
        .help(email)
    }
}

/// Three overlapping pools of colour fade into the list without a hard edge.
public struct VaultSidebarBackdrop: View {
    @Environment(\.colorScheme) private var appearance

    public init() {}

    private func glow(_ color: ThemeColor, at center: UnitPoint, width: CGFloat, height: CGFloat) -> some View {
        // Scale from the leading edge so the gradient always covers the left window corners.
        let scale = width / height
        let origin = UnitPoint(x: center.x / scale, y: center.y)
        return EllipticalGradient(colors: [.theme(color), .clear], center: origin, endRadiusFraction: height)
            .scaleEffect(x: scale, anchor: .leading)
    }

    public var body: some View {
        ZStack {
            Color.theme(.vaultList)
            if appearance == .dark {
                glow(.vaultAqua, at: UnitPoint(x: -0.03, y: 0.94), width: 0.31, height: 0.55)
                glow(.vaultSky, at: UnitPoint(x: 0.02, y: -0.10), width: 0.28, height: 0.65)
            } else {
                glow(.vaultLavender, at: UnitPoint(x: 0.10, y: 0.62), width: 0.26, height: 0.43)
                glow(.vaultAqua, at: UnitPoint(x: 0.02, y: 1.02), width: 0.24, height: 0.43)
                glow(.vaultSky, at: UnitPoint(x: -0.03, y: 0.12), width: 0.32, height: 0.50)
            }
        }
    }
}

/// Keep the scope picker and account actions visible while the folder tree scrolls.
public struct SideNavigation<Header: View, Items: View, Footer: View>: View {
    private let isCollapsed: Bool
    private let previewWidth: CGFloat?
    private let scrollTarget: BWScrollTarget?
    private let header: Header
    private let items: Items
    private let footer: Footer
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var appearance

    public init(isCollapsed: Bool, previewWidth: CGFloat? = nil, scrollTarget: BWScrollTarget? = nil,
                @ViewBuilder header: () -> Header,
                @ViewBuilder items: () -> Items, @ViewBuilder footer: () -> Footer) {
        self.isCollapsed = isCollapsed
        self.previewWidth = previewWidth
        self.scrollTarget = scrollTarget
        self.header = header()
        self.items = items()
        self.footer = footer()
    }

    public var body: some View {
        let windowInset: CGFloat = 9
        let trailing: CGFloat = 4
        // The inset glass follows the window's continuous corner at a constant distance.
        let windowRadius: CGFloat = 17
        let shape = RoundedRectangle(cornerRadius: windowRadius - windowInset, style: .continuous)
        VStack(spacing: 0) {
            header
            BWScrollView(scrollTarget: scrollTarget) {
                VStack(spacing: 0) { items }
                    .padding(.vertical, 8)
            }
            Divider()
            footer
                .padding(.horizontal, isCollapsed ? 0 : 10)
                .frame(minHeight: 54)
        }
        .environment(\.isSideNavigationCollapsed, isCollapsed)
        .environment(\.sidebarPreview, previewWidth != nil)
        // Reveal full-size rows inside the expanding glass without reflowing their labels.
        .frame(width: previewWidth.map { $0 - windowInset - trailing })
        .animation(nil, value: previewWidth)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .clipShape(shape)
        .background {
            if opaque {
                shape.fill(Color(nsColor: .controlBackgroundColor))
            } else {
                shape.fill(LinearGradient(colors: [.theme(.sidebarFrostTop), .theme(.sidebarFrostMiddle),
                                                   .theme(.sidebarFrostBottom)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                    .glassEffect(.regular, in: shape)
            }
        }
        .overlay {
            shape.strokeBorder(.white.opacity(appearance == .dark ? 0.14 : 0.85), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .padding([.vertical, .leading], windowInset)
        .padding(.trailing, trailing)
    }
}
