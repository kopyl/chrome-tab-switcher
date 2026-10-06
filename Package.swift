// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TabFinderChrome",
    platforms: [.macOS(.v12)],
    products: [
        .executable(name: "TabFinderChrome", targets: ["TabFinderChrome"]),
        .executable(name: "TabFinderChromeHost", targets: ["NativeHost"])
    ],
    dependencies: [.package(path: "Vendor/KeyboardShortcuts")],
    targets: [
        .target(name: "BridgeProtocol"),
        .executableTarget(name: "NativeHost", dependencies: ["BridgeProtocol"]),
        .executableTarget(name: "TabFinderChrome", dependencies: ["BridgeProtocol", "KeyboardShortcuts"]),
        .testTarget(name: "BridgeProtocolTests", dependencies: ["BridgeProtocol"], path: "tests/BridgeProtocolTests")
    ]
)
