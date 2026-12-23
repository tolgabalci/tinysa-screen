// swift-tools-version: 5.10
import PackageDescription

/// The app's two editions, from the same code (`Edition`): the download, and with TINYSA_SCREEN_EDITION=store the one
/// for the Mac App Store (scripts/build-store.sh). The store edition is built without the files other programs work
/// with it through, and with STORE_EDITION set for what's left out inside a file. Build each in a folder of its own
/// (--scratch-path), or every change of edition builds everything again.
let store = Context.environment["TINYSA_SCREEN_EDITION"] == "store"
let edition: [SwiftSetting] = store ? [.define("STORE_EDITION")] : []

/// The files of each target that the store edition is built without.
func leftOut(_ files: [String]) -> [String] { store ? files.map { $0 + ".swift" } : [] }

let package = Package(
  name: "TinySAScreen",
  platforms: [.macOS(.v13)],
  products: [
    .executable(name: "tinysa-screen", targets: ["TinySAScreen"]),
    .library(name: "TinySAKit", targets: ["TinySAKit"]),
  ],
  targets: [
    // The tinySA side: finding it on USB, its console, its screen formats, and working alongside other programs.
    .target(
      name: "TinySAKit", exclude: leftOut(["ControlSocket", "Feeding", "OldPath", "PortUsers", "SessionInput"]),
      swiftSettings: edition),
    // The Mac app and its command line: the window, its menus and editor, the clicks sent to the analyzer as taps,
    // `tinysa-screen`'s commands and its MCP server.
    .executableTarget(
      name: "TinySAScreen", dependencies: ["TinySAKit"],
      exclude: leftOut(["CommandLineExtras", "CommandLineTool", "DebugHost", "Help", "MCPServer"]),
      swiftSettings: edition),
    .testTarget(
      name: "TinySAKitTests", dependencies: ["TinySAKit"],
      exclude: leftOut(["ControlTests", "IntegrationTests", "SessionsTests"]),
      resources: [.copy("Fixtures")], swiftSettings: edition),
    // The app's own logic, with no window on the screen: the command line's parsing, the MCP server's tools and
    // limits, the editor's layout and choices, the title bar's fit and look, shortcuts, the pointer area, and
    // pictures of windows drawn without showing them.
    .testTarget(
      name: "TinySAScreenTests", dependencies: ["TinySAScreen", "TinySAKit"],
      exclude: leftOut(["CloseTextTests", "CommandLineTests", "MCPServerTests"]),
      swiftSettings: edition),
  ]
)
