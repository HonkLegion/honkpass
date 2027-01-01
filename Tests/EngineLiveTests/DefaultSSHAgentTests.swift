import Engine
@testable import EngineLive
import Foundation
import Synchronization
import Testing

struct DefaultSSHAgentTests {
    private let honkPass = "/tmp/honkpass-ssh.sock"
    private let other = "/tmp/other-ssh.sock"
    private let oldApple = "/var/run/com.apple.launchd.ABC123/Listeners"
    private let newApple = "/private/tmp/com.apple.launchd.DEF456/Listeners"

    @Test(arguments: [true, false])
    func appleSocketRotationAcrossLaunchRestoresTheNewAddress(cleanExit: Bool) async {
        let environment = Environment(newApple)
        let selection = DefaultSSHAgent.Selection(previous: oldApple, ownsValue: !cleanExit)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment, selection: selection)
        await agent.prepareForLaunch()
        #expect(await agent.status.isSelected)
        #expect(environment.writes.isEmpty)
        await agent.socketDidStart()
        #expect(environment.socketPath() == honkPass)
        await agent.setAsDefault(false)
        #expect(environment.writes == [honkPass, newApple])
        #expect(await !agent.status.isSelected)
    }

    @Test func appleSocketCanRotateWhileListeningOrStopping() async {
        let environment = Environment(oldApple)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        environment.replaceFromOutside(with: newApple)
        await agent.refresh()
        #expect(await agent.status.isSelected)
        #expect(environment.socketPath() == honkPass)
        await agent.socketWillStop()
        #expect(environment.socketPath() == newApple)
        await agent.socketDidStart()
        environment.replaceFromOutside(with: oldApple)
        await agent.socketWillStop()
        #expect(await agent.status.isSelected)
        #expect(environment.socketPath() == oldApple)
        await agent.socketDidStart()
        #expect(environment.socketPath() == honkPass)
        await agent.prepareForQuit()
        #expect(environment.socketPath() == oldApple)
    }

    @Test(arguments: ["/tmp/third-party/com.apple.launchd.ABC/Listeners",
                      "/tmp/com.apple.launchd./Listeners", "/tmp/com.apple.launchd.ABC/Listeners/extra",
                      "/var/run/com.apple.launchd.ABC/other", "/tmp/other.sock"])
    func nonAppleReplacementsAreNotReclaimed(_ replacement: String) async {
        let environment = Environment(replacement)
        let selection = DefaultSSHAgent.Selection(previous: oldApple, ownsValue: false)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment, selection: selection)
        await agent.socketDidStart()
        #expect(await !agent.status.isSelected)
        #expect(environment.writes.isEmpty)
    }

    private final class Environment: SSHAgentEnvironment {
        private struct State {
            var path: String?
            var failWrites = false
            var writes: [String?] = []
        }

        private let state: Mutex<State>
        private let onWrite: @Sendable () -> Void

        init(_ path: String?, onWrite: @escaping @Sendable () -> Void = {}) {
            state = Mutex(State(path: path))
            self.onWrite = onWrite
        }

        var writes: [String?] { state.withLock { $0.writes } }

        func socketPath() -> String? { state.withLock { $0.path } }

        func setSocketPath(_ path: String?) throws {
            try state.withLock {
                if $0.failWrites { throw TestError.writeFailed }
                $0.path = path
                $0.writes.append(path)
            }
            onWrite()
        }

        func replaceFromOutside(with path: String?) {
            state.withLock { $0.path = path }
        }

        func failWrites(_ fails: Bool) {
            state.withLock { $0.failWrites = fails }
        }

        private enum TestError: Error { case writeFailed }
    }

    @Test(arguments: [nil, "", "/tmp/previous-ssh.sock"] as [String?])
    func optInRestoresExactPriorValue(_ previous: String?) async {
        let environment = Environment(previous)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        #expect(environment.writes.isEmpty)
        await agent.setAsDefault(true)
        #expect(environment.socketPath() == honkPass)
        #expect(await agent.status.isSelected)
        await agent.setAsDefault(false)
        #expect(environment.socketPath() == previous)
        #expect(environment.writes == [honkPass, previous])
        #expect(await !agent.status.isSelected)
    }

    @Test func turningOffThePreferenceWhileStoppedPreventsReactivation() async {
        let environment = Environment(other)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        await agent.socketWillStop()
        #expect(await agent.status.isSelected)
        #expect(await !agent.status.isListening)
        await agent.setAsDefault(false)
        await agent.socketDidStart()
        #expect(await !agent.status.isSelected)
        #expect(environment.writes == [honkPass, other])
    }

    @Test func alreadyConfiguredSocketRemainsOnDisable() async {
        let environment = Environment(honkPass)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        #expect(await agent.status.isSelected)
        await agent.setAsDefault(false)
        #expect(environment.writes.isEmpty)
        #expect(environment.socketPath() == honkPass)
    }

    @Test func foreignChangeIsPreservedWhenSocketStops() async {
        let environment = Environment(nil)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        environment.replaceFromOutside(with: other)
        await agent.socketWillStop()
        await agent.socketDidStart()
        #expect(environment.socketPath() == other)
        #expect(environment.writes == [honkPass])
        #expect(await !agent.status.isSelected)
    }

    @Test func refreshReleasesSelectionIfAnotherAgentTakesOver() async {
        let environment = Environment(nil)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        environment.replaceFromOutside(with: other)
        await agent.refresh()
        #expect(await !agent.status.isSelected)
        #expect(environment.writes == [honkPass])
        await agent.socketWillStop()
        #expect(environment.socketPath() == other)
    }

    @Test(arguments: [nil, "", "/var/run/com.apple.launchd.ABC123/Listeners"] as [String?])
    func refreshKeepsTheDefaultWhenAppleReturnsOrTheAddressDisappears(_ replacement: String?) async {
        let environment = Environment(oldApple)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        environment.replaceFromOutside(with: replacement)
        await agent.refresh()
        #expect(await agent.status.isSelected)
        #expect(await !agent.status.isEnforced)
        #expect(environment.writes == [honkPass, honkPass])
        environment.replaceFromOutside(with: newApple)
        await agent.refresh()
        #expect(environment.socketPath() == honkPass)
        await agent.prepareForQuit()
        #expect(environment.socketPath() == newApple)
    }

    @Test func legacySelectionDoesNotOptIntoEnforcement() async throws {
        let legacy = try PropertyListSerialization.data(fromPropertyList: ["previous": oldApple, "ownsValue": false],
                                                        format: .binary, options: 0)
        let selection = try PropertyListDecoder().decode(DefaultSSHAgent.Selection.self, from: legacy)
        let environment = Environment(other)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment, selection: selection)
        #expect(await agent.status.isSelected)
        #expect(await !agent.status.isEnforced)
        await agent.socketDidStart()
        await agent.setEnforced(true)
        #expect(await !agent.status.isSelected)
        #expect(await !agent.status.isEnforced)
        #expect(environment.writes.isEmpty)
    }

    @Test(arguments: [nil, "/tmp/another.sock"] as [String?])
    func enforcementRestoresTheLatestExternalValue(_ replacement: String?) async {
        let environment = Environment(oldApple)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        await agent.setEnforced(true)
        environment.replaceFromOutside(with: other)
        await agent.refresh()
        environment.replaceFromOutside(with: replacement)
        await agent.refresh()
        await agent.refresh()
        #expect(await agent.status.isEnforced)
        #expect(environment.writes == [honkPass, honkPass, honkPass])
        await agent.setAsDefault(false)
        #expect(environment.socketPath() == replacement)
        #expect(await !agent.status.isEnforced)
        #expect(await !agent.status.isSelected)
    }

    @Test func enforcementSurvivesAnExternalChangeAtQuitAndWaitsForTheNextListener() async throws {
        let saved = Mutex<DefaultSSHAgent.Selection?>(nil)
        let environment = Environment(oldApple)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment, save: { value in saved.withLock { $0 = value } })
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        await agent.setEnforced(true)
        environment.replaceFromOutside(with: other)
        await agent.prepareForQuit()
        await agent.refresh()
        #expect(environment.socketPath() == other)
        let selection = saved.withLock { $0 }
        let data = try PropertyListEncoder().encode(#require(selection))
        let restored = try PropertyListDecoder().decode(DefaultSSHAgent.Selection.self, from: data)
        environment.replaceFromOutside(with: newApple)
        let restarted = DefaultSSHAgent(path: honkPass, environment: environment, selection: restored)
        await restarted.prepareForLaunch()
        #expect(await restarted.status.isEnforced)
        #expect(environment.writes == [honkPass])
        await restarted.socketDidStart()
        #expect(environment.socketPath() == honkPass)
        await restarted.socketWillStop()
        #expect(environment.writes == [honkPass, honkPass, newApple])
    }

    @Test func failedRepairPreservesEnforcementForRetry() async {
        let environment = Environment(oldApple)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        await agent.setEnforced(true)
        environment.replaceFromOutside(with: other)
        environment.failWrites(true)
        await agent.refresh()
        #expect(await agent.status.hasError)
        #expect(await agent.status.isEnforced)
        #expect(environment.socketPath() == other)
        environment.failWrites(false)
        await agent.refresh()
        #expect(await !agent.status.hasError)
        await agent.prepareForQuit()
        #expect(environment.writes == [honkPass, honkPass, other])
    }

    @Test(arguments: [true, false])
    func periodicRepairOnlyRunsWhileEnforcedAndListening(stop: Bool) async throws {
        let environment = Environment(oldApple)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment, checkInterval: .milliseconds(10))
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        await agent.setEnforced(true)
        environment.replaceFromOutside(with: other)
        for _ in 0..<200 where environment.socketPath() != honkPass { try await Task.sleep(for: .milliseconds(5)) }
        #expect(environment.writes == [honkPass, honkPass])
        if stop {
            await agent.socketWillStop()
            #expect(environment.socketPath() == other)
        } else {
            await agent.setEnforced(false)
            #expect(await agent.status.isSelected)
        }
        environment.replaceFromOutside(with: newApple)
        try await Task.sleep(for: .milliseconds(60))
        #expect(environment.socketPath() == newApple)
        #expect(await agent.status.isSelected)
        await agent.prepareForQuit()
    }

    @Test func optInFollowsTheSocketAndSurvivesQuit() async {
        let saved = Mutex<DefaultSSHAgent.Selection?>(nil)
        let environment = Environment(other)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment, save: { value in saved.withLock { $0 = value } })
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        await agent.socketWillStop()
        #expect(environment.socketPath() == other)
        #expect(await agent.status.isSelected)
        await agent.socketDidStart()
        #expect(environment.socketPath() == honkPass)
        await agent.prepareForQuit()
        await agent.socketDidStart()
        #expect(environment.socketPath() == other)

        let restarted = DefaultSSHAgent(path: honkPass, environment: environment, selection: saved.withLock { $0 })
        await restarted.prepareForLaunch()
        #expect(environment.socketPath() == other)
        await restarted.socketDidStart()
        #expect(environment.socketPath() == honkPass)
    }

    @Test func restoredPreferenceRespectsAnotherAgentAtStartup() async {
        let environment = Environment(other)
        let selection = DefaultSSHAgent.Selection(previous: nil, ownsValue: false)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment, selection: selection)
        await agent.prepareForLaunch()
        await agent.socketDidStart()
        #expect(environment.writes.isEmpty)
        #expect(await !agent.status.isSelected)
    }

    @Test func launchRecoversTheValueAfterAnUncleanExit() async {
        let environment = Environment(honkPass)
        let selection = DefaultSSHAgent.Selection(previous: other, ownsValue: true)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment, selection: selection)
        await agent.prepareForLaunch()
        #expect(environment.socketPath() == other)
        #expect(await agent.status.isSelected)
        #expect(await !agent.status.isListening)
    }

    @Test func failedWritesCanBeRetried() async {
        let environment = Environment(other)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.setAsDefault(true)
        #expect(environment.writes.isEmpty)
        #expect(await agent.status.hasError)
        await agent.socketDidStart()
        environment.failWrites(true)
        await agent.setAsDefault(true)
        #expect(await agent.status.hasError)
        #expect(await !agent.status.isSelected)
        #expect(environment.socketPath() == other)
        environment.failWrites(false)
        await agent.setAsDefault(true)
        environment.failWrites(true)
        await agent.setAsDefault(false)
        #expect(await agent.status.hasError)
        #expect(await agent.status.isSelected)
        environment.failWrites(false)
        await agent.setAsDefault(false)
        #expect(await !agent.status.hasError)
        #expect(environment.socketPath() == other)
    }

    @Test func socketMustListenBeforeTheOptionCanApply() async throws {
        let folder = URL(fileURLWithPath: "/private/tmp/hp-default-ssh-" + UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("agent.sock").path
        let environment = Environment(other)
        let agent = DefaultSSHAgent(path: path, environment: environment)
        let socket = UnixSSHAgentSocket(path: path, defaultAgent: agent)
        try await socket.start(NoRequests())
        await agent.setAsDefault(true)
        #expect(environment.socketPath() == path)
        await socket.stop()
        #expect(!FileManager.default.fileExists(atPath: path))
        #expect(environment.socketPath() == other)
        #expect(await !agent.status.isListening)
    }

    @Test func lostSocketDuringRegistrationRestoresPreviousAgent() async {
        let live = Mutex(true)
        let environment = Environment(oldApple) { live.withLock { $0 = false } }
        let selection = DefaultSSHAgent.Selection(previous: oldApple, ownsValue: false, enforce: true)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment, selection: selection)
        await agent.socketDidStart { live.withLock { $0 } }
        #expect(environment.writes == [honkPass, oldApple])
        #expect(await agent.status.hasError)
        #expect(await !agent.status.isListening)
        #expect(await agent.status.isEnforced)
    }

    @Test func enforcementDoesNotAdvertiseAReplacedSocket() async throws {
        let folder = URL(fileURLWithPath: "/private/tmp/hp-default-ssh-" + UUID().uuidString.prefix(8))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("agent.sock")
        let environment = Environment(oldApple)
        let agent = DefaultSSHAgent(path: url.path, environment: environment)
        let original = UnixSSHAgentSocket(path: url.path, defaultAgent: agent)
        let replacement = UnixSSHAgentSocket(path: url.path)
        try await original.start(NoRequests())
        await agent.setAsDefault(true)
        await agent.setEnforced(true)
        environment.replaceFromOutside(with: other)
        try await replacement.start(NoRequests())
        await agent.refreshIfEnforced()
        #expect(environment.writes == [url.path])
        #expect(environment.socketPath() == other)
        #expect(await agent.status.hasError)
        #expect(await !agent.status.isListening)
        await original.stop()
        #expect(FileManager.default.fileExists(atPath: url.path))
        await replacement.stop()
    }

    @Test func failedRestoreStopsEnforcementImmediately() async {
        let environment = Environment(oldApple)
        let agent = DefaultSSHAgent(path: honkPass, environment: environment)
        await agent.socketDidStart()
        await agent.setAsDefault(true)
        await agent.setEnforced(true)
        environment.failWrites(true)
        await agent.setAsDefault(false)
        #expect(await agent.status.hasError)
        #expect(await !agent.status.isEnforced)
        environment.failWrites(false)
        environment.replaceFromOutside(with: other)
        await agent.refreshIfEnforced()
        #expect(environment.socketPath() == other)
        await agent.setAsDefault(false)
        #expect(await !agent.status.isSelected)
    }

    private struct NoRequests: SSHAgentRequests {
        func sshIdentities() async -> [SSHAgentIdentity] { [] }
        func sshSignature(for request: SSHSignRequest) async -> Data? { nil }
    }
}
