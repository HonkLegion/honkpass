import AppKit
import SwiftUI

/// One colour of the Bitwarden theme with its light and dark value, as 0xRRGGBBAA in sRGB.
/// The values are in Generated/Colors.generated.swift. Views use these and no literal colours.
public struct ThemeColor: Sendable, Hashable {
    public let light: UInt32
    public let dark: UInt32

    public init(light: UInt32, dark: UInt32) {
        self.light = light
        self.dark = dark
    }

    public var color: Color { Color(nsColor: nsColor) }

    public var nsColor: NSColor {
        let light = light, dark = dark
        return NSColor(name: nil) { appearance in
            Self.make(appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light)
        }
    }

    /// The same colour with its alpha multiplied, like Tailwind's `/50` suffix.
    public func opacity(_ factor: Double) -> ThemeColor {
        func scaled(_ value: UInt32) -> UInt32 {
            let alpha = UInt32((Double(value & 0xFF) * factor).rounded())
            return (value & 0xFFFF_FF00) | min(alpha, 255)
        }
        return ThemeColor(light: scaled(light), dark: scaled(dark))
    }

    public static let clear = ThemeColor(light: 0, dark: 0)

    private static func make(_ value: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((value >> 24) & 0xFF) / 255, green: CGFloat((value >> 16) & 0xFF) / 255,
                blue: CGFloat((value >> 8) & 0xFF) / 255, alpha: CGFloat(value & 0xFF) / 255)
    }
}

/// Neutral surfaces for the main vault. Glass is confined to navigation and controls.
public extension ThemeColor {
    static let vaultSky = ThemeColor(light: 0xB5CEF8FF, dark: 0x194173FF)
    static let vaultLavender = ThemeColor(light: 0xD1D8F6FF, dark: 0x22232800)
    static let vaultAqua = ThemeColor(light: 0xADE2EDFF, dark: 0x163D4BFF)
    static let sidebarFrostTop = ThemeColor(light: 0xDCEBFF99, dark: 0x1C3864B0)
    static let sidebarFrostMiddle = ThemeColor(light: 0xE2EAFFB0, dark: 0x19202B9C)
    static let sidebarFrostBottom = ThemeColor(light: 0xCDF2FF88, dark: 0x0F2B38C0)
    static let sidebarSelectedFill = ThemeColor(light: 0xFFFFFFC8, dark: 0x69ABFF32)
    static let sidebarSelection = ThemeColor(light: 0x064CAAFF, dark: 0xFFFFFFFF)
    static let vaultSymbol = ThemeColor(light: 0x0066DFFF, dark: 0x76BCFFFF)
    static let vaultDanger = ThemeColor(light: 0xC52D25FF, dark: 0xFF786FFF)
    static let warningSymbol = ThemeColor(light: 0xA65A00FF, dark: 0xFFCA55FF)
    static let vaultGlow = ThemeColor(light: 0x007AFFFF, dark: 0x94C8FFFF)
    static let vaultLogin = ThemeColor(light: 0x1385E7FF, dark: 0x147CD9FF)
    static let pickerBadge = ThemeColor(light: 0x0865C8FF, dark: 0x116BCCFF)
    static let vaultPayment = ThemeColor(light: 0x078D8FFF, dark: 0x137E84FF)
    static let vaultIdentity = ThemeColor(light: 0x8256D2FF, dark: 0x8055C8FF)
    static let vaultNote = ThemeColor(light: 0xDB8A0BFF, dark: 0xC27C10FF)
    static let vaultKey = ThemeColor(light: 0x536A87FF, dark: 0x526581FF)
    static let vaultList = ThemeColor(light: 0xFFFFFFFF, dark: 0x222328FF)
    static let vaultDetail = ThemeColor(light: 0xF5F6F9FF, dark: 0x1C1D22FF)
    static let vaultCard = ThemeColor(light: 0xFFFFFFFF, dark: 0x292A30FF)
    static let vaultInput = ThemeColor(light: 0xFFFFFFFF, dark: 0x26272DFF)
    static let vaultLine = ThemeColor(light: 0xDDE2ECFF, dark: 0x42454FFF)
}

public extension ShapeStyle where Self == Color {
    /// `.foregroundStyle(.theme(.fgHeading))`
    static func theme(_ color: ThemeColor) -> Color { color.color }
}

/// System semantic colors for native surfaces that manage their own material and contrast.
public enum NativeColor {
    public static var label: NSColor { .labelColor }
    public static var secondaryLabel: NSColor { .secondaryLabelColor }
    public static var danger: NSColor { .systemRed }
    public static var accent: NSColor { .controlAccentColor }
}
