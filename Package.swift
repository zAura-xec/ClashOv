// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "ClashOv", platforms: [.macOS(.v14)],
  dependencies: [.package(url: "https://github.com/jpsim/Yams.git", from: "6.0.0")],
  targets: [
    .executableTarget(name: "ClashOv", dependencies: ["Yams"]),
    .testTarget(name: "ClashOvTests", dependencies: ["ClashOv"]),
  ]
)
