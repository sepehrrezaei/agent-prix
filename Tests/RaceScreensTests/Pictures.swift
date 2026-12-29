import AppKit
import SwiftUI
import Testing
@testable import RaceScreens

/// Draws a view, and keeps the picture when `PICTURES` names a folder. The
/// automatic checks do that, so that a change can be looked at without a Mac.
@MainActor
func savePicture(of view: some View, named name: String) throws {
    let renderer = ImageRenderer(content: view.environment(\.isStill, true))
    renderer.scale = 2
    try save(NSBitmapImageRep(cgImage: #require(renderer.cgImage)), named: name)
}

/// The same from a window that nobody sees. For a view with a part that scrolls,
/// which `savePicture` leaves empty.
@MainActor
func saveWindowPicture(of view: some View, named name: String) async throws {
    let content = NSHostingView(rootView: view.environment(\.isStill, true))
    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: content.fittingSize), styleMask: .borderless, backing: .buffered,
        defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = content
    defer { window.close() }
    // The view looks at files first.
    try await Task.sleep(for: .milliseconds(300))
    content.layoutSubtreeIfNeeded()
    let picture = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
    content.cacheDisplay(in: content.bounds, to: picture)
    try save(picture, named: name)
}

private func save(_ picture: NSBitmapImageRep, named name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["PICTURES"] else { return }
    let png = try #require(picture.representation(using: .png, properties: [:]))
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try png.write(to: URL(filePath: folder).appending(path: "\(name).png"))
}
