#if DEBUG
import VaultModel

/// List metadata for the navigation preview. All hosts are reserved for testing.
enum NavigationSamples {
    static var vault: VaultContents {
        let studio = VaultOrganization(id: "studio-sever", name: "Studio Sever")
        let folders: [VaultFolder] = [
            .init(id: "finance", name: "Finance"),
            .init(id: "cards", name: "Finance/Karty"),
            .init(id: "shopping", name: "Nákupy"),
            .init(id: "travel", name: "Cestování"),
            .init(id: "hotels", name: "Cestování/Hotely"),
            .init(id: "flights", name: "Cestování/Letenky"),
            .init(id: "home", name: "Domácnost"),
            .init(id: "media", name: "Média"),
            .init(id: "development", name: "Vývoj"),
            .init(id: "hosting", name: "Vývoj/Hosting"),
            .init(id: "personal", name: "Osobní"),
            .init(id: "sport", name: "Sport")
        ]
        let collections: [VaultCollection] = [
            .init(id: "infrastructure", organizationID: studio.id, name: "Infrastruktura"),
            .init(id: "servers", organizationID: studio.id, name: "Infrastruktura/Servery"),
            .init(id: "design", organizationID: studio.id, name: "Design"),
            .init(id: "marketing", organizationID: studio.id, name: "Marketing")
        ]

        func login(_ id: String, _ name: String, _ folder: String? = nil,
                   shared: String? = nil, favorite: Bool = false) -> VaultItemSummary {
            let host = id + ".test"
            return VaultItemSummary(id: id, type: .login, name: name,
                                    subtitle: shared == nil ? "ema@posta.test" : "tym@sever.test",
                                    isFavorite: favorite, folderID: folder,
                                    fields: [.username, .password, .website], websiteHost: host,
                                    websites: [.init(address: "https://" + host)],
                                    organizationID: shared == nil ? nil : studio.id,
                                    collectionIDs: shared.map { [$0] } ?? [])
        }

        let items: [VaultItemSummary] = [
            login("airbank", "Air Bank", "finance", favorite: true),
            login("revolut", "Revolut", "finance"),
            login("paypal", "PayPal", "finance"),
            .init(id: "debit", type: .card, name: "Air Bank – osobní", subtitle: "Mastercard, *0246",
                  folderID: "cards", fields: [.cardNumber, .cardSecurityCode], cardBrand: "Mastercard"),
            .init(id: "visa", type: .card, name: "Cestovní karta", subtitle: "Visa, *8642",
                  folderID: "cards", fields: [.cardNumber, .cardSecurityCode], cardBrand: "Visa"),
            login("alza", "Alza", "shopping", favorite: true),
            login("ikea", "IKEA", "shopping"),
            login("rohlik", "Rohlík", "shopping"),
            login("cd", "České dráhy", "travel"),
            login("airbnb", "Airbnb", "hotels"),
            login("booking", "Booking.com", "hotels"),
            login("klm", "KLM", "flights"),
            login("cez", "ČEZ", "home"),
            .init(id: "apartment", type: .secureNote, name: "Byt – předávací protokol",
                  folderID: "home", fields: [.notes], attachmentCount: 1),
            login("netflix", "Netflix", "media"),
            login("spotify", "Spotify", "media"),
            login("github", "GitHub", "development", favorite: true),
            login("docker", "Docker Hub", "development"),
            login("vercel", "Vercel", "hosting"),
            .init(id: "laptop", type: .sshKey, name: "GitHub – MacBook", subtitle: "Ed25519",
                  folderID: "development", fields: [.sshKey, .sshPublicKey, .sshFingerprint]),
            .init(id: "ema", type: .identity, name: "Ema Novotná", subtitle: "ema@posta.test",
                  folderID: "personal", fields: [.identityEmail, .identityAddress]),
            login("apple", "Apple účet", "personal", favorite: true),
            login("strava", "Strava", "sport"),
            login("garmin", "Garmin Connect", "sport"),
            login("proton", "Proton Mail"),
            login("cloudflare", "Cloudflare", shared: "infrastructure"),
            login("grafana", "Grafana", shared: "servers"),
            .init(id: "deploy", type: .sshKey, name: "Nasazení webu", subtitle: "Ed25519",
                  fields: [.sshKey, .sshPublicKey, .sshFingerprint],
                  organizationID: studio.id, collectionIDs: ["servers"]),
            login("figma", "Figma", shared: "design", favorite: true),
            login("adobe", "Adobe Creative Cloud", shared: "design"),
            login("mailchimp", "Mailchimp", shared: "marketing"),
            .init(id: "archive", type: .secureNote, name: "Stará pojistná smlouva",
                  folderID: "finance", isArchived: true, fields: [.notes]),
            .init(id: "trash", type: .login, name: "Původní e-shop", isInTrash: true)
        ]
        return VaultContents(items: items, folders: folders, organizations: [studio], collections: collections)
    }
}
#endif
