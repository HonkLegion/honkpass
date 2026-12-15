import Darwin
import Engine
import Foundation
import Security
import VaultModel

/// Resolve only local Git signatures. Never use a display name as an authorization key.
struct SSHGitCaller {
    let app: AppAddress
    let bundle: URL
    let helpers: [Data]

    private struct Process: Equatable {
        let pid: pid_t
        let parent: pid_t
        let seconds: UInt64
        let micros: UInt64
        let path: String

        init?(_ pid: pid_t) {
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout.size(ofValue: info))
            var bytes = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
            guard pid > 1, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
                  info.pbi_uid == getuid(), info.pbi_pid == pid,
                  proc_pidpath(pid, &bytes, UInt32(bytes.count)) > 0 else { return nil }
            self.pid = pid
            parent = pid_t(info.pbi_ppid)
            seconds = info.pbi_start_tvsec
            micros = info.pbi_start_tvusec
            path = String(decoding: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        }
    }

    static func resolve(socket: Int32) -> Self? {
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout.size(ofValue: token))
        guard getsockopt(socket, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0,
              size == MemoryLayout.size(ofValue: token) else { return nil }
        let audit = withUnsafeBytes(of: token) { Data($0) }
        var pid = pid_t(bitPattern: token.val.5)
        var chain: [Process] = []
        var hashes: [Data] = []
        for depth in 0..<8 {
            guard let process = Process(pid) else { return nil }
            chain.append(process)
            let attributes: CFDictionary = depth == 0
                ? [kSecGuestAttributeAudit: audit] as CFDictionary
                : [kSecGuestAttributePid: pid] as CFDictionary
            var guest: SecCode?
            guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest) == errSecSuccess, let guest else { return nil }
            let executable = URL(fileURLWithPath: process.path)
            let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            if bundle.pathExtension == "app", let info = Bundle(url: bundle),
               info.executableURL?.standardizedFileURL == executable.standardizedFileURL {
                guard let identity = applicationIdentity(guest, bundleID: info.bundleIdentifier),
                      chain.allSatisfy({ Process($0.pid) == $0 }) else { return nil }
                return Self(app: identity, bundle: bundle, helpers: hashes)
            }

            // Only follow the system signer through Git and known shell launchers.
            // Include the actual running code hashes, even for ad hoc Homebrew tools.
            if depth == 0 {
                guard process.path == "/usr/bin/ssh-keygen",
                      AppSignature.ofCode(guest) == AppAddress(bundleID: "com.apple.ssh-keygen", developer: AppAddress.apple)
                else { return nil }
            } else if depth == 1 {
                guard executable.lastPathComponent == "git" else { return nil }
            } else {
                guard ["fish", "zsh", "bash", "sh", "login"].contains(executable.lastPathComponent) else { return nil }
            }
            guard let hash = codeHash(guest) else { return nil }
            hashes.append(hash)
            pid = process.parent
        }
        return nil
    }

    static func applicationIdentity(_ guest: SecCode, bundleID: String?) -> AppAddress? {
        guard let bundleID else { return nil }
        if bundleID != "com.openai.codex.cli" {
            guard let app = AppSignature.ofCode(guest), app.bundleID == bundleID else { return nil }
            return app
        }

        // CodexCLI.app signs its executable as "codex". Keep this exception
        // local to Git signing and require the exact publisher and signing ID.
        let team = "2DC432GLL2"
        let rule = #"anchor apple generic and identifier "codex" and certificate leaf[subject.OU] = "\#(team)""#
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement,
              SecCodeCheckValidity(guest, SecCSFlags(rawValue: kSecCSStrictValidate), requirement) == errSecSuccess
        else { return nil }
        return AppAddress(bundleID: bundleID, developer: team)
    }

    private static func codeHash(_ guest: SecCode) -> Data? {
        var code: SecStaticCode?
        var information: CFDictionary?
        guard SecCodeCheckValidity(guest, [], nil) == errSecSuccess,
              SecCodeCopyStaticCode(guest, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let values = information as? [String: Any],
              let hash = values[kSecCodeInfoUnique as String] as? Data, !hash.isEmpty else { return nil }
        return hash
    }
}
