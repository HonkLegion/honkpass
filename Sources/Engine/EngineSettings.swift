import Foundation
import VaultModel

/// When a copied value leaves the clipboard. The options are the ones Bitwarden desktop offers.
public enum ClipboardClearing: Sendable, Codable, Hashable {
    case never
    case after(seconds: Int)
}

public enum VaultSyncInterval: Int, Codable, Sendable {
    case disabled = 0, fiveMinutes = 5, fifteenMinutes = 15, thirtyMinutes = 30, oneHour = 60
}

/// What the user has set for an account on this Mac. The engine keeps it in the account store,
/// where it survives a logout, and acts on it; clients show it and send a changed copy.
public struct EngineSettings: Sendable, Codable, Equatable {
    public var lockPolicy: LockPolicy
    public var clipboardClearing: ClipboardClearing
    /// Ask the icon service of the server for the pictures of websites.
    public var showsWebsiteIcons: Bool
    public var usesGravatar = true
    public var syncInterval: VaultSyncInterval = .fifteenMinutes
    /// What the generator was last asked for.
    public var generator: GeneratorOptions
    /// The SSH agent: whether SSH clients can use the keys of the vault, and how it asks.
    public var sshAgent: SSHAgentSettings
    /// "Ask for Touch ID on app start": a client asks for Touch ID by itself when it first
    /// shows the locked vault. The engine only keeps the choice.
    public var asksForBiometricsOnStart: Bool

    /// The defaults of Bitwarden desktop (docs/reference/settings-*.png).
    public static let `default` = EngineSettings(lockPolicy: .default, clipboardClearing: .after(seconds: 300),
                                                 showsWebsiteIcons: true)

    /// Only in memory while the saved choices cannot be read. New accounts still get the defaults.
    static let protective: EngineSettings = {
        var settings = EngineSettings(lockPolicy: LockPolicy(timeout: .afterInactivity(minutes: 1), action: .lock),
                                      clipboardClearing: .after(seconds: 10), showsWebsiteIcons: false)
        settings.usesGravatar = false
        settings.syncInterval = .disabled
        return settings
    }()

    public init(lockPolicy: LockPolicy, clipboardClearing: ClipboardClearing, showsWebsiteIcons: Bool,
                generator: GeneratorOptions = GeneratorOptions(), sshAgent: SSHAgentSettings = .default,
                asksForBiometricsOnStart: Bool = false) {
        self.sshAgent = sshAgent
        self.asksForBiometricsOnStart = asksForBiometricsOnStart
        self.lockPolicy = lockPolicy
        self.clipboardClearing = clipboardClearing
        self.showsWebsiteIcons = showsWebsiteIcons
        self.generator = generator
    }

    /// A file of an older version may lack a setting; it then has its default.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = EngineSettings.default
        // A missing key is a legacy file. A present but invalid value is a read error.
        func choice<T: Decodable>(_ key: CodingKeys, default value: T) throws -> T {
            try container.contains(key) ? container.decode(T.self, forKey: key) : value
        }
        lockPolicy = try choice(.lockPolicy, default: fallback.lockPolicy)
        clipboardClearing = try choice(.clipboardClearing, default: fallback.clipboardClearing)
        showsWebsiteIcons = try choice(.showsWebsiteIcons, default: fallback.showsWebsiteIcons)
        usesGravatar = try choice(.usesGravatar, default: fallback.usesGravatar)
        syncInterval = try choice(.syncInterval, default: fallback.syncInterval)
        // Options this version cannot read are the defaults again; they hold no secret and no choice of safety.
        generator = (try? container.decodeIfPresent(GeneratorOptions.self, forKey: .generator)) ?? fallback.generator
        // An agent whose settings cannot be read is off.
        sshAgent = (try? container.decodeIfPresent(SSHAgentSettings.self, forKey: .sshAgent)) ?? fallback.sshAgent
        asksForBiometricsOnStart = (try? container.decodeIfPresent(Bool.self, forKey: .asksForBiometricsOnStart))
            ?? fallback.asksForBiometricsOnStart
    }
}
