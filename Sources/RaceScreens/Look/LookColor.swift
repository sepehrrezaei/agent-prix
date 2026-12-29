import SwiftUI

/// One colour with its light and dark version. It follows the Mac by itself.
public struct LookColor: ShapeStyle, Hashable, Sendable {
    /// Red, green and blue, as in 0xD97757.
    public let light: UInt32
    public let dark: UInt32

    /// Leave out `dark` for a colour that stays the same.
    public init(_ light: UInt32, dark: UInt32? = nil) {
        self.light = light
        self.dark = dark ?? light
    }

    public func resolve(in environment: EnvironmentValues) -> Color {
        let rgb = environment.colorScheme == .dark ? dark : light
        return Color(
            .sRGB,
            red: Double(rgb >> 16 & 0xFF) / 255,
            green: Double(rgb >> 8 & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}
