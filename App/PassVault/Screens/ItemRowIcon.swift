import DesignKit
import SwiftUI
import VaultModel

/// `app-vault-icon`: the picture of the brand of a card, the icon of the website of a login,
/// or the icon of the type of the item.
struct ItemRowIcon: View {
    let model: AppModel
    let item: VaultItemSummary

    var badgeSize: CGFloat?

    var body: some View {
        if let brand = item.cardBrand, CardBrandImage.exists(for: brand) {
            CardBrandImage(brand: brand)
        } else if let host = item.websiteHost {
            WebsiteIcon(model: model, host: host, size: badgeSize ?? Metric.space(6)) { fallback }
        } else {
            fallback
        }
    }

    @ViewBuilder private var fallback: some View {
        if let badgeSize {
            let badge = Self.badge(for: item.type, host: item.websiteHost)
            VaultBadge(badge.symbol, tint: badge.tint, size: badgeSize)
        } else {
            IconView(Self.icon(for: item.type), size: TextStyle.body.size * 4 / 3)
                .foregroundStyle(.theme(.textMuted))
        }
    }

    static func badge(for type: ItemType, host: String? = nil) -> (symbol: String, tint: Color) {
        switch type {
        case .login:
            switch host?.split(separator: ".").first {
            case "mail", "webmail": ("envelope", .theme(.vaultLogin))
            case "shop", "store": ("bag", .orange)
            default: ("globe", .theme(.vaultLogin))
            }
        case .identity: ("person.text.rectangle", .theme(.vaultIdentity))
        case .card: ("creditcard", .theme(.vaultPayment))
        case .secureNote: ("note", .theme(.vaultNote))
        case .sshKey: ("key", .theme(.vaultKey))
        }
    }

    static func icon(for type: ItemType) -> BWIcon {
        switch type {
        case .login: .globe
        case .secureNote: .stickyNote
        case .card: .creditCard
        case .identity: .idCard
        case .sshKey: .key
        }
    }
}
