import CryptoKit
import Engine
import Foundation

/// The check of a leaked password as Bitwarden does it (libs/common/src/services/audit.service.ts):
/// the range API of Pwned Passwords. Only the first five characters of the SHA-1 of the password
/// leave this Mac; the service answers with every known ending for them and the comparison is
/// done here. This request is sent only when the user asks for the check.
///
/// The hash is the one the service asks for, computed by CryptoKit. It is not vault cryptography.
public struct PwnedPasswords: PasswordLeaksPort {
    private static let api = URL(string: "https://api.pwnedpasswords.com/range/")!
    let http = HTTPClient()

    public init() {}

    public func timesLeaked(_ password: String) async throws -> Int {
        let hash = Self.hashParts(of: password)
        var request = URLRequest(url: Self.api.appending(path: hash.start))
        // The service then pads its answer, so that its size says nothing about the range.
        request.setValue("true", forHTTPHeaderField: "Add-Padding")
        request.setValue(ClientIdentity.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, status) = try await http.send(request, maximumBytes: 4_194_304)
        return try Self.count(of: hash.ending, data: data, status: status)
    }

    static func count(of ending: String, data: Data, status: Int) throws -> Int {
        guard status == 200, let answer = String(data: data, encoding: .utf8) else {
            throw EngineError.server("The leaked password check could not be completed.")
        }
        return try count(of: ending, in: answer)
    }

    /// The SHA-1 of the password in upper-case hexadecimal: its first five characters and the rest.
    static func hashParts(of password: String) -> (start: String, ending: String) {
        let hash = Insecure.SHA1.hash(data: Data(password.utf8)).map { String(format: "%02X", $0) }.joined()
        return (String(hash.prefix(5)), String(hash.dropFirst(5)))
    }

    /// The answer has one line "ENDING:COUNT" for each known hash of the range.
    static func count(of ending: String, in answer: String) throws -> Int {
        let invalid = EngineError.server("The leaked password service returned an invalid range.")
        var lines = answer.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
        if lines.last?.isEmpty == true { lines.removeLast() }
        guard !lines.isEmpty else { throw invalid }
        var seen = Set<Substring>()
        var matches = 0
        var hasRecord = false
        // Validate the entire range, including padding and any records following a match.
        for line in lines {
            let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0].utf8.count == 35,
                  parts[0].utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) }),
                  parts[1].utf8.allSatisfy({ (48...57).contains($0) }), let count = Int(parts[1]),
                  seen.insert(parts[0]).inserted else { throw invalid }
            if count > 0 { hasRecord = true }
            if parts[0] == ending { matches = count }
        }
        // Zeroes are padding. They cannot establish that the service sent a real range.
        guard hasRecord else { throw invalid }
        return matches
    }
}
