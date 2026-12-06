// swift-tools-version:5.10
import PackageDescription

// Sparkle is linked from Vendor/Sparkle (fetched by scripts/fetch_sparkle.sh), not via SwiftPM,
// because SwiftPM's binary-artifact download hung on this machine.
import Foundation
let vendor = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Vendor/Sparkle").path

let package = Package(
    name: "AIBrowser",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "AIBrowser",
            path: "Sources/AIBrowser",
            swiftSettings: [.unsafeFlags(["-F", vendor])],
            linkerSettings: [
                .unsafeFlags(["-F", vendor, "-framework", "Sparkle",
                              "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
    ]
)
