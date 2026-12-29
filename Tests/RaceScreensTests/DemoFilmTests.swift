import AppKit
import ImageIO
import RaceCore
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import RaceScreens

/// Draws the moving picture of the README from the demo, so it shows no private
/// data and needs no permission to record the screen. `scripts/record-demo.sh`
/// keeps the files. Otherwise this draws only a few frames, to check that it works.
@MainActor
@Suite struct DemoFilmTests {
    private static let framesPerSecond = 20.0
    /// The demo repeats after a minute, which passes in this time. The cars and
    /// roads are then back where they started too.
    private static let seconds = 14.0
    private let folder = ProcessInfo.processInfo.environment["FILM"].map { URL(filePath: $0) }

    @Test(arguments: [ColorScheme.light, .dark])
    func filmsTheDemo(scheme: ColorScheme) throws {
        let count = folder == nil ? 5 : Int(Self.seconds * Self.framesPerSecond)
        // It ends now, because the panel compares its times with the clock.
        let start = Date() - 60
        let demo = DemoRace(.race, now: start)
        let renderer = ImageRenderer(content: AnyView(EmptyView()))
        renderer.scale = 2
        var frames: [Frame] = []
        for index in 0..<count {
            let part = Double(index) / Double(count)
            demo.advance(to: start + part * 60)
            renderer.content = AnyView(panel(demo, look: .calm, scheme: scheme)
                .environment(\.secondsDriven, Double(index) / Self.framesPerSecond))
            frames.append(try Frame(#require(renderer.cgImage)))
        }
        #expect(frames[0].pixels != frames[1].pixels)
        #expect(frames.allSatisfy { $0.width == frames[0].width && $0.height == frames[0].height })

        let film = try Film.gif(frames, secondsPerFrame: 1 / Self.framesPerSecond)
        // Played back, the last picture is whole again.
        let source = try #require(CGImageSourceCreateWithData(film as CFData, nil))
        #expect(CGImageSourceGetCount(source) == count)
        let played = try Frame(#require(CGImageSourceCreateImageAtIndex(source, count - 1, nil)))
        let last = try #require(frames.last)
        let different = zip(played.pixels, last.pixels).filter { Film.differ($0, $1, by: 40) }.count
        #expect(Double(different) / Double(last.pixels.count) < 0.01, "\(different) of \(last.pixels.count)")

        try keep(film, "race-\(scheme == .dark ? "dark" : "light").gif")
    }

    @Test func drawsTheColourfulLook() throws {
        let renderer = ImageRenderer(content: panel(DemoRace(.race), look: .colourful, scheme: .light))
        renderer.scale = 2
        let image = NSBitmapImageRep(cgImage: try #require(renderer.cgImage))
        try keep(#require(image.representation(using: .png, properties: [:])), "colourful.png")
    }

    private func panel(_ demo: DemoRace, look: LookChoice, scheme: ColorScheme) -> some View {
        let settings = SettingsStore(file: SavedFile(
            url: FileManager.default.temporaryDirectory.appending(path: "film-\(UUID().uuidString).json")))
        settings.settings.look = look
        return PanelView(engine: demo.engine, settings: settings)
            .environment(\.isStill, true)
            // The page of GitHub, because a GIF has no soft edges.
            .background(look == .colourful ? .clear : scheme == .dark
                ? Color(red: 13 / 255, green: 17 / 255, blue: 23 / 255) : .white)
            .environment(\.colorScheme, scheme)
    }

    private func keep(_ data: Data, _ name: String) throws {
        guard let folder else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appending(path: name))
    }
}

/// One picture of a film, as plain pixels.
private struct Frame {
    var width: Int
    var height: Int
    /// Red, green, blue and alpha in one number, from the lowest byte.
    var pixels: [UInt32]

    init(_ image: CGImage) throws {
        (width, height) = (image.width, image.height)
        pixels = [UInt32](repeating: 0, count: width * height)
        let size = CGRect(x: 0, y: 0, width: width, height: height)
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try #require(Self.context(bytes.baseAddress, size))
            context.draw(image, in: size)
        }
    }

    func image() throws -> CGImage {
        var copy = pixels
        return try copy.withUnsafeMutableBytes { bytes in
            try #require(Self.context(bytes.baseAddress, CGRect(x: 0, y: 0, width: width, height: height))?.makeImage())
        }
    }

    private static func context(_ data: UnsafeMutableRawPointer?, _ size: CGRect) -> CGContext? {
        CGContext(
            data: data, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: Int(size.width) * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }
}

@MainActor
private enum Film {
    /// Every picture after the first holds only what changed, which makes the
    /// file many times smaller.
    static func gif(_ frames: [Frame], secondsPerFrame: Double) throws -> Data {
        let data = NSMutableData()
        let file = try #require(CGImageDestinationCreateWithData(
            data, UTType.gif.identifier as CFString, frames.count, nil))
        CGImageDestinationSetProperties(
            file, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let time = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: secondsPerFrame]] as CFDictionary
        for (index, frame) in frames.enumerated() {
            var changed = frame
            if index > 0 {
                let before = frames[index - 1].pixels
                for place in changed.pixels.indices where changed.pixels[place] == before[place] {
                    changed.pixels[place] = 0
                }
            }
            CGImageDestinationAddImage(file, try changed.image(), time)
        }
        try #require(CGImageDestinationFinalize(file))
        return keepingEachPicture(data as Data)
    }

    static func differ(_ one: UInt32, _ other: UInt32, by limit: Int) -> Bool {
        for shift: UInt32 in [0, 8, 16] {
            let first = Int((one >> shift) & 255), second = Int((other >> shift) & 255)
            if abs(first - second) > limit { return true }
        }
        return false
    }

    /// Tells players to draw each picture over the one before. ImageIO has no
    /// setting for that. See the GIF89a standard, section 23.
    private static func keepingEachPicture(_ gif: Data) -> Data {
        var bytes = [UInt8](gif)
        func tableSize(_ flags: UInt8) -> Int {
            guard flags & 0x80 != 0 else { return 0 }
            return 3 << (Int(flags & 7) + 1)
        }
        func afterBlocks(_ start: Int) -> Int {
            var place = start
            while bytes[place] != 0 { place += Int(bytes[place]) + 1 }
            return place + 1
        }
        var place = 13 + tableSize(bytes[10])
        while place < bytes.count, bytes[place] != 0x3B {
            if bytes[place] == 0x21 {
                if bytes[place + 1] == 0xF9 { bytes[place + 3] = (bytes[place + 3] & 0b1110_0011) | 0b100 }
                place = afterBlocks(place + 2)
            } else {
                // A picture: its place, its colours, one byte, and then its data.
                place = afterBlocks(place + 10 + tableSize(bytes[place + 9]) + 1)
            }
        }
        return Data(bytes)
    }
}
