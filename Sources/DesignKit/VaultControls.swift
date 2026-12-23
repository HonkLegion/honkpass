import AppKit
import SwiftUI

// Controls of the vault window: search field, owner chip, checkbox box, card picture, empty state.

/// Draw the tint once across the entire window, including the title bar.
public struct VaultWindowBackground: View {
    @Environment(\.colorScheme) private var appearance
    public init() {}

    public var body: some View {
        GeometryReader { geometry in
            RadialGradient(colors: [Color.theme(.vaultGlow).opacity(appearance == .dark ? 0.13 : 0.075), .clear],
                           center: UnitPoint(x: 0.5, y: 0.32), startRadius: 0,
                           endRadius: max(550, geometry.size.height * 0.72))
        }
        .background(.theme(.vaultDetail))
    }
}

/// `bit-search`: libs/components/src/search/search.component.html on a bitFieldContainer.
public struct BWSearchField: View {
    @Binding private var text: String
    private let placeholder: String
    private let takesFocus: Bool
    private let focusRequest: Int
    private let showsShortcut: Bool
    private let clearTokens: (() -> Void)?
    private let isSmall: Bool
    private let vaultStyle: Bool
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    /// - Parameters:
    ///   - takesFocus: `appAutofocus`, the field takes the focus when it appears.
    ///   - focusRequest: the field takes the focus whenever this number changes.
    public init(text: Binding<String>, placeholder: String, takesFocus: Bool = false, focusRequest: Int = 0,
                isSmall: Bool = false, vaultStyle: Bool = false, showsShortcut: Bool = true,
                clearTokens: (() -> Void)? = nil) {
        self.clearTokens = clearTokens
        _text = text
        self.placeholder = placeholder
        self.takesFocus = takesFocus
        self.focusRequest = focusRequest
        self.isSmall = isSmall
        self.showsShortcut = showsShortcut
        self.vaultStyle = vaultStyle
    }

    public var body: some View {
        // form: "tw-items-center tw-w-full tw-ps-3 tw-pe-1", container "tw-text-sm/5 tw-min-h-10"
        HStack(spacing: 0) {
            IconView(.search, size: TextStyle.smTight.size)
                .foregroundStyle(vaultStyle ? Color.secondary : Color.theme(.fgHeading))
            // input: "tw-bg-transparent tw-text-fg-heading tw-placeholder-fg-body-subtle tw-ps-2 tw-pe-1"
            TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(vaultStyle ? Color.secondary : Color.theme(.fgBodySubtle)))
                .textFieldStyle(.plain)
                .font(vaultStyle ? .system(size: 13) : BWFont.inter(TextStyle.smTight.size))
                .foregroundStyle(.theme(.fgHeading))
                .focused($isFocused)
                // handleInputKeydown: Escape alone empties a search that has a text and goes no
                // further, so what is around the field closes on a second press only.
                .onKeyPress(.escape, phases: .down) { press in
                    guard press.modifiers.isDisjoint(with: [.command, .control, .option, .shift]), !text.isEmpty || clearTokens != nil else {
                        return .ignored
                    }
                    clear()
                    return .handled
                }
                .padding(.leading, Metric.space(2))
                .padding(.trailing, Metric.space(1))
            if !text.isEmpty || clearTokens != nil {
                // `[label]="'resetSearch'"` and `[bitTooltip]="'clearSearchTooltip'"`
                BWIconButton(.clear, label: BWText["resetSearch"], size: .small, tooltip: BWText["clearSearchTooltip"],
                             action: clear)
            } else if vaultStyle && showsShortcut {
                Text(verbatim: "⌘F").font(.caption).foregroundStyle(.secondary).padding(.trailing, 9)
            }
        }
        .padding(.leading, Metric.space(3))
        .padding(.trailing, Metric.space(1))
        .frame(height: vaultStyle ? 35 : Metric.space(isSmall ? 8 : 10))
        .background {
            if vaultStyle {
                Capsule().fill(.clear).glassEffect(.regular, in: .capsule)
                    .overlay(Capsule().stroke(Color.accentColor, lineWidth: isFocused ? 2 : 0))
            } else {
                BWControlShape().fill(.theme(isHovered && !isFocused ? .bgQuaternary : .bgSecondary))
                    .overlay(BWControlShape().strokeBorder(.theme(isFocused ? .borderBrand : .borderStrong),
                                                          lineWidth: isFocused ? 2 : 1))
            }
        }
        .onHover { isHovered = $0 }
        .onAppear { if takesFocus { isFocused = true } }
        .onChange(of: focusRequest) { isFocused = true }
    }

    /// `clearSearch`: the field is empty and has the keyboard, also after a click on the button.
    private func clear() {
        if let clearTokens { clearTokens() } else { text = "" }
        isFocused = true
    }
}

