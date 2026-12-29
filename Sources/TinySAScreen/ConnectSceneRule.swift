import Foundation
import TinySAKit

/// When the window shows the connect scene (`ConnectSceneView`): while no tinySA is found on USB, in the place of the
/// picture and of the note that says so, and never otherwise. Every other reason for no live picture keeps its note.
///
/// It comes once a search has found nothing and a moment has gone by, so an analyzer or a feeding program found right
/// after the start shows no scene first. An analyzer that goes away has today's note until the next search, a second
/// later, which often finds it again. The scene goes with the first picture, or with a note that says something else.
struct ConnectSceneRule {
  enum Shown: Equatable {
    /// The picture, and the session's note if it has one.
    case picture
    /// Neither the note nor the scene: the scene is about to come, or a picture came just before the session's word that
    /// it's live.
    case nothing
    case scene
  }

  /// How long nothing is found before the scene comes, as the app starts.
  static let wait: TimeInterval = 0.6

  /// Since when no tinySA is found, nil while that isn't what the session says.
  private var due: Date?
  /// A picture came since.
  private var pictured = false
  /// The analyzer had been there, and went.
  private var went = false
  /// A replay plays: its pictures are shown, and the note, as with any other.
  var replaying = false

  /// The session's note, nil while the picture is live.
  mutating func said(_ note: String?, at now: Date) {
    switch note {
    case Status.notFound:
      if due == nil || pictured { due = went ? now : now.addingTimeInterval(Self.wait) }
      went = false
    case Status.disconnected where due != nil && !pictured:
      return  // the scene is there already
    default:
      due = nil
      went = note == Status.disconnected
    }
    pictured = false
  }

  /// A new picture is shown: whether that changes what is.
  mutating func picture() -> Bool {
    guard due != nil, !pictured else { return false }
    pictured = true
    return true
  }

  func shown(at now: Date) -> Shown {
    guard let due, !replaying else { return .picture }
    return pictured || now < due ? .nothing : .scene
  }

  /// When to look again, if the time alone changes what's shown.
  func next(after now: Date) -> Date? {
    guard let due, !replaying, !pictured, now < due else { return nil }
    return due
  }

  /// What's said as a replay is over, by the session's note. With no tinySA nothing is live to go back to: a replay that
  /// came to its end says nothing, and one that was stopped only that.
  static func replayOver(caughtUp: Bool, note: String?) -> String? {
    guard note == Status.notFound || note == Status.disconnected else {
      return caughtUp ? "Live" : "Replay stopped. Back to live."
    }
    return caughtUp ? nil : "Replay stopped."
  }
}
