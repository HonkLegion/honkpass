import SwiftUI

/// `bit-toast`: libs/components/src/toast/toast.component.html. The app shows toasts at the top
/// right of the window, 12 pixels from the edges (the "toast-top-right" place of ngx-toastr).
public struct BWToast: View {
    public enum Variant: Sendable {
        case success, error, info, warning

        var icon: BWIcon {
            switch self {
            case .success: .checkCircle
            case .error: .error
            case .info: .infoCircle
            case .warning: .exclamationTriangle
            }
        }

        /// "tw-bg-success-100", "tw-bg-danger-100", "tw-bg-info-100", "tw-bg-warning-100"
        var tint: Color {
            switch self {
            case .success: .green
            case .error: .theme(.vaultDanger)
            case .info: .theme(.vaultSymbol)
            case .warning: .orange
            }
        }
    }

    /// `--bit-toast-width`
    public static let width: CGFloat = 19 * Metric.rem

    private let variant: Variant
    private let title: String?
    private let message: String
    private let lifetime: Duration
    private let onClose: () -> Void
    @State private var progress: CGFloat = 1

    /// - Parameter lifetime: how long the bar under the text takes to run out.
    public init(variant: Variant, title: String? = nil, message: String, lifetime: Duration, onClose: @escaping () -> Void) {
        self.variant = variant
        self.title = title
        self.message = message
        self.lifetime = lifetime
        self.onClose = onClose
    }

    public var body: some View {
        HStack(spacing: 10) {
            Image(systemName: variant.icon.systemName)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(variant.tint)
                .frame(width: 30, height: 30)
                .background(variant.tint.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                if let title { Text(title).font(.headline) }
                Text(message).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            BWIconButton(.close, label: BWText["close"], size: .small, action: onClose)
        }
        .padding(12)
        .frame(width: Self.width)
        .overlay(alignment: .bottomLeading) {
            Capsule().fill(variant.tint.opacity(0.8))
                .frame(width: (Self.width - 36) * progress, height: 2)
                .padding(.leading, 18)
        }
        .background { VaultMenuSurface() }
        .onAppear {
            withAnimation(.linear(duration: Double(lifetime.components.seconds))) { progress = 0 }
        }
        .accessibilityElement(children: .combine)
    }
}