/// `bit-chip-action`, variant primary, size large: libs/components/src/chips/shared/base-chip.directive.ts.
public struct BWChip: View {
    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        // "tw-rounded-md tw-border tw-font-medium", "tw-text-sm/5 tw-ps-2 tw-py-[calc(theme(spacing.1)_-_1px)] tw-pe-2",
        // "tw-bg-bg-brand-softer tw-border-border-brand-soft tw-text-fg-brand-strong".
        // The chip is a button, and the desktop app has "button { border: none }"
        // (apps/desktop/src/scss/base.scss) and no Tailwind preflight, so "tw-border" sets a
        // width without a style: the chip has no border and is 22.5 pixels high
        // (measured in docs/reference/vault-all-items-*.png).
        Text(text)
            .textStyle(.smTight.weight(500))
            .lineLimit(1)
            .foregroundStyle(.theme(.fgBrandStrong))
            .padding(.horizontal, Metric.space(2))
            .padding(.vertical, Metric.space(1) - 1)
            .background(RoundedRectangle(cornerRadius: 0.375 * Metric.rem).fill(.theme(.bgBrandSofter)))
    }
}

struct VaultCheckmark: View {
    let checked: Bool
    let hovered: Bool
    @Environment(\.vaultRowSelected) private var selected
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let color = selected ? Color.white : Color.primary
        let box = RoundedRectangle(cornerRadius: 3.5)
        box.fill(checked ? (selected ? Color.white : Color.accentColor) : color.opacity(hovered ? 0.16 : 0.06))
            .overlay(box.strokeBorder(color.opacity(contrast == .increased || selected ? 0.75 : 0.36), lineWidth: 1))
            .overlay {
                if checked {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(selected ? Color.accentColor : Color.white)
                }
            }
            .frame(width: Metric.space(4), height: Metric.space(4))
    }
}

/// The box of `bitCheckbox` alone, as in a table cell: a 24 pixel target around a 16 pixel box.
public struct BWCheckboxBox: View {
    @Binding private var isOn: Bool
    private let label: String
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled

    private let vaultStyle: Bool

    public init(isOn: Binding<Bool>, label: String, vaultStyle: Bool = false) {
        self.vaultStyle = vaultStyle
        _isOn = isOn
        self.label = label
    }

    public var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Group {
                if vaultStyle {
                    VaultCheckmark(checked: isOn, hovered: isHovered)
                } else {
                    standardBox
                }
            }
            .frame(width: Metric.space(6), height: Metric.space(6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var standardBox: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 0.5 * Metric.rem).fill(.theme(isHovered && isEnabled ? .bgHover : .clear))
            RoundedRectangle(cornerRadius: 0.25 * Metric.rem)
                .fill(.theme(isEnabled ? (isOn ? .bgBrand : .bgTertiary) : .bgInactive))
                .frame(width: Metric.space(4), height: Metric.space(4))
            RoundedRectangle(cornerRadius: 0.25 * Metric.rem)
                .strokeBorder(.theme(isEnabled ? (isOn ? .borderBrand : .borderStrong) : .borderBase), lineWidth: 1)
                .frame(width: Metric.space(4), height: Metric.space(4))
            if isOn {
                IconView(.check, size: 0.75 * Metric.rem).foregroundStyle(.theme(isEnabled ? .fgContrast : .fgInactive))
            }
        }
    }
}

