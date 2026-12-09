import AppKit
import DesignKit
import SwiftUI
import Testing

@MainActor
struct AutoFillContrastTests {
    @Test func accountSymbolsHaveContrastOnLightAndDarkPickerBackgrounds() throws {
        let linearSRGB = try #require(CGColorSpace(name: CGColorSpace.linearSRGB).flatMap(NSColorSpace.init(cgColorSpace:)))
        for appearance in [ColorScheme.light, .dark] {
            for selected in [true, false] {
                // These neutral surfaces match the sampled glass in the synthetic picker.
                let gray = appearance == .light ? 0.63 : 0.12
                let surface = Color(.sRGB, white: gray, opacity: 1)
                let row = AutoFillAccountRow("Atlas", username: "demo", isSelected: selected, isProtected: false) {}
                    .frame(width: 320)
                    .background(surface)
                    .accentColor(Color(.sRGB, red: 0, green: 0.48, blue: 1))
                    .environment(\.colorScheme, appearance)
                let renderer = ImageRenderer(content: row)
                renderer.scale = 2
                let pixels = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
                let centerY = pixels.pixelsHigh / 2
                // At 2× the icon is centered at x=45. Sample the row background before the symbol.
                let background = try luminance(pixels, x: 25, y: centerY, space: linearSRGB)
                var contrastingPixels = 0
                for y in (centerY - 15)...(centerY + 15) {
                    for x in 30...60 {
                        let ink = try luminance(pixels, x: x, y: y, space: linearSRGB)
                        if (max(ink, background) + 0.05) / (min(ink, background) + 0.05) >= 3 {
                            contrastingPixels += 1
                        }
                    }
                }
                // Several pixels of the stroke must meet the 3:1 ratio.
                #expect(contrastingPixels >= 20, "Visible icon strokes in \(appearance), selected: \(selected)")
            }
        }
    }

    private func luminance(_ image: NSBitmapImageRep, x: Int, y: Int, space: NSColorSpace) throws -> CGFloat {
        let color = try #require(image.colorAt(x: x, y: y)?.usingColorSpace(space))
        return 0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent
    }
}
