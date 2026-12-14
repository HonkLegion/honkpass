import EngineLive
import Foundation
import Testing

struct OpenSSHConfigurationTests {
    private final class Fixture {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var directory: URL { home.appendingPathComponent(".ssh") }
        var config: URL { directory.appendingPathComponent("config") }
        var backups: URL { directory.appendingPathComponent(OpenSSHConfiguration.backupFolder) }
        lazy var editor = OpenSSHConfiguration(directory: directory)

        init(_ text: String? = nil) throws {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
            if let text {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                try Data(text.utf8).write(to: config)
            }
        }

        deinit { try? FileManager.default.removeItem(at: home) }
        func mode(_ url: URL) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        }
    }

    @Test func newConfigIsCreatedOnlyAfterConfirmation() async throws {
        let f = try Fixture()
        let preview = try await f.editor.preview()
        #expect(preview.action == .create)
        #expect(preview.backup == nil)
        #expect(!FileManager.default.fileExists(atPath: f.directory.path))
        try await f.editor.apply(preview)
        #expect(try f.mode(f.directory) == 0o700)
        #expect(try f.mode(f.config) == 0o600)
        let undo = try await f.editor.preview()
        #expect(undo.action == .delete)
        let backup = f.backups.appendingPathComponent(try #require(undo.backup))
        try await f.editor.apply(undo)
        #expect(!FileManager.default.fileExists(atPath: f.config.path))
        #expect(try Data(contentsOf: backup) == Data(preview.block.utf8))
    }

    @Test(arguments: ["", "# test", "Host demo\n    User demo\n", "# text\r\nHost test\r\n  Port 2222",
                      "# IdentityAgent none\nHost private\n  IdentityAgent = none\n"])
    func roundTrip(_ original: String) async throws {
        let f = try Fixture(original)
        let preview = try await f.editor.preview()
        #expect(preview.action == .append)
        #expect(!FileManager.default.fileExists(atPath: f.backups.path))
        try await f.editor.apply(preview)
        let backup = f.backups.appendingPathComponent(try #require(preview.backup))
        #expect(try Data(contentsOf: backup) == Data(original.utf8))
        #expect(try f.mode(backup) == 0o600)
        #expect(try f.mode(f.backups) == 0o700)
        await #expect(throws: OpenSSHConfiguration.Failure.changed) { try await f.editor.apply(preview) }
        let undo = try await f.editor.preview()
        #expect(undo.action == .remove)
        try await f.editor.apply(undo)
        #expect(try Data(contentsOf: f.config) == Data(original.utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.backups.path).count == 2)
    }

    @Test(arguments: ["IdentityAgent none", "HOST * # default\n  identityAGENT=/tmp/example.sock",
                      "Match all\n IdentityAgent none"])
    func existingDefaultIsNotOverridden(_ original: String) async throws {
        let f = try Fixture(original)
        await #expect(throws: OpenSSHConfiguration.Failure.conflict) { try await f.editor.preview() }
        #expect(try Data(contentsOf: f.config) == Data(original.utf8))
    }

    @Test func detectsRulesWithoutOpeningIncludesAndPreservesLaterEdits() async throws {
        let original = "Include test.d/*\nMatch host test\n  IdentityAgent none\n"
        let f = try Fixture(original)
        let preview = try await f.editor.preview()
        #expect(preview.warnings == ["Include", "Match", "IdentityAgent"])
        try await f.editor.apply(preview)
        let stale = try await f.editor.preview()
        let extra = "Host later\n  Port 2223\n"
        try Data((original + preview.block + extra).utf8).write(to: f.config)
        await #expect(throws: OpenSSHConfiguration.Failure.changed) { try await f.editor.apply(stale) }
        let fresh = try await f.editor.preview()
        try await f.editor.apply(fresh)
        #expect(try Data(contentsOf: f.config) == Data((original + extra).utf8))
    }

    @Test func editedOrDuplicatedMarkersAreNotRemoved() async throws {
        let f = try Fixture("# before\n")
        let block = try await f.editor.preview().block
        for invalid in [block + block, block + "# added later\n  Port 2223\n",
                        block.replacingOccurrences(of: "Host *", with: "Host demo"),
                        "# BEGIN HonkPass IdentityAgent existing\n"] {
            try Data(invalid.utf8).write(to: f.config)
            await #expect(throws: OpenSSHConfiguration.Failure.damagedBlock) { try await f.editor.preview() }
            #expect(try Data(contentsOf: f.config) == Data(invalid.utf8))
        }
    }

    @Test func rejectsSymlinksAndFailedBackup() async throws {
        let f = try Fixture("# protected\n")
        let preview = try await f.editor.preview()
        let other = f.home.appendingPathComponent("other")
        try FileManager.default.moveItem(at: f.config, to: other)
        try FileManager.default.createSymbolicLink(at: f.config, withDestinationURL: other)
        await #expect(throws: OpenSSHConfiguration.Failure.unsafeFile) { try await f.editor.apply(preview) }
        try FileManager.default.removeItem(at: f.config)
        try FileManager.default.moveItem(at: other, to: f.config)
        try FileManager.default.createSymbolicLink(at: f.backups, withDestinationURL: f.home)
        await #expect(throws: OpenSSHConfiguration.Failure.unsafeFile) { try await f.editor.apply(preview) }
        #expect(try Data(contentsOf: f.config) == Data("# protected\n".utf8))
    }

    @Test func openSSHRespectsSpecificAgentBeforeFallback() async throws {
        let f = try Fixture("Host work.test\n  IdentityAgent /tmp/demo-agent.sock\n")
        let preview = try await f.editor.preview()
        #expect(preview.warnings == ["IdentityAgent"])
        try await f.editor.apply(preview)
        for (host, expected) in [("work.test", "/tmp/demo-agent.sock"), ("other.test", ".passvault-ssh-agent.sock")] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
            process.arguments = ["-G", "-F", f.config.path, host]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
            #expect(lines.contains { $0.hasPrefix("identityagent ") && $0.hasSuffix(expected) })
        }
    }
}