/// The picture of a card brand: `.credit-card-icon`, 24 by 19 pixels in a list, one file for each appearance.
public struct CardBrandImage: View {
    private let brand: String
    private let width: CGFloat
    private let height: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    public init(brand: String, width: CGFloat = 24, height: CGFloat = 19) {
        self.brand = brand
        self.width = width
        self.height = height
    }

    /// Whether DesignKit has a picture for this brand name.
    public static func exists(for brand: String) -> Bool {
        url(brand, dark: false) != nil
    }

    public var body: some View {
        if let url = Self.url(brand, dark: colorScheme == .dark), let image = NSImage(contentsOf: url) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: width, height: height)
                .accessibilityHidden(true)
        }
    }

    private static func url(_ brand: String, dark: Bool) -> URL? {
        let file = brand.lowercased().replacingOccurrences(of: " ", with: "_") + (dark ? "-dark" : "-light")
        return Bundle.module.url(forResource: file, withExtension: "png", subdirectory: "Resources/Cards")
    }
}

/// `bit-status-lockup`: the empty state of a list. libs/components/src/status-lockup.
public struct StatusLockup<Action: View>: View {
    private let illustration: Illustration.Name
    private let title: String
    private let description: String
    private let action: Action

    public init(illustration: Illustration.Name, title: String, description: String, @ViewBuilder action: () -> Action) {
        self.illustration = illustration
        self.title = title
        self.description = description
        self.action = action()
    }

    public var body: some View {
        VStack(spacing: 17) {
            Illustration(illustration)
                .foregroundStyle(.theme(.vaultSymbol))
                .frame(width: 84, height: 84)

            VStack(spacing: Metric.space(2)) {
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)

                if !description.isEmpty {
                    Text(description).font(.body).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.center)

            action
        }
        .frame(maxWidth: 430)
        .padding(Metric.space(6))
        .frame(maxWidth: .infinity)
    }
}

/// The same six-dot grip marks rows that can be reordered in the editor.
public struct ReorderDots: View {
    public init() {}

    public var body: some View {
        Canvas { context, _ in
            for column in 0..<2 {
                for row in 0..<3 {
                    let dot = CGRect(x: column * 5, y: row * 5, width: 3, height: 3)
                    context.fill(Path(ellipseIn: dot), with: .foreground)
                }
            }
        }
        .frame(width: 8, height: 13)
    }
}

public extension EnvironmentValues {
    @Entry var vaultRowActions = false
    @Entry var vaultRowSelected = false
    @Entry var vaultRowCompact = false
}

/// Keep text and symbol labels on the same baseline inside native large glass controls.
public struct VaultToolbarButton<Label: View>: View {
    private let prominent: Bool
    private let shape: ButtonBorderShape
    private let action: () -> Void
    private let label: Label
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.isEnabled) private var enabled

    public init(prominent: Bool = false, shape: ButtonBorderShape = .capsule,
                action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.prominent = prominent
        self.shape = shape
        self.action = action
        self.label = label()
    }

    public var body: some View {
        let button = Button(action: action) {
            label.fontWeight(.medium).lineLimit(1).frame(height: 20)
        }
        .buttonBorderShape(shape)
        .controlSize(.large)

        if prominent {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.glass)
                .overlay {
                    Capsule()
                        .strokeBorder(.primary.opacity(contrast == .increased ? 0.48 : 0.18), lineWidth: 1)
                        .opacity(enabled ? 1 : 0.4)
                        .allowsHitTesting(false)
                }
        }
    }
}

public struct VaultCircleButton: View {
    private let symbol: String
    private let label: String
    private let action: () -> Void

    public init(_ symbol: String, label: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.action = action
    }

    public var body: some View {
        VaultToolbarButton(shape: .circle, action: action) {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 20)
        }
        .help(label)
        .accessibilityLabel(label)
    }
}

public struct VaultBadge: View {
    let symbol: String
    let tint: Color
    let size: CGFloat

    public init(_ symbol: String, tint: Color, size: CGFloat) {
        self.symbol = symbol
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.26)
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.45), lineWidth: 0.7))
            .accessibilityHidden(true)
    }
}
