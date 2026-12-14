import CryptoKit
import Darwin
import Foundation

/// A user-requested edit of the OpenSSH client configuration. No includes are opened.
public actor OpenSSHConfiguration {
    public static let snippet = "Host *\n    IdentityAgent ~/.passvault-ssh-agent.sock"
    public static let backupFolder = ".honkpass-backups"

    public enum Failure: Error { case unsafeFile, changed, damagedBlock, conflict, io }
    public enum Action: Sendable { case create, append, remove, delete }
    public struct Preview: Sendable, Identifiable {
        public let id = UUID()
        public let action: Action
        public let block: String
        public let warnings: [String]
        public let backup: String?
        fileprivate let digest: SHA256.Digest?
        fileprivate let directory: URL
    }

    private static let limit = 2 * 1024 * 1024
    private let directory: URL
    public init(directory: URL) { self.directory = directory }

    private static let begin = "# BEGIN HonkPass IdentityAgent"
    private static let end = "# END HonkPass IdentityAgent"
    private enum Prefix: String, CaseIterable {
        case created, existing, newline
    }

    private struct Edit {
        let action: Action
        let block: String
        let result: Data?
        let warnings: [String]
    }

    private func block(_ prefix: Prefix, _ eol: String) -> String {
        let body = Self.snippet.replacingOccurrences(of: "\n", with: eol)
        return "\(Self.begin) \(prefix.rawValue)\(eol)\(body)\(eol)\(Self.end)\(eol)"
    }

    private func plan(_ data: Data?) throws -> Edit {
        guard let text = String(data: data ?? Data(), encoding: .utf8), !text.utf8.contains(0) else {
            throw Failure.unsafeFile
        }
        let lines = text.components(separatedBy: .newlines)
        let markers = lines.filter { $0.contains(Self.begin) || $0.contains(Self.end) }
        if !markers.isEmpty {
            guard markers.count == 2, let data else { throw Failure.damagedBlock }
            for eol in ["\n", "\r\n"] {
                for prefix in Prefix.allCases {
                    let body = block(prefix, eol)
                    guard let range = data.range(of: Data(body.utf8)),
                          range.lowerBound == 0 || data[range.lowerBound - 1] == 10 else { continue }
                    var start = range.lowerBound
                    if prefix == .newline {
                        guard start >= eol.utf8.count, data[..<start].suffix(eol.utf8.count).elementsEqual(eol.utf8)
                        else { throw Failure.damagedBlock }
                        if range.upperBound == data.count { start -= eol.utf8.count }
                    }
                    // A later directive can depend on our Host * scope.
                    let tail = String(decoding: data[range.upperBound...], as: UTF8.self)
                    for line in tail.split(whereSeparator: \.isNewline) {
                        let code = line.prefix { $0 != "#" }
                        guard let key = code.split(whereSeparator: { $0.isWhitespace || $0 == "=" }).first else { continue }
                        guard ["host", "match"].contains(key.lowercased()) else { throw Failure.damagedBlock }
                        break
                    }
                    var remaining = data
                    remaining.removeSubrange(start..<range.upperBound)
                    let delete = prefix == .created && remaining.isEmpty
                    return Edit(action: delete ? .delete : .remove, block: body,
                                result: delete ? nil : remaining, warnings: [])
                }
            }
            throw Failure.damagedBlock
        }

        // OpenSSH uses the first matching value. Never change an existing default.
        var global = true
        var warnings: [String] = []
        for line in lines {
            let tokens = line.prefix { $0 != "#" }.split { $0.isWhitespace || $0 == "=" }
            guard let keyword = tokens.first?.lowercased() else { continue }
            switch keyword {
            case "host":
                global = tokens.count == 2 && (tokens[1] == "*" || tokens[1] == "\"*\"")
            case "match":
                global = tokens.count == 2 && tokens[1].lowercased() == "all"
                if !warnings.contains("Match") { warnings.append("Match") }
            case "include":
                if !warnings.contains("Include") { warnings.append("Include") }
            case "identityagent":
                if global { throw Failure.conflict }
                if !warnings.contains("IdentityAgent") { warnings.append("IdentityAgent") }
            default: break
            }
        }
        let eol = text.contains("\r\n") ? "\r\n" : "\n"
        let needsNewline = !text.isEmpty && text.utf8.last != 10
        let prefix: Prefix = data == nil ? .created : (needsNewline ? .newline : .existing)
        let body = block(prefix, eol)
        let result = (data ?? Data()) + Data(((needsNewline ? eol : "") + body).utf8)
        guard result.count <= Self.limit else { throw Failure.unsafeFile }
        return Edit(action: data == nil ? .create : .append, block: body, result: result, warnings: warnings)
    }

    public func preview() throws -> Preview {
        let dir = try openDirectory(create: false)
        defer { if dir >= 0 { close(dir) } }
        let data = dir < 0 ? nil : try readConfig(dir)
        let edit = try plan(data)
        return Preview(action: edit.action, block: edit.block, warnings: edit.warnings,
                       backup: data == nil ? nil : "config-\(UUID().uuidString).bak",
                       digest: data.map { SHA256.hash(data: $0) }, directory: directory)
    }

    public func apply(_ preview: Preview) throws {
        guard preview.directory == directory else { throw Failure.changed }
        let dir = try openDirectory(create: preview.action == .create)
        guard dir >= 0 else { throw Failure.changed }
        defer { close(dir) }
        let original = try readConfig(dir)
        guard original.map({ SHA256.hash(data: $0) }) == preview.digest else { throw Failure.changed }
        let edit = try plan(original)
        if let original, let name = preview.backup {
            let folder = Self.backupFolder
            guard mkdirat(dir, folder, 0o700) == 0 || errno == EEXIST else { throw Failure.io }
            let backups = openat(dir, folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard backups >= 0 else { throw Failure.unsafeFile }
            defer { close(backups) }
            try checkOwner(backups, privateOnly: true)
            try writeNew(original, in: backups, name: name)
        }
        if let content = edit.result {
            let temporary = ".honkpass-\(UUID().uuidString)"
            try writeNew(content, in: dir, name: temporary)
            defer { unlinkat(dir, temporary, 0) }
            guard try readConfig(dir) == original else { throw Failure.changed }
            let flags = original == nil ? UInt32(RENAME_EXCL) : 0
            guard renameatx_np(dir, temporary, dir, "config", flags) == 0 else { throw Failure.io }
        } else {
            guard try readConfig(dir) == original else { throw Failure.changed }
            guard unlinkat(dir, "config", 0) == 0 else { throw Failure.io }
        }
    }

    private func checkOwner(_ fd: Int32, privateOnly: Bool = false) throws {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(),
              info.st_mode & (privateOnly ? 0o077 : 0o022) == 0 else { throw Failure.unsafeFile }
    }

    private func openDirectory(create: Bool) throws -> Int32 {
        if create, mkdir(directory.path, 0o700) != 0, errno != EEXIST { throw Failure.io }
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 && errno == ENOENT { return -1 }
        guard fd >= 0 else { throw Failure.unsafeFile }
        do { try checkOwner(fd) } catch { close(fd); throw error }
        return fd
    }

    private func readConfig(_ dir: Int32) throws -> Data? {
        let fd = openat(dir, "config", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw Failure.unsafeFile }
        defer { close(fd) }
        try checkOwner(fd)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_size <= Self.limit else { throw Failure.unsafeFile }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let data = try file.read(upToCount: Int(info.st_size) + 1) ?? Data()
        guard data.count == info.st_size else { throw Failure.changed }
        return data
    }

    private func writeNew(_ data: Data, in dir: Int32, name: String) throws {
        let fd = openat(dir, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.io }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try file.write(contentsOf: data)
            try file.synchronize()
            try file.close()
        } catch {
            unlinkat(dir, name, 0)
            throw Failure.io
        }
    }
}
