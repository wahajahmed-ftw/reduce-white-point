// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WhitePoint",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "WhitePointApp", targets: ["WhitePointApp"]),
        .executable(name: "whitepoint", targets: ["whitepoint"]),
    ],
    targets: [
        // C shims for Apple's private accessibility and WindowServer functions, resolved with dlsym.
        .target(name: "CPrivateAPI"),
        .target(name: "WhitePointCore", dependencies: ["CPrivateAPI"]),
        .executableTarget(name: "WhitePointApp", dependencies: ["WhitePointCore"]),
        .executableTarget(name: "whitepoint", dependencies: ["WhitePointCore"]),
        .testTarget(name: "WhitePointCoreTests", dependencies: ["WhitePointCore"]),
    ]
)
