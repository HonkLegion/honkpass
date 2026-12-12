import SwiftUI

/// Reduce the light from behind each popup by a tenth of its previous level.
public enum PopupGlass {
    public static let fillOpacity = 0.10
    static let menuFillOpacity = 0.65 + (1 - 0.65) * fillOpacity

    @MainActor public static func panel(cornerRadius: CGFloat) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = cornerRadius
        // Keep the material's own shadow out of the panel's transparent corners.
        glass.wantsLayer = true
        glass.layer?.cornerRadius = cornerRadius
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        return glass
    }
}

/// Native type and selection treatment for HonkPass's floating glass picker.
public enum QuickAccessStyle {
    public static let title = Font.system(size: 14, weight: .semibold)
    public static let subtitle = Font.system(size: 12)
    public static let caption = Font.system(size: 11)
    public static let menu = Font.system(size: 13)
    public static let search = Font.system(size: 20, weight: .medium)
    public static let selection = Color.accentColor.opacity(0.18)
    public static let hover = Color.accentColor.opacity(0.08)

    public static func panelHeight(rowCount: Int, isUnlocked: Bool, showsQuestion: Bool = false) -> CGFloat {
        if showsQuestion { return Metric.quickAccessQuestionHeight }
        guard isUnlocked else { return Metric.quickAccessLockedHeight }
        guard rowCount > 0 else { return Metric.quickAccessHeight }
        return min(Metric.quickAccessHeight, Metric.quickAccessChromeHeight
                   + CGFloat(max(2, rowCount)) * Metric.quickAccessRowHeight)
    }
}

/// Shared hover treatment for the keyboard and pointer actions in the glass picker.
public struct QuickAccessButtonStyle: ButtonStyle {
    @State private var hovered = false
    private let isCircular: Bool

    public init(isCircular: Bool = false) {
        self.isCircular = isCircular
    }

    public func makeBody(configuration: Configuration) -> some View {
        let idleOpacity = isCircular ? 0.06 : 0
        let fill = Color.primary.opacity(configuration.isPressed ? 0.18 : hovered ? 0.13 : idleOpacity)
        configuration.label
            .foregroundStyle(Color.primary.opacity(hovered || configuration.isPressed ? 1 : 0.82))
            .background {
                if isCircular {
                    Circle().fill(fill)
                } else {
                    RoundedRectangle(cornerRadius: 7).fill(fill)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}

/// Borderless search on the panel's system glass. It retains the existing focus requests
/// and the first-Escape-clears behavior without drawing an opaque field over the material.
public struct QuickAccessSearchField: View {
    @Binding private var text: String
    private let focusRequest: Int
    @FocusState private var isFocused: Bool

    public init(text: Binding<String>, focusRequest: Int) {
        _text = text
        self.focusRequest = focusRequest
    }

    public var body: some View {
        PickerSearchField(text: $text, isFocused: $isFocused, prompt: BWText["honkpassQuickSearch"],
                          height: Metric.quickAccessSearchHeight, iconStyle: .secondary) {
            Illustration(.brandMark)
                .foregroundStyle(.theme(.vaultSymbol))
                .frame(width: 24, height: 24)
        }
            .onAppear { isFocused = true }
            .onChange(of: focusRequest) { isFocused = true }
    }
}

/// Search chrome shared by the floating panel and the system login picker.
struct PickerSearchField<Trailing: View>: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    let prompt: String
    let height: CGFloat
    let iconStyle: HierarchicalShapeStyle
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.theme(.vaultSymbol))
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(QuickAccessStyle.search)
                .foregroundStyle(.primary)
                .focused($isFocused)
                .onKeyPress(.escape, phases: .down) { press in
                    guard press.modifiers.isEmpty, !text.isEmpty else { return .ignored }
                    clear()
                    return .handled
                }
            if !text.isEmpty {
                Button(action: clear) { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(iconStyle)
                    .onKeyPress(.return) { clear(); return .handled }
                    .help(BWText["clearSearchTooltip"])
                    .accessibilityLabel(BWText["resetSearch"])
            }
            trailing
        }
        .padding(.horizontal, Metric.quickAccessInset)
        .frame(height: height)
    }

    private func clear() {
        text = ""
        isFocused = true
    }
}
