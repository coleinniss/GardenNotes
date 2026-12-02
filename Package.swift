// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "CaptionNotesUI",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CaptionNotesUI", targets: ["CaptionNotesUI"])
    ],
    targets: [
        .target(name: "CaptionNotesUI", path: "Sources/CaptionNotesUI"),
        .testTarget(name: "CaptionNotesUITests", dependencies: ["CaptionNotesUI"], path: "Tests/CaptionNotesUITests")
    ]
)
