import AppKit
import Engine

/// The general pasteboard of macOS.
@MainActor public final class MacClipboard: ClipboardPort {
    private var testPasteboard: NSPasteboard?
    private var pasteboard: NSPasteboard { testPasteboard ?? .general }
    private var copiedChange: Int?

    public nonisolated init() {}

    init(pasteboard: NSPasteboard) { testPasteboard = pasteboard }

    public func copy(_ text: String, isSensitive: Bool) async {
        let item = NSPasteboardItem()
        guard item.setString(text, forType: .string) else { return }
        if isSensitive {
            // Publish the text and the hint to clipboard managers together.
            guard item.setString("", forType: .init("org.nspasteboard.ConcealedType")) else { return }
        }
        pasteboard.clearContents()
        copiedChange = pasteboard.writeObjects([item]) ? pasteboard.changeCount : nil
    }

    public func clear(ifStill text: String) async {
        // A newer copy belongs to its owner even if the text is identical.
        guard let copiedChange, pasteboard.changeCount == copiedChange,
              pasteboard.string(forType: .string) == text, pasteboard.changeCount == copiedChange else { return }
        pasteboard.clearContents()
        self.copiedChange = nil
    }

    public func read() async -> String? {
        pasteboard.string(forType: .string)
    }
}
