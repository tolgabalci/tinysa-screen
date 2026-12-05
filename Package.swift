// swift-tools-version: 5.10
import PackageDescription

let package = Package(
  name: "TinySAScreen",
  platforms: [.macOS(.v13)],
  products: [
    .executable(name: "tinysa-screen", targets: ["TinySAScreen"]),
    .library(name: "TinySAKit", targets: ["TinySAKit"]),
  ],
  targets: [
    // The tinySA side: finding it on USB, its console, its screen formats, and working alongside other programs.
    .target(name: "TinySAKit"),
    // The Mac app and its command line: the window, its menus and editor, the clicks sent to the analyzer as taps,
    // `tinysa-screen`'s commands and its MCP server.
    .executableTarget(name: "TinySAScreen", dependencies: ["TinySAKit"]),
    .testTarget(name: "TinySAKitTests", dependencies: ["TinySAKit"], resources: [.copy("Fixtures")]),
    // The app's own logic, with no window on the screen: the command line's parsing, the MCP server's tools and
    // limits, the editor's layout and choices, the title bar's fit and look, shortcuts, the pointer area, and
    // pictures of windows drawn without showing them.
    .testTarget(name: "TinySAScreenTests", dependencies: ["TinySAScreen", "TinySAKit"]),
  ]
)
