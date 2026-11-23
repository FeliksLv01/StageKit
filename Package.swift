// swift-tools-version: 6.4
import CompilerPluginSupport
import PackageDescription

let package = Package(
    name: "PageComponentKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PageComponentKit", targets: ["PageComponentKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", .upToNextMajor(from: "604.0.0")),
    ],
    targets: [
        .macro(
            name: "PageComponentKitMacros",
            dependencies: [
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
            ]
        ),
        .target(name: "PageComponentKit", dependencies: ["PageComponentKitMacros"]),
        .testTarget(name: "PageComponentKitTests", dependencies: ["PageComponentKit"]),
    ],
    swiftLanguageModes: [.v6]
)
