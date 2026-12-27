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
        public let isListening: Bool
        public let hasError: Bool

        public init(isSelected: Bool = false, isListening: Bool = false, hasError: Bool = false) {
            self.isSelected = isSelected
            self.isListening = isListening
            self.hasError = hasError
        }
    }

    struct Selection: Codable, Equatable, Sendable {
        var previous: String?
        var ownsValue: Bool

        /// A new login session may give Apple's agent a different launchd directory.
        /// Match both full paths so a custom agent still wins over our preference.
        func isAppleRotation(to current: String?) -> Bool {
            guard let previous, let current, previous != current else { return false }
            let listener = #/\/(?:private\/)?(?:var\/run|tmp)\/com\.apple\.launchd\.[A-Za-z0-9]+\/Listeners/#
            return previous.wholeMatch(of: listener) != nil && current.wholeMatch(of: listener) != nil
        }
    }

    private static let preferenceKey = "PassVault.defaultSSHAgent"
    private let path: String
    private let environment: any SSHAgentEnvironment
    private let save: @Sendable (Selection?) -> Void
    private let onChange: @Sendable (Status) -> Void
    private var selection: Selection?
    private var isListening = false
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
         save: @escaping @Sendable (Selection?) -> Void = { _ in },
         onChange: @escaping @Sendable (Status) -> Void = { _ in }) {
        self.path = path
        self.environment = environment
        self.selection = selection
        self.save = save
        self.onChange = onChange
        status = Status(isSelected: selection != nil)
    }

    /// Recover after an unclean exit, before the engine starts the socket.
    public func prepareForLaunch() {
        update { try release(keepSelection: true) }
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
                try release(keepSelection: false)
            }
        }
    }

    public func refresh() {
        guard isListening, let selection else { return }
        update {
            let current = try environment.socketPath()
            guard current != path else { return }
            if selection.isAppleRotation(to: current) {
                try claim(previous: current)
            } else {
                store(nil)
            }
        }
    }

    func socketDidStart() {
        guard !isQuitting else { return }
        isListening = true
        update {
            guard let selection else { return }
            let current = try environment.socketPath()
            if current == path { return }
            guard current == selection.previous || current == nil || selection.isAppleRotation(to: current) else {
                store(nil)
                return
            }
            try claim(previous: current)
        }
    }

    func socketWillStop() {
        isListening = false
        update { try release(keepSelection: true) }
    }

    public func prepareForQuit() {
        isQuitting = true
        socketWillStop()
    }

    private func claim(previous: String?) throws {
        let oldSelection = selection
        // Keep the restore value even if the app stops between the write and the reply.
        store(Selection(previous: previous, ownsValue: true))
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
            } else if selection.isAppleRotation(to: current) {
                selection.previous = current
            } else if current != nil, current != selection.previous {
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

    private func update(_ operation: () throws -> Void) {
        let hasError = (try? operation()) == nil
        status = Status(isSelected: selection != nil, isListening: isListening, hasError: hasError)
        onChange(status)
    }

    private enum Failure: Error {
        case socketUnavailable
    }
}
