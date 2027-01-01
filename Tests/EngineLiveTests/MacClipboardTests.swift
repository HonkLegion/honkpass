import AppKit
@testable import EngineLive
import Testing

@MainActor @Suite struct MacClipboardTests {
    @Test func sensitiveTextAndItsConcealmentHintBelongToOneCopy() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let clipboard = MacClipboard(pasteboard: board)
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let link = "https://vault.example/#/send/example/synthetic"
        await clipboard.copy(link, isSensitive: true)
        let items = try #require(board.pasteboardItems)
        try #require(items.count == 1)
        #expect(items[0].types.contains(concealed))
        #expect(items[0].string(forType: .string) == link)
        await clipboard.clear(ifStill: link)
        #expect(await clipboard.read() == nil)

        await clipboard.copy(link, isSensitive: true)
        board.clearContents()
        board.setString(link, forType: .string)
        await clipboard.clear(ifStill: link)
        #expect(await clipboard.read() == link)
        await clipboard.copy("example", isSensitive: false)
        #expect(board.types?.contains(concealed) == false)
    }
}
