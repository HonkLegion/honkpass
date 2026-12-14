import DesignKit
import EngineLive
import SwiftUI
import VaultModel

struct OpenSSHSettings: View {
    let model: AppModel
    let toasts: ToastCenter
    let editor: OpenSSHConfiguration
    @State private var preview: OpenSSHConfiguration.Preview?
    @State private var busy = false
    private let path = "~/.ssh/config"

    var body: some View {
        SettingsGroup("OpenSSH") {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(verbatim: path).fontWeight(.medium)
                    Spacer()
                    Button(BWText["copy"], systemImage: "doc.on.doc") {
                        Task {
                            do {
                                try await model.copy(text: OpenSSHConfiguration.snippet, isSensitive: false)
                                toasts.show(.success, message: BWText["valueCopied", "OpenSSH"])
                            } catch { failure(BWText["unexpectedError"]) }
                        }
                    }
                }
                Text(verbatim: OpenSSHConfiguration.snippet)
                    .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Text(BWText["hpSSHRuleHint"]).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack { actions }.fixedSize()
                    VStack(alignment: .leading) { actions }
                }.disabled(busy)
            }
        }
        .sheet(item: $preview) { change in
            let removing = change.action == .remove || change.action == .delete
            let title = change.action == .delete ? BWText["delete"] + " " + path : BWText[removing ? "remove" : "add"]
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: path).font(.headline)
                Text(verbatim: change.block.split(separator: "\n").map { (removing ? "− " : "+ ") + $0 }.joined(separator: "\n"))
                    .font(.system(.body, design: .monospaced))
                if !removing { Text(BWText["hpSSHRuleHint"]) }
                if !change.warnings.isEmpty {
                    Label(change.warnings.joined(separator: ", ") + ". " + BWText["hpSSHPriority"],
                          systemImage: "exclamationmark.triangle")
                }
                if let name = change.backup {
                    Text(BWText["hpSSHBackup"] + "\n~/.ssh/" + OpenSSHConfiguration.backupFolder + "/" + name)
                        .font(.callout).textSelection(.enabled)
                }
                HStack {
                    Spacer()
                    Button(BWText["cancel"]) { preview = nil }.keyboardShortcut(.cancelAction)
                    Button(title, role: change.action == .delete ? .destructive : nil) {
                        preview = nil
                        run {
                            try await editor.apply(change)
                            toasts.show(.success, message: BWText["success"] + " · " + path)
                        }
                    }
                }.disabled(busy)
            }.padding(24).frame(width: 494)
        }
    }

    @ViewBuilder private var actions: some View {
        Button(BWText["hpSSHSetup"]) { review(undo: false) }
        Button(BWText["hpSSHUndo"]) { review(undo: true) }
    }

    private func review(undo: Bool) {
        run {
            let change = try await editor.preview()
            let removing = change.action == .remove || change.action == .delete
            guard undo == removing else {
                failure(BWText[undo ? "hpSSHAbsent" : "hpSSHConflict"])
                return
            }
            preview = change
        }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await operation() }
            catch OpenSSHConfiguration.Failure.conflict { failure(BWText["hpSSHConflict"]) }
            catch { failure(BWText["hpSSHUnsafe"]) }
        }
    }

    private func failure(_ message: String) {
        toasts.show(.error, title: path, message: message)
    }
}
