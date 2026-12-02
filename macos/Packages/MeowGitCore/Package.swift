// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MeowGitCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "MeowGitCore", targets: ["MeowGitCore"])],
    dependencies: [
        .package(url: "https://github.com/ibrahimcetin/libgit2.git", exact: "1.9.2"),
    ],
    targets: [
        .target(name: "MeowGitCore", dependencies: [.product(name: "libgit2", package: "libgit2")]),
        .testTarget(name: "MeowGitCoreTests", dependencies: ["MeowGitCore"]),
    ],
    swiftLanguageModes: [.v5]
)
