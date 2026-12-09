import AppKit
import SwiftUI

/// Bundled vector art. Brand artwork uses the current foreground as a template.
public struct Illustration: View {
    public enum Name: String, Sendable {
        case vault
        case brandMark = "brand-mark"
        case brandLockup = "brand-lockup"
        case brandWordmark = "brand-wordmark"
        case noResults = "no-results"
        case itemTypes = "item-types"
        case emptyTrash = "empty-trash"
        case favorites
        case twoFactorAuthenticator = "two-factor-auth-authenticator"
        case twoFactorWebAuthn = "two-factor-auth-webauthn"
        case emailCodeSent = "email-code-sent"
        case noCredentials = "no-credentials"
        case noSend = "no-send"

        fileprivate var isBrand: Bool {
            switch self {
            case .brandMark, .brandLockup, .brandWordmark: true
            default: false
            }
        }
    }

    private let name: Name
    private let isTemplate: Bool
    @Environment(\.colorScheme) private var colorScheme

    public init(_ name: Name, isTemplate: Bool = false) {
        self.name = name
        self.isTemplate = isTemplate
    }

    public var body: some View {
        if let image = Self.image(name, dark: colorScheme == .dark) {
            Image(nsImage: image)
                .renderingMode(isTemplate || name.isBrand ? .template : .original)
                .resizable()
                .aspectRatio(image.size, contentMode: .fit)
                .accessibilityHidden(true)
        }
    }

    /// A plain template lets AppKit draw the same silhouette on all menu bar backgrounds.
    @MainActor
    public static func menuBarBrandMark() -> NSImage? {
        guard let url = resourceURL("brand-menubar"),
              let source = NSImage(contentsOf: url) else { return nil }
        let edge = Metric.statusItemImageSize
        let icon = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                        respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
            return true
        }
        icon.isTemplate = true
        return icon
    }

    /// Whether DesignKit has the drawing for an appearance.
    public static func exists(_ name: Name, dark: Bool) -> Bool {
        resourceURL(fileName(name, dark: dark)) != nil
    }

    private static func resourceURL(_ file: String) -> URL? {
        Bundle.module.url(forResource: file, withExtension: "svg", subdirectory: "Resources/Illustrations")
    }

    private static func fileName(_ name: Name, dark: Bool) -> String {
        name.isBrand ? name.rawValue : "\(name.rawValue)-\(dark ? "dark" : "light")"
    }

    @MainActor private static var cache: [String: NSImage] = [:]

    @MainActor
    private static func image(_ name: Name, dark: Bool) -> NSImage? {
        let file = fileName(name, dark: dark)
        if let cached = cache[file] { return cached }
        guard let url = resourceURL(file),
              let image = NSImage(contentsOf: url) else {
            assertionFailure("DesignKit illustration \(file) is missing")
            return nil
        }
        cache[file] = image
        return image
    }
}
