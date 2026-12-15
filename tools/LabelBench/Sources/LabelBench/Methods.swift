import Foundation

/// The methods competing with the current layout, by name.
enum Methods {
  static func make(_ name: String) -> LayoutMethod? {
    switch name {
    case "M1": return Solver(.greedy, name: name)
    case "M3": return Solver(.repair, name: name)
    case "M4": return Solver2(name: name)
    case "M5": return Solver2(name: name, engine: .local)
    case "M7":
      let m = Solver2(name: name)
      m.farOnlyFocus = false
      m.movePenalty = Double(ProcessInfo.processInfo.environment["M7_MOVE"] ?? "") ?? 0.3
      return m
    case "M8":
      let m = Solver2(name: name)
      m.movePenalty = Double(ProcessInfo.processInfo.environment["M7_MOVE"] ?? "") ?? 0.3
      m.useRows = true
      return m
    case "M9":
      let m = Solver2(name: name)
      m.movePenalty = Double(ProcessInfo.processInfo.environment["M7_MOVE"] ?? "") ?? 0.3
      m.useRows = true
      m.bringsNear = true
      return m
    case "M10":
      let m = Solver2(name: name)
      m.movePenalty = Double(ProcessInfo.processInfo.environment["M7_MOVE"] ?? "") ?? 0.3
      m.useRows = true
      m.bringsNear = true
      m.nearZoned = true
      return m
    case "M6":
      let m = Solver2(name: name, engine: .local)
      m.global = true
      return m
    default: return nil
    }
  }
}
