import Foundation

/// Updates the SSH agent address inherited by new processes in this login session.
protocol SSHAgentEnvironment: Sendable {
    func socketPath() throws -> String?
    func setSocketPath(_ path: String?) throws
}

private struct LaunchctlSSHAgentEnvironment: SSHAgentEnvironment {
    private static let key = "SSH_AUTH_SOCK"

    func socketPath() throws -> String? {
        let output = try run(["getenv", Self.key])
        guard !output.isEmpty else { return nil }
        guard output.last == "\n" else { throw Failure.unexpectedOutput }
        return String(output.dropLast())
    }

    func setSocketPath(_ path: String?) throws {
        if let path {
            _ = try run(["setenv", Self.key, path])
        } else {
            _ = try run(["unsetenv", Self.key])
        }
    }

    private func run(_ arguments: [String]) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.commandFailed }
        guard let result = String(data: data, encoding: .utf8) else { throw Failure.unexpectedOutput }
        return result
    }

    private enum Failure: Error {
        case commandFailed, unexpectedOutput
    }
}

/// The local preference and its saved launchctl value are separate from vault settings.
/// The socket controls when this app can publish its address.
public actor DefaultSSHAgent {
    public struct Status: Equatable, Sendable {
        public let isSelected: Bool
        public let isEnforced: Bool
        public let isListening: Bool
        public let hasError: Bool

        public init(isSelected: Bool = false, isEnforced: Bool = false, isListening: Bool = false, hasError: Bool = false) {
            self.isSelected = isSelected
            self.isEnforced = isEnforced
            self.isListening = isListening
            self.hasError = hasError
        }
    }

    struct Selection: Codable, Equatable, Sendable {
        var previous: String?
        var ownsValue: Bool
        /// Older installations have no such key. Only an explicit true enables enforcement.
        var enforce: Bool?

        /// macOS can restore the same agent or give it a different launchd directory.
        /// launchd can clear the address before restoring Apple's socket.
        func isAppleAgentReturning(at current: String?) -> Bool {
            guard let current else { return false }
            let listener = #/\/(?:private\/)?(?:var\/run|tmp)\/com\.apple\.launchd\.[A-Za-z0-9]+\/Listeners/#
            guard current.wholeMatch(of: listener) != nil else { return false }
            guard let previous, !previous.isEmpty else { return true }
            return previous.wholeMatch(of: listener) != nil
        }
    }

    private static let preferenceKey = "PassVault.defaultSSHAgent"
    private let path: String
    private let environment: any SSHAgentEnvironment
    private let save: @Sendable (Selection?) -> Void
    private let onChange: @Sendable (Status) -> Void
    private var selection: Selection?
    private let checkInterval: Duration
    private var monitor: Task<Void, Never>?
    private var listenerIsCurrent: (@Sendable () -> Bool)?
    private var isListening: Bool { listenerIsCurrent?() == true }
    private var isQuitting = false
    public private(set) var status = Status()

    public init(path: String, onChange: @escaping @Sendable (Status) -> Void) {
        let stored = UserDefaults.standard.data(forKey: Self.preferenceKey)
            .flatMap { try? PropertyListDecoder().decode(Selection.self, from: $0) }
        self.init(path: path, environment: LaunchctlSSHAgentEnvironment(), selection: stored, save: { selection in
            let data = selection.flatMap { try? PropertyListEncoder().encode($0) }
            UserDefaults.standard.set(data, forKey: Self.preferenceKey)
        }, onChange: onChange)
    }

    init(path: String, environment: any SSHAgentEnvironment, selection: Selection? = nil,
         checkInterval: Duration = .seconds(30),
         save: @escaping @Sendable (Selection?) -> Void = { _ in },
         onChange: @escaping @Sendable (Status) -> Void = { _ in }) {
        self.path = path
        self.environment = environment
        self.selection = selection
        self.checkInterval = checkInterval
        self.save = save
        self.onChange = onChange
        status = Status(isSelected: selection != nil, isEnforced: selection?.enforce == true)
    }

    deinit { monitor?.cancel() }

    /// Recover after an unclean exit, before the engine starts the socket.
    public func prepareForLaunch() {
        update(notify: true) { try release(keepSelection: true) }
    }

    public func setAsDefault(_ enabled: Bool) {
        update {
            if enabled {
                guard isListening, !isQuitting else { throw Failure.socketUnavailable }
                let previous = try environment.socketPath()
                if previous == path {
                    if selection == nil { store(Selection(previous: previous, ownsValue: false)) }
                } else {
                    try claim(previous: previous)
                }
            } else {
                // Even if launchctl fails to restore the previous address, stop reclaiming it.
                if var selected = selection, selected.enforce == true {
                    selected.enforce = nil
                    store(selected)
                }
                try release(keepSelection: false)
            }
        }
    }

    public func setEnforced(_ enabled: Bool) {
        guard var selected = selection, !isQuitting else { return }
        update {
            if enabled && !isListening { throw Failure.socketUnavailable }
            selected.enforce = enabled ? true : nil
            store(selected)
            if enabled { try reconcile() }
        }
    }

    public func refresh() {
        guard listenerIsCurrent != nil, selection != nil else { return }
        update { try reconcile() }
    }

    public func refreshIfEnforced() {
        guard selection?.enforce == true, !Task.isCancelled else { return }
        refresh()
    }

    func socketDidStart(isCurrent: @escaping @Sendable () -> Bool = { true }) {
        guard !isQuitting else { return }
        listenerIsCurrent = isCurrent
        update { try reconcile(starting: true) }
    }

    private func reconcile(starting: Bool = false) throws {
        guard let selection else { return }
        guard isListening else { throw Failure.socketUnavailable }
        let current = try environment.socketPath()
        guard current != path else { return }
        guard selection.enforce == true || current?.isEmpty != false || selection.isAppleAgentReturning(at: current)
                || (starting && current == selection.previous) else {
            store(nil)
            return
        }
        try claim(previous: current)
    }

    func socketWillStop() {
        listenerIsCurrent = nil
        update { try release(keepSelection: true) }
    }

    public func prepareForQuit() {
        isQuitting = true
        socketWillStop()
    }

    private func claim(previous: String?) throws {
        guard isListening else { throw Failure.socketUnavailable }
        let oldSelection = selection
        // Keep the restore value even if the app stops between the write and the reply.
        store(Selection(previous: previous, ownsValue: true, enforce: selection?.enforce))
        do {
            try environment.setSocketPath(path)
        } catch {
            if case .success(let current) = Result(catching: { try environment.socketPath() }), current != path {
                store(oldSelection)
            }
            throw error
        }
    }

    private func release(keepSelection: Bool) throws {
        guard var selection else { return }
        if selection.ownsValue {
            let current = try environment.socketPath()
            if current == path {
                try environment.setSocketPath(selection.previous)
            } else if selection.enforce == true || selection.isAppleAgentReturning(at: current) {
                selection.previous = current
            } else if current?.isEmpty == false, current != selection.previous {
                store(nil)
                return
            }
            selection.ownsValue = false
        }
        store(keepSelection ? selection : nil)
    }

    private func store(_ value: Selection?) {
        save(value)
        selection = value
    }

    private func update(notify: Bool = false, _ operation: () throws -> Void) {
        let failed = (try? operation()) == nil
        // The socket may have been replaced while launchctl was reading or writing.
        // Check once more before going idle and never leave our stale address behind.
        let listening = isListening
        let lostSocket = listenerIsCurrent != nil && !listening
        if lostSocket && selection?.ownsValue == true {
            try? release(keepSelection: true)
        }
        let next = Status(isSelected: selection != nil, isEnforced: selection?.enforce == true,
                          isListening: listening, hasError: failed || lostSocket)
        if notify || next != status {
            status = next
            onChange(next)
        }
        if !next.isEnforced || !next.isListening {
            monitor?.cancel()
            monitor = nil
        } else if monitor == nil {
            monitor = Task { [weak self, checkInterval] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: checkInterval) } catch { return }
                    guard let self else { return }
                    await self.refreshIfEnforced()
                }
            }
        }
    }

    private enum Failure: Error {
        case socketUnavailable
    }
}
