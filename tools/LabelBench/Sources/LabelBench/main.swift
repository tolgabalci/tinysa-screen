import Foundation

// The label bench: lays out the labels of real recordings' pictures with each method, as the window would picture after
// picture, and scores them on the same rules. Scenes come from `LabelSceneDumpTests` (no GIF read here).
//
//   label-bench [--methods M0,M3] [--fresh-every 30] [--check] [--no-near] [--only part-of-name] <scenes files or folder>

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
  guard let k = args.firstIndex(of: name), k + 1 < args.count else { return nil }
  let value = args[k + 1]
  args.removeSubrange(k...(k + 1))
  return value
}
func flag(_ name: String) -> Bool {
  guard let k = args.firstIndex(of: name) else { return false }
  args.remove(at: k)
  return true
}
let methodNames = (option("--methods") ?? "M0").split(separator: ",").map(String.init)
let freshEvery = option("--fresh-every").flatMap(Double.init)
let only = option("--only")
let check = flag("--check")
let noNear = flag("--no-near")
let detail = flag("--detail")
let selftest = flag("--selftest")
let jsonOut = option("--json")
let pictures = option("--pictures").map { URL(fileURLWithPath: $0) }
let pictureAt = (option("--at") ?? "").split(separator: ",").compactMap { Double($0) }

var files: [URL] = []
for path in args {
  var isDir: ObjCBool = false
  if FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
    files += names.filter { $0.hasSuffix(".scenes") }.sorted().map { URL(fileURLWithPath: path).appendingPathComponent($0) }
  } else {
    files.append(URL(fileURLWithPath: path))
  }
}
if let only { files = files.filter { $0.lastPathComponent.contains(only) } }

func method(_ name: String) -> LayoutMethod {
  switch name {
  case "M0": return Current()
  default:
    if let made = Methods.make(name) { return made }
    fatalError("no method \(name)")
  }
}

if selftest {
  var ok = true
  for file in files { ok = SelfTest.run(try Recording.read(file)) && ok }
  exit(ok ? 0 : 1)
}
let player = Player(freshEvery: freshEvery, check: check, near: !noNear, pictures: pictures, pictureAt: pictureAt)
// By count and hold, each method's total.
var totals: [String: Tally] = [:]
var keys: [String] = []
for file in files {
  let recording = try Recording.read(file)
  let parts = recording.name.components(separatedBy: "__")
  let group = parts.count >= 3 ? "\(parts[1]) peaks, \(parts[2])" : recording.name
  for name in methodNames {
    var tally = Tally()
    player.play(recording, with: method(name), into: &tally)
    if detail { print("\(name) \(recording.name): \(tally.line)") }
    if let jsonOut {
      var record = tally.json
      record["method"] = name
      record["file"] = recording.name
      let data = try JSONSerialization.data(withJSONObject: record)
      try data.write(to: URL(fileURLWithPath: jsonOut).appendingPathComponent("\(recording.name)__\(name).json"))
    }
    let key = "\(group) | \(name)"
    if totals[key] == nil { keys.append(key) }
    totals[key, default: Tally()].add(tally)
  }
}
for key in keys.sorted() {
  print("\(key): \(totals[key]!.line)")
}
print(Profile.line)
