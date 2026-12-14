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
    XCTAssertEqual(leave.mac.count + leave.own.count, 46)
    XCTAssertEqual(enter.mac.count, 11)
    XCTAssertFalse(leave.mac.contains { $0.name == "Blow" }, "for entering only")
    XCTAssertFalse(leave.own.contains { $0.name == "Bloop Up" })
    XCTAssertFalse(enter.own.contains { $0.name == "Bloop Down" })
    XCTAssertEqual(enter.own.prefix(3).map(\.name), ["Sonar Multipath", "Sonar Deep Water", "Sonar Short Pulse"])
    XCTAssertEqual(leave.own.first?.name, "Sonar Return")
    XCTAssertFalse(enter.own.contains { $0.name == "Sonar Return" }, "for leaving only")
    XCTAssertEqual(list.sounds.filter { $0.sonar == .ping }.map(\.name), ["Sonar Multipath", "Sonar Deep Water", "Sonar Short Pulse"])
    XCTAssertEqual(list.sounds.filter { $0.sonar == .return }.map(\.name), ["Sonar Return"])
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
    let sonar = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Sonar").path)
      .filter { $0.hasSuffix(".caf") }.map { "Sonar/" + $0 }
    let own = PeakSounds.list.sounds.filter { $0.system == nil }
    XCTAssertEqual(Set(files + sonar), Set(own.flatMap { $0.versions ?? [$0.file!] }), "every file listed, and there")
    XCTAssertEqual(own.count, 44)
    XCTAssertEqual(PeakSounds.files(of: "Sonar Multipath").count, 8)
    XCTAssertEqual(PeakSounds.files(of: "Sonar Return").count, 8)
    let readme = try String(contentsOf: folder.appendingPathComponent("README.md"), encoding: .utf8)
    for sound in own {
      XCTAssertEqual(sound.licence, "CC0 1.0", sound.name)
      XCTAssertNotNil(sound.author, sound.name)
      // Made for the app, or found: then where.
      XCTAssertTrue(
        sound.source == "Made for tinySA Screen" || (sound.url?.hasPrefix("https://") ?? false), sound.name)
      XCTAssertTrue(readme.contains("| \(sound.name)"), "\(sound.name) in the README")
      if let file = sound.file { XCTAssertEqual(file, sound.name + ".caf", "named as it shows") }
    }
    XCTAssertTrue(PeakSounds.list.sounds.filter { $0.system != nil }.allSatisfy { NSSound(named: $0.system!) != nil })
  }

  func testTheDefaults() {
    XCTAssertEqual(Preferences.defaultPeakEnterSound, "Sonar Multipath")
    XCTAssertEqual(Preferences.defaultPeakLeaveSound, "Sonar Return")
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
    XCTAssertEqual(Preferences.peakLeaveSound, "Sonar Return")
  }

  /// High at the player's full volume, Medium about 8 dB under it and Low about 16, the Mac's own volume over all.
  func testTheVolume() throws {
    XCTAssertEqual(PeakSoundVolume.high.level, 1)
    XCTAssertEqual(20 * log10(Double(PeakSoundVolume.medium.level)), -8, accuracy: 0.1)
    XCTAssertEqual(20 * log10(Double(PeakSoundVolume.low.level)), -16, accuracy: 0.1)
    XCTAssertNil(PeakSounds.queued(""), "None")
  }

  /// Every sound listed reads, the Mac's from their files, each version with its length, and the sonar ping is sonar.
  func testEverySoundReads() {
    for sound in PeakSounds.list.sounds {
      let queued = PeakSounds.queued(sound.name)
      XCTAssertNotNil(queued, sound.name)
      XCTAssertTrue(queued?.durations.allSatisfy { $0 > 0.02 && $0 < 4 } ?? false, sound.name)
    }
    XCTAssertEqual(PeakSounds.queued("Sonar Multipath")?.sonar, .ping)
    XCTAssertNil(PeakSounds.queued("Whoosh Out")?.sonar)
  }

  /// With Peak sounds off nothing plays, and the Peaks menu's Peak Sounds says so.
  func testPeakSoundsOffPlaysNothing() {
    let sounds = PeakSounds()
    var played: [String] = []
    var lit: [Int] = []
    sounds.play = { played.append($0.sound) }
    sounds.washes = { id, _ in lit.append(id) }
    Preferences.defaults.set("Pop", forKey: Preferences.Key.peakEnterSound)
    Preferences.defaults.set("Tink", forKey: Preferences.Key.peakLeaveSound)
    Preferences.peakSounds = false
    XCTAssertFalse(sounds.timesWashes)
    sounds.picture(entered: [1, 2], gone: [])
    XCTAssertTrue(played.isEmpty)
    XCTAssertEqual(lit, [1, 2], "every new label lights at once")
    Preferences.peakSounds = true
    XCTAssertTrue(sounds.timesWashes)
    lit = []
    sounds.picture(entered: [3, 4], gone: [])
    XCTAssertEqual(played, ["Pop"], "the first at once, the rest by the queue")
    XCTAssertEqual(lit, [3], "its label lights with it")
    sounds.stopWatching()
    let item = AppDelegate.soundItems()[1]
    XCTAssertEqual(item.title, "Peak Sounds")
    XCTAssertEqual(item.action, #selector(AppDelegate.togglePeakSounds(_:)))
    XCTAssertEqual(AppDelegate.soundItems()[2].action, #selector(AppDelegate.editPeakSounds(_:)))
  }

  /// A sonar ping's wash follows its version's loudness: 1 on the strike, 0 as it ends, as long as it plays at its
  /// rate.
  func testAPingsWashFollowsTheVersionHeard() throws {
    for url in PeakSounds.files(of: "Sonar Multipath") {
      let curve = try XCTUnwrap(PeakSounds.curve(url), url.lastPathComponent)
      let length = Double(try XCTUnwrap(PeakSounds.buffer(url)).frameLength) / 48_000
      XCTAssertEqual(Double(curve.count) * PeakSounds.curveStep, length, accuracy: PeakSounds.curveStep)
      XCTAssertEqual(curve.max(), 1)
      XCTAssertLessThan(curve.firstIndex(of: 1) ?? 99, 10, "fullest on the strike, in its first 0.2 s")
      XCTAssertLessThan(curve.last ?? 1, 0.05, "gone as it ends")
      let wash = PeakOverlay.gifWash.following(curve, step: PeakSounds.curveStep / 1.004)
      XCTAssertEqual(wash.total, Double(curve.count) * PeakSounds.curveStep / 1.004, accuracy: 1e-9)
      XCTAssertEqual(wash.amount(at: wash.total + 0.01), 0)
    }
  }

  /// Each label's wash starts with its sound, a ping's following it; labels past the queue's four waiting light at once.
  func testEachLabelLightsWithItsSoundAndOnesLeftOutAtOnce() {
    let sounds = PeakSounds()
    var played: [Int] = []
    var lit: [(Int, Bool)] = []
    sounds.play = { played.append($0.event.label) }
    sounds.washes = { id, shape in lit.append((id, shape?.curve != nil)) }
    Preferences.peakSounds = true
    Preferences.defaults.set("Sonar Multipath", forKey: Preferences.Key.peakEnterSound)
    sounds.picture(entered: [1, 2, 3, 4, 5, 6], gone: [])
    XCTAssertEqual(played, [1])
    XCTAssertEqual(lit.map(\.0), [5, 6, 1], "the two left out at once, then the first with its ping")
    XCTAssertEqual(lit.map(\.1), [false, false, true], "the usual wash, and the ping's own")
    XCTAssertEqual(sounds.waiting, 3)
    sounds.stopWatching()
  }

  /// A label that leaves the graph while its ping rings: the ping is cut at once, and gone for good, its ending is its
  /// leave, no return. One gone before its ping played: neither, its rows lit at once.
  func testAPingCutShortHasNoReturnAndALabelGoneBeforeItsPingHasNeither() {
    let sounds = PeakSounds()
    var played: [Int] = []
    var leftOut: [Int] = []
    sounds.play = { played.append($0.event.label) }
    sounds.leftOut = { leftOut.append($0) }
    Preferences.peakSounds = true
    Preferences.defaults.set("Sonar Multipath", forKey: Preferences.Key.peakEnterSound)
    Preferences.defaults.set("Sonar Return", forKey: Preferences.Key.peakLeaveSound)
    sounds.picture(entered: [1, 2], gone: [])
    XCTAssertEqual(played, [1])
    let left = NewLabels.Gone(id: 1, column: 100, time: nil, at: Date())
    sounds.picture(entered: [], left: [left], gone: [])
    XCTAssertEqual(sounds.waiting, 1, "label 2's ping")
    sounds.picture(entered: [], gone: [left])
    XCTAssertEqual(sounds.waiting, 1, "no return for label 1")
    sounds.picture(entered: [], gone: [NewLabels.Gone(id: 2, column: 200, time: nil, at: Date())])
    XCTAssertEqual(sounds.waiting, 0, "neither for label 2")
    XCTAssertEqual(leftOut, [2])
    XCTAssertEqual(played, [1])
    sounds.stopWatching()
  }

  /// A ping's ending (Quick fade): its own sound from where it was cut, fading to nothing in 0.22 s.
  func testAQuickFadeEnding() throws {
    let buffer = try XCTUnwrap(PeakSounds.buffer(try XCTUnwrap(PeakSounds.files(of: "Sonar Multipath").first)))
    let at = 24_000
    let ending = try XCTUnwrap(PeakSounds.quickFade(buffer, from: at, over: PeakSounds.ending))
    XCTAssertEqual(Int(ending.frameLength), Int(0.22 * 48_000))
    let source = try XCTUnwrap(buffer.floatChannelData)
    let out = try XCTUnwrap(ending.floatChannelData)
    XCTAssertEqual(out[0][0], source[0][at], "no jump where it's cut")
    XCTAssertLessThan(abs(out[0][Int(ending.frameLength) - 1]), 1e-4, "faded to nothing")
  }
}
