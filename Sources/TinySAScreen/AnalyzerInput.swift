import Foundation
import TinySAKit

/// The tinySA's input as Settings shows it: the external gain it has (LEVEL › EXT GAIN, as the set-up last read it, nil
/// while not known), whether it can be set now (a tinySA on USB the app holds), and how to set it (`set`, the app's).
@MainActor
final class AnalyzerInput: ObservableObject {
  static let shared = AnalyzerInput()

  @Published var externalGain: Double?
  @Published var available = false
  /// The analyzer as Settings › Device describes it, from what the app already knows (nothing asked for this): its
  /// model and firmware as it said when found, how it's connected, and its RBW, sweep time and attenuation as last read.
  @Published var model: String?
  @Published var firmware: String?
  @Published var connection = AnalyzerInput.notConnected
  @Published var rbw: Double?
  @Published var sweepTime: Double?
  @Published var attenuation: InputSetting?

  static let notConnected = "Not connected"

  /// How the analyzer is connected, as Settings › Device writes it: "USB, /dev/cu.usbmodem4001", "Pictures from"
  /// and the name of the program that sends them, or "Not connected".
  static func connectionText(port: String?, feeder: String?) -> String {
    if let port { return "USB, \(port)" }
    if let feeder { return "Pictures from \(feeder)" }
    return notConnected
  }

  /// A resolution bandwidth in hertz as Settings writes it: "300 kHz", "850 kHz", "200 Hz".
  static func rbwText(_ hertz: Double) -> String { Frequency.format(Int64(hertz.rounded())) }

  /// A sweep's time as Settings writes it, to the millisecond: "0.536 s", "12.3 s".
  static func sweepText(_ seconds: Double) -> String {
    String(format: "%g s", (seconds * 1000).rounded() / 1000)
  }

  /// The attenuation as Settings writes it: "Auto, 10 dB", "Auto, 0 dB", "20 dB" set by hand, "Off, LNA on".
  static func attenuationText(_ setting: InputSetting) -> String {
    if setting.lna { return "Off, LNA on" }
    let decibels = setting.attenuation.rounded() == setting.attenuation
      ? "\(Int(setting.attenuation)) dB" : String(format: "%.1f dB", setting.attenuation)
    return setting.auto ? "Auto, \(decibels)" : decibels
  }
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
