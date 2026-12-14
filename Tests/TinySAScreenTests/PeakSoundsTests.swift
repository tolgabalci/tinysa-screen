import AppKit
import XCTest

@testable import TinySAKit
@testable import TinySAScreen

/// The peaks' sounds as Settings offers them: each role's list from Resources/Sounds/sounds.json, every file there
/// listed and credited, the defaults, the volume, and nothing played with Peak sounds off. No sound is played.
@MainActor
final class PeakSoundsTests: XCTestCase {
  private var folder: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().appendingPathComponent("Resources/Sounds") }

  func testEachRoleOffersItsOwnSoundsTheMacsFirst() throws {
    let list = PeakSounds.list
    let enter = list.offered(for: .enter)
    let leave = list.offered(for: .leave)
    XCTAssertEqual(enter.mac.count + enter.own.count, 50)
    XCTAssertEqual(leave.mac.count + leave.own.count, 45)
    XCTAssertEqual(enter.mac.count, 11)
    XCTAssertFalse(leave.mac.contains { $0.name == "Blow" }, "for entering only")
    XCTAssertFalse(leave.own.contains { $0.name == "Bloop Up" })
    XCTAssertFalse(enter.own.contains { $0.name == "Bloop Down" })
    XCTAssertEqual(enter.own.prefix(3).map(\.name), ["Sonar Multipath", "Sonar Deep Water", "Sonar Short Pulse"])
    XCTAssertFalse(leave.own.contains { $0.name.hasPrefix("Sonar") }, "for entering only")
    // Settings' pop-ups: None, the Mac's, then the app's own, a separator between.
    for role in [PeakSoundList.Role.enter, .leave] {
      let choices = SettingsView.peakSounds(for: role)
      let (mac, own) = list.offered(for: role)
      XCTAssertEqual(choices.map { $0.value == nil ? "-" : $0.title }, ["None", "-"] + mac.map(\.name) + ["-"] + own.map(\.name))
      XCTAssertEqual(choices.first?.value, "")
    }
  }

  func testEveryFileIsListedAndCredited() throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".caf") }
    let own = PeakSounds.list.sounds.filter { $0.file != nil }
    XCTAssertEqual(Set(files), Set(own.compactMap(\.file)), "every file listed, every listed file there")
    XCTAssertEqual(own.count, 43)
    let readme = try String(contentsOf: folder.appendingPathComponent("README.md"), encoding: .utf8)
    for sound in own {
      XCTAssertEqual(sound.licence, "CC0 1.0", sound.name)
      XCTAssertNotNil(sound.author, sound.name)
      // Made for the app, or found: then where.
      XCTAssertTrue(
        sound.source == "Made for tinySA Screen" || (sound.url?.hasPrefix("https://") ?? false), sound.name)
      XCTAssertTrue(readme.contains("| \(sound.name) |"), "\(sound.name) in the README")
      XCTAssertEqual(sound.file, sound.name + ".caf", "named as it shows")
    }
    XCTAssertTrue(PeakSounds.list.sounds.filter { $0.system != nil }.allSatisfy { NSSound(named: $0.system!) != nil })
  }

  func testTheDefaults() {
    XCTAssertEqual(Preferences.defaultPeakEnterSound, "Sonar Multipath")
    XCTAssertEqual(Preferences.defaultPeakLeaveSound, "Whoosh Out")
    XCTAssertTrue(PeakSounds.list.offered(for: .enter).own.contains { $0.name == Preferences.defaultPeakEnterSound })
    XCTAssertTrue(PeakSounds.list.offered(for: .leave).own.contains { $0.name == Preferences.defaultPeakLeaveSound })
    let keys = [Preferences.Key.peakSounds, Preferences.Key.peakSoundVolume, Preferences.Key.peakEnterSound]
    for key in keys + [Preferences.Key.peakLeaveSound] {
      Preferences.defaults.removeObject(forKey: key)
    }
    Preferences.register()
    XCTAssertTrue(Preferences.peakSounds, "on")
    XCTAssertEqual(Preferences.peakSoundVolume, .medium)
    XCTAssertEqual(Preferences.peakEnterSound, "Sonar Multipath")
    XCTAssertEqual(Preferences.peakLeaveSound, "Whoosh Out")
  }

  /// High at the player's full volume, Medium about 8 dB under it and Low about 16, the Mac's own volume over all.
  func testTheVolume() throws {
    XCTAssertEqual(PeakSoundVolume.high.level, 1)
    XCTAssertEqual(20 * log10(Double(PeakSoundVolume.medium.level)), -8, accuracy: 0.1)
    XCTAssertEqual(20 * log10(Double(PeakSoundVolume.low.level)), -16, accuracy: 0.1)
    for volume in PeakSoundVolume.allCases {
      XCTAssertEqual(PeakSounds.sound(named: "Submarine", volume: volume)?.volume, volume.level)
      XCTAssertEqual(PeakSounds.sound(named: "Whoosh Out", volume: volume)?.volume, volume.level)
      XCTAssertEqual(PeakSounds.sound(named: "Sonar Multipath", volume: volume)?.volume, volume.level)
    }
    XCTAssertNil(PeakSounds.sound(named: ""), "None")
  }

  /// With Peak sounds off nothing plays, and the Peaks menu's Peak Sounds says so.
  func testPeakSoundsOffPlaysNothing() {
    let sounds = PeakSounds()
    var played: [String] = []
    sounds.play = { played.append($0.name ?? "a sound") }
    Preferences.defaults.set("Submarine", forKey: Preferences.Key.peakEnterSound)
    Preferences.peakSounds = false
    sounds.picture(entered: true, gone: 0)
    XCTAssertTrue(played.isEmpty)
    Preferences.peakSounds = true
    sounds.picture(entered: true, gone: 0)
    XCTAssertEqual(played.count, 1)
    let item = AppDelegate.soundItems()[1]
    XCTAssertEqual(item.title, "Peak Sounds")
    XCTAssertEqual(item.action, #selector(AppDelegate.togglePeakSounds(_:)))
    XCTAssertEqual(AppDelegate.soundItems()[2].action, #selector(AppDelegate.editPeakSounds(_:)))
  }
}
