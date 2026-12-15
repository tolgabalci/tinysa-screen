// swift-tools-version: 5.10
import PackageDescription

// The label bench: lays out real recordings' labels with each method and scores them (research for 1.9). Its own
// package, so the app's package and its tests are untouched; it takes TinySAKit from the app's package by path.
let package = Package(
  name: "LabelBench",
  platforms: [.macOS(.v13)],
  dependencies: [.package(name: "TinySAScreen", path: "../..")],
  targets: [
    .executableTarget(
      name: "LabelBench", dependencies: [.product(name: "TinySAKit", package: "TinySAScreen")])
  ]
)
