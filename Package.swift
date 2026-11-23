// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "NBar", targets: ["NBar"])
    ],
    targets: [
        .executableTarget(
            name: "NBar",
            path: "Sources/NBar"
        )
    ],
    swiftLanguageModes: [.v5]
)
