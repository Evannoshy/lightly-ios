// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LightlyCore",
    platforms: [.macOS(.v13)],
    products: [.library(name: "LightlyCore", targets: ["LightlyCore"])],
    targets: [
        .target(name: "LightlyCore", path: "Lightly", exclude: ["LightlyApp.swift", "LibraryStore.swift", "PhotoService.swift", "MediaViews.swift", "Info.plist", "PrivacyInfo.xcprivacy", "Assets.xcassets"], sources: ["Core.swift"]),
        .testTarget(name: "LightlyCoreTests", dependencies: ["LightlyCore"], path: "Tests")
    ]
)
