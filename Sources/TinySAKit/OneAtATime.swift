import Foundation

/// Work done one at a time on a queue of its own: asked while it runs, it runs once more when it ends, with the latest
/// input given meanwhile, however many times it was asked. The panel's reads (several of the Mac's text recognitions
/// each) were started for every change, and while each took long, on a busy Mac, they piled up, several at once, the
/// app at 180 % with no window doing anything (1.8.0).
public final class OneAtATime<Input>: @unchecked Sendable {
  private let lock = NSLock()
  private var running = false
  private var waiting: Input?
  private let queue: DispatchQueue
  private let work: (Input) -> Void

  public init(_ label: String, qos: DispatchQoS = .utility, work: @escaping (Input) -> Void) {
    queue = DispatchQueue(label: label, qos: qos)
    self.work = work
  }

  /// `input` worked on now, or once the work under way ends (the latest input asked for meanwhile, the rest dropped).
  public func run(_ input: Input) {
    let start = lock.locked { () -> Bool in
      guard !running else {
        waiting = input
        return false
      }
      running = true
      return true
    }
    guard start else { return }
    queue.async { [self] in
      var next: Input? = input
      while let input = next {
        work(input)
        next = lock.locked { () -> Input? in
          defer { waiting = nil }
          if waiting == nil { running = false }
          return waiting
        }
      }
    }
  }

  /// Whether work is under way or waiting.
  public var busy: Bool { lock.locked { running } }
}
