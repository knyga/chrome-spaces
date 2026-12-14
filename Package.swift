// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "ChromeSpaces", platforms: [.macOS(.v13)], products: [
    .executable(name: "ChromeSpaces", targets: ["ChromeSpaces"])
], targets: [
    .target(name: "ChromeSpacesCore"),
    .executableTarget(name: "ProfileLauncher", dependencies: ["ChromeSpacesCore"]),
    .executableTarget(name: "CreateLaunchers", dependencies: ["ChromeSpacesCore"]),
    .executableTarget(name: "SyncLauncherIcons", dependencies: ["ChromeSpacesCore"]),
    .executableTarget(name: "ChromeSpaces", dependencies: ["ChromeSpacesCore"]),
    .executableTarget(name: "ChromeSpacesChecks", dependencies: ["ChromeSpacesCore"], path: "Tests/ChromeSpacesCoreTests")
])
