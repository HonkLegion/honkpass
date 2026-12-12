import SwiftUI

/// `bit-simple-dialog` with the content of the configurable one: a question with an icon, a title,
/// a text and the buttons under each other. Source: libs/components/src/dialog/simple-dialog/
/// simple-dialog.component.html and simple-configurable-dialog. Put it over the whole window content.
public struct BWSimpleDialog: View {
    /// `SimpleDialogType`: it chooses the icon and its colour.
    public enum Kind: Sendable {
        /// "bwi-info-circle" in "tw-text-info"
        case info
        /// "bwi-exclamation-triangle" in "tw-text-warning"
        case warning
        /// "bwi-error" in "tw-text-danger", and the accept button is a danger button
        case danger

        var icon: BWIcon {
            switch self {
            case .info: .infoCircle
            case .warning: .exclamationTriangleFill
            case .danger: .error
            }
        }

        var colour: ThemeColor {
            switch self {
            case .info: .info600
            case .warning: .warningSymbol
            case .danger: .danger600
            }
        }
    }

    private let kind: Kind
    private let title: String
    private let text: String
    private let acceptTitle: String
    private let cancelTitle: String
    private let hasCancel: Bool
    private let onAnswer: (Bool) -> Void

    /// - Parameters:
    ///   - acceptTitle: the reference says "yes" unless the dialog names its own.
    ///   - cancelTitle: "no" beside "yes", and "cancel" beside an own accept text.
    ///   - hasCancel: false for a dialog that only tells: it has the accept button alone (`cancelButtonText: null`).
    ///   - onAnswer: true for the accept button; false for the other button, a click beside the dialog and Escape.
    public init(kind: Kind, title: String, text: String, acceptTitle: String? = nil, cancelTitle: String? = nil,
                hasCancel: Bool = true, onAnswer: @escaping (Bool) -> Void) {
        self.hasCancel = hasCancel
        self.kind = kind
        self.title = title
        self.text = text
        self.acceptTitle = acceptTitle ?? BWText["yes"]
        self.cancelTitle = cancelTitle ?? BWText[acceptTitle == nil ? "no" : "cancel"]
        self.onAnswer = onAnswer
    }

    public var body: some View {
        GeometryReader { window in
            ZStack {
                // backdrop: "tw-fixed tw-bg-bg-overlay tw-inset-0"
                Rectangle()
                    .fill(.black.opacity(0.26))
                    .onTapGesture { onAnswer(false) }
                panel
                    // "tw-w-96 tw-max-w-90vw", "tw-my-4"
                    .frame(width: min(360, 0.92 * window.size.width))
                    .padding(.vertical, Metric.space(4))
            }
            .frame(width: window.size.width, height: window.size.height)
        }
        .onExitCommand { onAnswer(false) }
        .bwEscapeLayer { onAnswer(false) }
    }

    /// "tw-pb-6 tw-pt-8 tw-flex tw-flex-col tw-overflow-hidden tw-rounded-3xl tw-border tw-border-solid
    /// tw-border-secondary-100 tw-shadow-lg tw-bg-text-contrast tw-text-main"
    private var panel: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                Image(systemName: kind.icon.systemName)
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.theme(kind.colour))
                    .frame(width: 50, height: 50)
                    .background(.theme(kind == .warning ? .warning600 : kind.colour).opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                Text(title).font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(text).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            VStack(spacing: 8) {
                BWButton(acceptTitle, kind: kind == .danger ? .danger : .primary) { onAnswer(true) }
                if hasCancel { BWButton(cancelTitle) { onAnswer(false) } }
            }
        }
        .padding(22)
        .modifier(DialogSurface(grouped: false))
    }
}
