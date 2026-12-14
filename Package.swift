// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "TVCap",
  platforms: [.macOS("26.0")],
  targets: [
    .target(name: "SimBridge"),
    .executableTarget(name: "TVCap", dependencies: ["SimBridge"]),
    .testTarget(name: "TVCapTests", dependencies: ["TVCap"]),
  ],
  swiftLanguageModes: [.v5]
)
