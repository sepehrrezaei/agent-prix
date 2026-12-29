import CoreText
import Foundation
import SwiftUI

/// The open font that the app brings along, for names and numbers.
enum Saira {
    static func semibold(_ size: CGFloat) -> Font { font("SairaRoman-SemiBold", size) }
    static func bold(_ size: CGFloat) -> Font { font("SairaRoman-Bold", size) }

    /// False when the file is missing. macOS then uses its own font.
    static let isReady: Bool = {
        guard let file = Bundle.screens.url(forResource: "Saira", withExtension: "ttf", subdirectory: "Fonts") else {
            return false
        }
        // For this app only. Nothing is installed on the Mac.
        return CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
    }()

    private static func font(_ name: String, _ size: CGFloat) -> Font {
        isReady ? .custom(name, fixedSize: size) : .system(size: size, weight: .semibold)
    }
}

extension Bundle {
    /// The fonts. In the app they are in Contents/Resources. The
    /// generated `Bundle.module` does not look there, but does find them in tests.
    static let screens: Bundle = Bundle.main.url(forResource: "Race_RaceScreens", withExtension: "bundle")
        .flatMap(Bundle.init(url:)) ?? .module
}
