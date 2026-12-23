/// What the window's title bar says: the app's name (`Edition`) and version, from its Info.plist (the build writes the
/// repository's VERSION there), and under them the tagline, or while other programs record the screen, who they are.
/// Where the picture comes from is in `tinysa-screen status` and in a GIF's comment (`Status.source`).
public enum TitleBar {
  public static let tagline = "The big screen your tinySA deserves"

  /// "tinySA Screen v1.3.2", from the app's Info.plist (`Bundle.main.infoDictionary`); just the name when it has no
  /// version, as when run from source without a bundle.
  public static func title(_ info: [String: Any]?) -> String {
    let name = Edition.name
    guard let version = info?["CFBundleShortVersionString"] as? String, !version.isEmpty else { return name }
    return "\(name) v\(version)"
  }

  /// The title and subtitle short, for a title bar short of room: "tinySA Screen" over "v1.8.0", the version taking
  /// the tagline's place. A subtitle that says what other programs do with the tinySA ("Recording for …") stays, as
  /// something to see. A title with no version is the name alone, over no tagline.
  public static func compact(title: String, subtitle: String) -> (title: String, subtitle: String) {
    var name = title
    var version = ""
    if let space = title.range(of: " v", options: .backwards), title[space.upperBound...].first?.isNumber == true {
      name = String(title[..<space.lowerBound])
      version = String(title[title.index(after: space.lowerBound)...])
    }
    return (name, subtitle == tagline ? version : subtitle)
  }

  /// The tagline, or "Recording for …" while other programs record the screen.
  public static func subtitle(recordingFor names: [String]) -> String {
    names.isEmpty ? tagline : "Recording for \(names.joined(separator: ", "))"
  }

  /// With programs' sessions too: the one holding the analyzer and what for, the others using it, the person keeping
  /// it to themselves; then recordings for programs; else the tagline.
  public static func subtitle(
    recordingFor names: [String], using sessions: [Sessions.Entry], keptByPerson: Bool,
    waiting: [Sessions.Waiter] = []
  ) -> String {
    #if STORE_EDITION
      return tagline  // no program uses the tinySA through it (`Edition`)
    #else
      var parts: [String] = []
      if let holder = sessions.first(where: { $0.holds && !$0.ended }) {
        parts.append("\(holder.name) is using the tinySA" + (holder.purpose.map { ": \($0)" } ?? ""))
        if holder.quiet { parts.append("Live screen off") }
      } else if !sessions.isEmpty {
        let named = sessions.map { $0.name + ($0.purpose.map { " (\($0))" } ?? "") }
        parts.append("\(named.joined(separator: ", ")) using the tinySA")
      }
      // Programs waiting their turn, each named once, and what for: the person first.
      var waiters: [String] = []
      for waiter in waiting where !waiter.why.isHolder && !waiters.contains(waiter.name) { waiters.append(waiter.name) }
      if !waiters.isEmpty {
        let who = waiters.joined(separator: ", ")
        parts.append(
          keptByPerson
            ? "\(who) waiting for you" : "\(who) waiting for your recording")
      } else if keptByPerson {
        parts.append("Keep the tinySA to Myself is on")
      }
      // Programs waiting for another's hold.
      var queued: [String] = []
      for waiter in waiting where waiter.why.isHolder && !queued.contains(waiter.name) { queued.append(waiter.name) }
      if !queued.isEmpty { parts.append("\(queued.joined(separator: ", ")) waiting their turn") }
      if !names.isEmpty { parts.append("Recording for \(names.joined(separator: ", "))") }
      return parts.isEmpty ? tagline : parts.joined(separator: " · ")
    #endif
  }
}
