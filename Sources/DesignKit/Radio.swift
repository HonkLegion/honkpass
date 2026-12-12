import SwiftUI

/// `bit-radio-button` in a block `bit-radio-group`: libs/components/src/radio-button. The input is
/// "tw-w-6 tw-h-6 tw-rounded-full" around a circle of "before:tw-size-4" with the border
/// "before:tw-border-border-strong" on "before:tw-bg-bg-tertiary"; the chosen one is filled in the
/// brand colour with a dot of "after:tw-size-2" in its middle. No reference picture yet.
public struct BWRadio: View {
    private let title: String
    private let isOn: Bool
    private let action: () -> Void

    public init(_ title: String, isOn: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isOn = isOn
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: isOn ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                Text(title)
            }
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
