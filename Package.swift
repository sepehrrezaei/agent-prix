// swift-tools-version: 6.0
import PackageDescription

// Module names are neutral on purpose: the public app name lives only in
// Sources/RaceCore/AppIdentity.swift, so renaming the app never touches this file.
let package = Package(
    name: "Race",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "RaceApp", targets: ["RaceApp"]),
        .executable(name: "RaceHelper", targets: ["RaceHelper"]),
        .executable(name: "RaceStatus", targets: ["RaceStatus"]),
    ],
    targets: [
        // Types, rules and state. Must not import any screen code (see ModuleBoundaryTests).
        .target(name: "RaceCore"),
        // One folder per service. Turns what a service reports into core types.
        .target(name: "RaceConnectors", dependencies: ["RaceCore"]),
        // SwiftUI and AppKit. Reads core types only, never a connector.
        .target(name: "RaceScreens", dependencies: ["RaceCore"], resources: [.copy("Fonts")]),
        // The menu bar app: joins the three modules above.
        .executableTarget(name: "RaceApp", dependencies: ["RaceCore", "RaceConnectors", "RaceScreens"]),
        // The small command that hooks call. No screen code, so it starts fast.
        .executableTarget(name: "RaceHelper", dependencies: ["RaceCore", "RaceConnectors"]),
        // Prints every agent and limit, for people who work on the app.
        .executableTarget(name: "RaceStatus", dependencies: ["RaceCore", "RaceConnectors"]),
        .testTarget(name: "RaceCoreTests", dependencies: ["RaceCore"]),
        .testTarget(
            name: "RaceConnectorsTests", dependencies: ["RaceConnectors"],
            resources: [.copy("Recordings")]),
        // Runs the built helper, the way a hook does.
        .testTarget(name: "RaceHelperTests", dependencies: ["RaceHelper"]),
        .testTarget(name: "RaceScreensTests", dependencies: ["RaceScreens"]),
        // Uses the built app from outside. Only scripts/e2e.sh runs these.
        .testTarget(name: "EndToEndTests"),
    ]
)
