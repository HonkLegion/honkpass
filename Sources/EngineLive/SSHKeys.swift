import BitwardenSdk
import Engine
import Foundation
import VaultModel

// The SDK decrypts the item. CryptoKit signs Ed25519 requests and RustCrypto signs hybrid requests.
// The private key is read for one signature and is kept nowhere.

extension SDKVault {
    /// The supported keys of items that are not in the trash and not archived. A key that
    /// two items hold is offered once, for the first of them.
    func sshIdentities() async -> [SSHAgentIdentity] {
        let ids = encryptedItems.withLock { items in
            items.filter { $0.value.type == .sshKey && $0.value.deletedDate == nil && $0.value.archivedDate == nil }.map(\.key)
        }
        var identities: [SSHAgentIdentity] = []
        for id in ids.sorted() {
            guard let view = try? await decrypted(id), let key = view.sshKey,
                  let blob = SSHWire.publicKeyBlob(ofLine: key.publicKey), SSHWire.keyAlgorithm(of: blob) != nil,
                  !identities.contains(where: { $0.publicKeyBlob == blob }) else { continue }
            identities.append(SSHAgentIdentity(itemID: id, name: view.name, publicKeyBlob: blob,
                                               publicKeyFingerprint: SSHWire.fingerprint(of: blob)))
        }
        return identities
    }

    func sshSignature(itemID: String, publicKeyBlob: Data, data: Data, flags: UInt32) async throws -> Data {
        guard flags == 0, let algorithm = SSHWire.keyAlgorithm(of: publicKeyBlob),
              let stored = try await decrypted(itemID).sshKey else { throw EngineError.notFound }
        switch algorithm {
        case .mlDSA44Ed25519:
            guard let signature = sshSignHybrid(privateKey: stored.privateKey, publicKey: publicKeyBlob, message: data) else {
                throw EngineError.notFound
            }
            return signature
        case .ed25519:
            guard let key = OpenSSHEd25519Key(privateKeyText: stored.privateKey), key.publicKeyBlob == publicKeyBlob else {
                throw EngineError.notFound
            }
            guard let signature = key.signature(over: data) else { throw EngineError.unexpected("The SSH key could not sign.") }
            return signature
        }
    }
}
