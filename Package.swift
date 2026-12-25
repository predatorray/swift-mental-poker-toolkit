// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "swift-mental-poker-toolkit",
    platforms: [.iOS(.v17), .macCatalyst(.v17), .macOS(.v14)],
    products: [
        .library(name: "MentalPokerToolkit", targets: ["MentalPokerToolkit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/attaswift/BigInt.git", from: "6.0.1"),
    ],
    targets: [
        .target(name: "MentalPokerToolkit", dependencies: [.product(name: "BigInt", package: "BigInt")]),
        .testTarget(name: "MentalPokerToolkitTests", dependencies: ["MentalPokerToolkit"]),
    ]
)
