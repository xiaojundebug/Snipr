// swift-tools-version:6.2
import PackageDescription

/// The app lives on the main thread; the few things that don't (frame streaming, stitching) say so.
let mainActorByDefault: [SwiftSetting] = [.defaultIsolation(MainActor.self)]

let package = Package(
    name: "Snipr",
    platforms: [.macOS(.v26)],
    targets: [
        /// The app's model and algorithms: annotations, geometry, stitching. No UI.
        .target(name: "SniprCore"),
        /// Everything on screen and every system service, built on SniprCore.
        .target(name: "SniprKit", dependencies: ["SniprCore"], swiftSettings: mainActorByDefault),
        .executableTarget(name: "Snipr", dependencies: ["SniprKit"], swiftSettings: mainActorByDefault),
        .testTarget(name: "SniprCoreTests", dependencies: ["SniprCore"]),
        .testTarget(name: "SniprKitTests", dependencies: ["SniprKit"]),
    ]
)
