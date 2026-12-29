import AppKit
import RaceCore
import SwiftUI
import Testing

@testable import RaceScreens

@MainActor
@Suite struct LookTests {
    private static let services: [ServiceID] = [.claudeCode, .codex, .antigravity, .localModel]
    private let palette = Look.calm.palette

    // MARK: Colours

    @Test func textHasEnoughContrast() {
        let pairs = [palette.text, palette.secondaryText, palette.lowFuelText]
            .flatMap { [($0, palette.card), ($0, palette.panel)] } + [(palette.buttonText, palette.button), (palette.text, palette.quietButton), (palette.text, palette.sidebar)]
        for (text, background) in pairs {
            #expect(contrast(text.light, background.light) >= 4.5)
            #expect(contrast(text.dark, background.dark) >= 4.5)
        }
    }

    @Test func everyServiceHasItsOwnColour() {
        let colors = Self.services.map { palette.colors(for: $0).main }
        #expect(Set(colors.map(\.light)).count == Self.services.count)
        #expect(Set(colors.map(\.dark)).count == Self.services.count)
        #expect(palette.colors(for: ServiceID(rawValue: "new")) == palette.otherService)
    }

    /// One main colour for each service, as the design says.
    @Test func theCalmColoursAreThoseOfTheDesign() {
        let services = [ServiceID.claudeCode, .codex, .antigravity]
        #expect(services.map { palette.colors(for: $0).main.light } == [0xD97757, 0x7466F0, 0x2F86FF])
    }

    @Test func coloursFollowTheMac() {
        let color = LookColor(0xFFFFFF, dark: 0x000000)
        var environment = EnvironmentValues()
        environment.colorScheme = .light
        #expect(color.resolve(in: environment).resolve(in: environment).red == 1)
        environment.colorScheme = .dark
        #expect(color.resolve(in: environment).resolve(in: environment).red == 0)
    }

    // MARK: Cars

    /// Which pixels the car covers, without its colours.
    private func silhouette(_ service: ServiceID) throws -> [Bool] {
        let renderer = ImageRenderer(content: CarView(service: service))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let (width, height) = (image.width, image.height)
        var alpha = [UInt8](repeating: 0, count: width * height)
        try alpha.withUnsafeMutableBytes { buffer in
            let context = try #require(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return alpha.map { $0 > 127 }
    }

    @Test func carsDifferInShapeAlone() throws {
        let shapes = try Self.services.map(silhouette)
        for (index, a) in shapes.enumerated() {
            for b in shapes[(index + 1)...] {
                let either = zip(a, b).count { $0 || $1 }
                let onlyOne = zip(a, b).count { $0 != $1 }
                #expect(either > 0)
                #expect(Double(onlyOne) / Double(either) > 0.1)
            }
        }
    }

    // MARK: Pictures for review

    /// Every car.
    @Test(arguments: [ColorScheme.light, .dark])
    func drawsTheCalmLook(scheme: ColorScheme) throws {
        let look = Look.calm
        let sheet = VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.services, id: \.self) { service in
                HStack(spacing: 7) {
                    Text(service.rawValue).font(look.type.strong).foregroundStyle(look.palette.text)
                    Text("52%").font(look.type.body).foregroundStyle(look.palette.secondaryText)
                    Text("18%").font(look.type.strong).foregroundStyle(look.palette.lowFuelText)
                    Spacer()
                    CarView(service: service)
                }
                .padding(.horizontal, look.sizes.cardPadding)
                .frame(width: look.sizes.panelWidth, height: look.sizes.laneHeight)
            }
        }
        .background(look.palette.card)
        .environment(\.colorScheme, scheme)

        try savePicture(of: sheet, named: scheme == .dark ? "calm-dark" : "calm-light")
    }
}

/// Contrast as defined by WCAG 2, from 1 to 21.
func contrast(_ a: UInt32, _ b: UInt32) -> Double {
    func luminance(_ rgb: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let value = Double(rgb >> shift & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
    let (x, y) = (luminance(a), luminance(b))
    return (max(x, y) + 0.05) / (min(x, y) + 0.05)
}
