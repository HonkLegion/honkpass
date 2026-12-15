#if DEBUG
import Engine
import EngineLive
import Foundation

/// A synthetic socket that records the verified caller and always refuses to sign.
actor SSHGitSmoke: SSHAgentRequests {
    private var matched = false
    private let blob = Data([0, 0, 0, 11]) + Data("ssh-ed25519".utf8) + Data([0, 0, 0, 32]) + Data(repeating: 1, count: 32)

    func sshIdentities() async -> [SSHAgentIdentity] {
        [SSHAgentIdentity(itemID: "test", name: "Synthetic", publicKeyBlob: blob)]
    }

    func sshSignature(for request: SSHSignRequest) async -> Data? {
        matched = request.publicKeyBlob == blob && request.verifiedGitSigner?.app.bundleID == Bundle.main.bundleIdentifier
            && request.verifiedGitSigner?.helpers.count == 2 && request.namespace == "git"
        return nil
    }

    func run() async throws -> Bool {
        let directory = URL(fileURLWithPath: "/private/tmp/hp-git-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let socket = directory.appendingPathComponent("agent").path
        let agent = UnixSSHAgentSocket(path: socket)
        try await agent.start(self)
        do {
            let publicKey = directory.appendingPathComponent("test.pub")
            try Data("ssh-ed25519 \(blob.base64EncodedString())\n".utf8).write(to: publicKey)
            for args in [["init", "--quiet", "--template="],
                         ["-c", "user.name=Test", "-c", "user.email=synthetic@example.test",
                          "-c", "gpg.format=ssh", "-c", "gpg.ssh.program=/usr/bin/ssh-keygen",
                          "-c", "user.signingkey=\(publicKey.path)", "commit", "--allow-empty", "-S", "-m", "test"]] {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
                process.arguments = args
                process.currentDirectoryURL = directory
                process.environment = ["HOME": directory.path, "PATH": "/usr/bin:/bin", "SSH_AUTH_SOCK": socket,
                                       "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null"]
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                try process.run()
                while process.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
                if args.first == "init", process.terminationStatus != 0 { break }
            }
        } catch {
            await agent.stop()
            throw error
        }
        await agent.stop()
        return matched
    }
}
#endif
