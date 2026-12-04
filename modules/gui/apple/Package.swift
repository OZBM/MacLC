// swift-tools-version: 6.2
// MacLCUI: the SwiftUI interface shared by MacLC on macOS, iPadOS, iOS and
// visionOS. The macOS plugin compiles these same files into its own module
// (modules/gui/macosx/Makefile.am); the app project in MacLCApp/ imports
// this package. Same settings as the plugin's swiftc run.

import PackageDescription

let package = Package(
    name: "MacLCUI",
    platforms: [.macOS("27.2"), .iOS("27.2"), .visionOS("27.2")],
    products: [.library(name: "MacLCUI", targets: ["MacLCUI"])],
    targets: [
        .target(
            name: "MacLCUI",
            path: "MacLCUI",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("MemberImportVisibility"),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            ]
        ),
        .testTarget(name: "MacLCUITests", dependencies: ["MacLCUI"], path: "Tests"),
    ]
)
