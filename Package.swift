// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "swift-mental-poker-toolkit",
    platforms: [.iOS(.v17), .macCatalyst(.v17), .macOS(.v14)],
    products: [
        .library(name: "MentalPokerToolkit", targets: ["MentalPokerToolkit"]),
        .library(name: "MentalPokerNetwork", targets: ["MentalPokerNetwork"]),
    ],
    dependencies: [
        .package(url: "https://github.com/attaswift/BigInt.git", from: "6.0.1"),
    ],
    targets: [
        .target(name: "MentalPokerToolkit", dependencies: [.product(name: "BigInt", package: "BigInt")]),
        .target(name: "MentalPokerNetwork"),
        .testTarget(name: "MentalPokerToolkitTests", dependencies: ["MentalPokerToolkit"]),
        .testTarget(name: "MentalPokerNetworkTests", dependencies: ["MentalPokerNetwork", "MentalPokerToolkit"]),
    ]
)

// Apple platforms have CryptoKit. Elsewhere swift-crypto offers the same API, which is enough to
// develop and test the package on Linux.
#if os(Linux)
package.dependencies.append(.package(url: "https://github.com/apple/swift-crypto.git", from: "4.0.0"))
for target in package.targets where target.name == "MentalPokerNetwork" {
    target.dependencies.append(.product(name: "Crypto", package: "swift-crypto"))
}
#endif
