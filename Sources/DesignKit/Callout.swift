import SwiftUI

/// `bit-callout` of the type "info" with a title and the button that dismisses it:
/// libs/components/src/callout. "tw-border tw-border-solid tw-rounded-xl tw-ps-4 tw-pe-2",
/// "tw-pt-3 tw-pb-4", "tw-bg-bg-brand-softer tw-border-border-brand-soft"; it keeps its "tw-mb-4".
public struct BWCallout<Content: View>: View {
    private let title: String
    private let isWarning: Bool
    private let onDismiss: (() -> Void)?
    private let content: Content

    /// - Parameters:
    ///   - isWarning: the type "warning": its colours, and "bwi-exclamation-triangle" before the title.
    ///   - onDismiss: nil for a callout that cannot be closed: it has no cross.
    public init(title: String, isWarning: Bool = false, onDismiss: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.isWarning = isWarning
        self.onDismiss = onDismiss
        self.content = content()
    }

    public var body: some View {
        let tint = isWarning ? Color.orange : Color.theme(.vaultSymbol)
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isWarning ? "exclamationmark.triangle.fill" : "lightbulb.fill")
                .font(.system(size: 15)).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                content.font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let onDismiss { BWIconButton(.close, label: BWText["close"], size: .small, action: onDismiss) }
        }
        .padding(13)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
        .padding(.bottom, 14)
    }
}

/// `bit-callout` without a title, of the type success or warning: one line with an icon, as the
/// dialog "confirm autofill" of the browser extension shows a website
/// (libs/components/src/callout): "tw-mb-4 tw-border tw-rounded-xl tw-ps-4 tw-pe-2", the
/// content "tw-py-2", in "tw-bg-bg-success-soft tw-border-border-success-soft" or the warning
/// colours, the icon in the strong colour of the type. The text is "tw-font-mono
/// tw-line-clamp-1 tw-break-all".
public struct BWStatusCallout: View {
    public enum Kind: Sendable {
        case success, warning
    }

    private let text: String
    private let kind: Kind
    private let icon: BWIcon

    public init(_ text: String, kind: Kind, icon: BWIcon) {
        self.text = text
        self.kind = kind
        self.icon = icon
    }

    public var body: some View {
        let radius: CGFloat = 10
        HStack(alignment: .firstTextBaseline, spacing: Metric.space(2)) {
            IconView(icon, size: TextStyle.sm.size)
                .foregroundStyle(.theme(kind == .success ? .fgSuccessStrong : .fgWarningStrong))
            Text(text)
                .font(Font(BWFont.monoCT(TextStyle.sm.size)))
                .foregroundStyle(.theme(.textMain))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Metric.space(2))
        .padding(.leading, Metric.space(4))
        .padding(.trailing, Metric.space(2))
        .background(RoundedRectangle(cornerRadius: radius).fill((kind == .success ? Color.green : Color.orange).opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: radius)
            .strokeBorder((kind == .success ? Color.green : Color.orange).opacity(0.30), lineWidth: 1))
        .padding(.bottom, Metric.space(4))
        .accessibilityElement(children: .combine)
    }
}
