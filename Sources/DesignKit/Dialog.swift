import SwiftUI

/// Shared sheet for vault tasks. Only the body scrolls, so both the title and actions stay reachable.
public struct BWDialog<Content: View, Footer: View>: View {
    public enum Size: Sendable {
        case small, regular, large

        var maxWidth: CGFloat {
            switch self {
            case .small: 374
            case .regular: 480
            case .large: 614
            }
        }
    }

    private let title: String
    private let titleIcon: BWIcon?
    private let symbol: String?
    private let size: Size
    private let hasAltGround: Bool
    private let onClose: () -> Void
    private let content: Content
    private let footer: Footer

    public init(title: String, titleIcon: BWIcon? = nil, symbol: String? = nil, size: Size = .regular,
                hasAltGround: Bool = false, onClose: @escaping () -> Void,
                @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.titleIcon = titleIcon
        self.symbol = symbol
        self.size = size
        self.hasAltGround = hasAltGround
        self.onClose = onClose
        self.content = content()
        self.footer = footer()
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(0.26).onTapGesture(perform: onClose)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if let titleIcon {
                        IconView(titleIcon, size: 20).foregroundStyle(.theme(.vaultDanger))
                    } else if let symbol {
                        VaultBadge(symbol, tint: .theme(.vaultLogin), size: 30)
                    }
                    Text(title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    VaultCircleButton("xmark", label: BWText["close"], action: onClose)
                }
                .padding(.leading, 22).padding(.trailing, 16)
                .padding(.vertical, 16)
                .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .vertical) {
                    bodyContent.fixedSize(horizontal: false, vertical: true)
                    BWScrollView { bodyContent }
                }
                if Footer.self != EmptyView.self {
                    HStack(spacing: 9) { footer }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.horizontal, 22).padding(.vertical, 16)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .environment(\.vaultInspector, true)
            .environment(\.iconButtonGlyphSize, 15)
            .frame(maxWidth: size.maxWidth)
            .modifier(DialogSurface(grouped: hasAltGround))
            .padding(.horizontal, 18)
            .padding(.top, 46) // Keep tall sheets below the traffic lights in compact windows.
            .padding(.bottom, 18)
        }
        .bwDropdownHost(vaultStyle: true)
        .bwPopoverHost()
        .bwEscapeLayer(close: onClose)
    }

    private var bodyContent: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 3)
            .padding(.bottom, Footer.self == EmptyView.self ? 19 : 0)
    }
}

struct DialogSurface: ViewModifier {
    let grouped: Bool
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.pixelLength) private var pixel

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22)
        content
            .background {
                shape.fill(.theme(grouped ? .vaultDetail : .vaultCard))
                    .shadow(color: .black.opacity(0.20), radius: 20, y: 9)
            }
            .overlay(shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.46 : 0.16), lineWidth: pixel)
                .allowsHitTesting(false))
    }
}

public extension BWDialog where Footer == EmptyView {
    /// A dialog without a footer row.
    init(title: String, size: Size = .regular, onClose: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.init(title: title, size: size, onClose: onClose, content: content, footer: { EmptyView() })
    }
}
