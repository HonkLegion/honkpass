import Foundation

/// Shared by server selection, restored sessions and the transport. Never upgrade an old
/// address implicitly. The user must confirm the new endpoint before credentials are sent.
public enum VaultServerURL {
    public static func accepts(_ server: URL) -> Bool {
        permitsTransport(to: server) && server.query == nil && server.fragment == nil
    }

    /// File and API requests may have query parameters. Check the final destination too.
    public static func permitsTransport(to url: URL) -> Bool {
        guard url.baseURL == nil, url.user == nil, url.password == nil,
              let host = url.host(percentEncoded: true)?.lowercased(), !host.isEmpty else { return false }
        switch url.scheme?.lowercased() {
        case "https": return true
        #if DEBUG
        // The development server runs on this Mac.
        case "http": return ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host)
        #endif
        default: return false
        }
    }
}

/// The account PassVault is logged in to on one Vaultwarden server.
public struct Account: Sendable, Codable, Hashable, Identifiable {
    /// The user identifier the server assigned.
    public let id: String
    public let email: String
    public let serverURL: URL

    public init(id: String, email: String, serverURL: URL) {
        self.id = id
        self.email = email
        self.serverURL = serverURL
    }
}
