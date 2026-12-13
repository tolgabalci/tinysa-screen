import Foundation
import TinySAKit

/// The tinySA's input as Settings shows it: the external gain it has (LEVEL › EXT GAIN, as the set-up last read it, nil
/// while not known), whether it can be set now (a tinySA on USB the app holds), and how to set it (`set`, the app's).
@MainActor
final class AnalyzerInput: ObservableObject {
  static let shared = AnalyzerInput()

  @Published var externalGain: Double?
  @Published var available = false
  /// Sets the tinySA's external gain, in dB: −20 for a 20 dB pad.
  var set: (Double) -> Void = { _ in }

  /// The pads Settings offers, in tenths of a dB (0: none).
  static let pads = [0, 30, 60, 100, 200, 300, 400]

  /// A pad's name as Settings shows it, from tenths of a dB of pad (a negative one is gain, an amplifier's): "None",
  /// "20 dB", "15.5 dB", "+20 dB gain".
  static func padName(_ tenths: Int) -> String {
    func decibels(_ tenths: Int) -> String {
      tenths % 10 == 0 ? "\(tenths / 10) dB" : String(format: "%.1f dB", Double(tenths) / 10)
    }
    if tenths == 0 { return "None" }
    return tenths > 0 ? decibels(tenths) : "+" + decibels(-tenths) + " gain"
  }

  /// The pad an external gain stands for, in tenths of a dB: 200 for −20 dB.
  static func padTenths(_ gain: Double) -> Int { Int((-gain * 10).rounded()) }
}
