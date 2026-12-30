// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Thanh",
    platforms: [.macOS("26.0")],
    targets: [
        // engine/build.sh makes libvietkey.a first.
        .systemLibrary(name: "VietKey"),
        // Settings, live state and messages: all that both processes share.
        .target(name: "ThanhModel"),
        .target(name: "ThanhCore", dependencies: ["VietKey", "ThanhModel"],
                swiftSettings: [.defaultIsolation(MainActor.self)],
                linkerSettings: [.unsafeFlags(["-L../engine/target/release"])]),
        .executableTarget(name: "Thanh", dependencies: ["ThanhCore"],
                          swiftSettings: [.defaultIsolation(MainActor.self)]),
        // Its own process: draws the windows, so that the core stays small.
        .executableTarget(name: "thanh-ui", dependencies: ["ThanhModel"], path: "Sources/ThanhUI",
                          swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "ThanhCoreTests", dependencies: ["ThanhCore"],
                    swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "ThanhUITests", dependencies: ["thanh-ui"],
                    swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
