import AVFoundation
import Accelerate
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
    XCTAssertEqual(leave.mac.count + leave.own.count, 50)
    XCTAssertEqual(enter.mac.count, 11)
    XCTAssertFalse(leave.mac.contains { $0.name == "Blow" }, "for entering only")
    XCTAssertFalse(leave.own.contains { $0.name == "Blip Up" })
    XCTAssertFalse(enter.own.contains { $0.name == "Blip Down" })
    XCTAssertEqual(enter.own.prefix(3).map(\.name), ["Sonar", "Sonar Deep Water", "Sonar Short Pulse"])
    XCTAssertEqual(leave.own.first?.name, "Sonar Return")
    XCTAssertFalse(enter.own.contains { $0.name == "Sonar Return" }, "for leaving only")
    XCTAssertEqual(list.sounds.filter { $0.sonar == .ping }.map(\.name), ["Sonar", "Sonar Deep Water", "Sonar Short Pulse"])
    XCTAssertEqual(
      list.sounds.filter { $0.sonar == .return }.map(\.name), ["Sonar Return", "Sonar Shallows", "Sonar Undertow", "Sonar Abyss", "Sonar Echo"])
    // Each pop-up: None, a separator, the sonar's (pings to enter, returns to leave), a separator, then the app's own
    // in groups under headers, and the Mac's last, by name; no mark.
    let groups = ["Bells and Chimes", "Glass", "Drops", "Tones", "Clicks and Taps", "Mac Sounds"]
    let sonar: [PeakSoundList.Role: [String]] = [
      .enter: ["Sonar", "Sonar Deep Water", "Sonar Short Pulse"],
      .leave: ["Sonar Return", "Sonar Shallows", "Sonar Undertow", "Sonar Abyss", "Sonar Echo"],
    ]
    for role in [PeakSoundList.Role.enter, .leave] {
      let choices = SettingsView.peakSounds(for: role)
      XCTAssertEqual(choices.first?.title, "None")
      XCTAssertEqual(choices.first?.value, "")
      XCTAssertTrue(choices[1].value == nil && choices[1].title.isEmpty, "\(role): a separator after None")
      let count = sonar[role]!.count
      XCTAssertEqual(choices[2..<(2 + count)].map(\.title), sonar[role], "\(role): the sonar's next")
      XCTAssertTrue(
        choices[2 + count].value == nil && choices[2 + count].title.isEmpty, "\(role): a separator after them")
      XCTAssertEqual(choices.filter(\.isHeader).map(\.title), groups)
      XCTAssertFalse(choices.contains { $0.title.contains("(Default)") }, "no mark")
      XCTAssertEqual(choices.filter { $0.title.contains("Sonar") }.count, count, "the sonar's once")
      let mac = choices.drop { $0.title != "Mac Sounds" }.dropFirst().compactMap(\.value)
      XCTAssertEqual(mac, list.offered(for: role).mac.map(\.name).sorted(), "the Mac's last, by name")
      let offered = list.sounds.filter { $0.roles.contains(role) }.map(\.name)
      XCTAssertEqual(Set(choices.compactMap(\.value).dropFirst()), Set(offered), "every other sound once")
      XCTAssertEqual(choices.compactMap(\.value).count, choices.compactMap(\.value).uniqued().count)
    }
    let bells = SettingsView.peakSounds(for: .enter).drop { $0.title != "Bells and Chimes" }.dropFirst()
      .prefix { $0.value != nil }.map(\.title)
    XCTAssertEqual(bells, ["Chimes", "Deep Bell", "Little Bells", "Crystal", "Twinkle"])
  }

  /// Each sonar sound has eight versions; a sonar type, as Settings chose it up to the two pop-ups, is a ping and the
  /// return made for it.
  func testEachSonarSoundHasItsVersions() {
    for name in PeakSounds.list.sonar(for: .enter) + PeakSounds.list.sonar(for: .leave) {
      XCTAssertEqual(PeakSounds.files(of: name).count, 8, name)
    }
    XCTAssertEqual(SonarType.allCases.map(\.ping), ["Sonar", "Sonar Deep Water", "Sonar Short Pulse"])
    XCTAssertEqual(SonarType.allCases.map(\.returnSound), ["Sonar Return", "Sonar Abyss", "Sonar Return"])
    XCTAssertFalse(PeakSounds.list.sounds.contains { $0.name.contains("Multipath") })
  }

  /// The settings of before the two pop-ups move across once: a sonar type becomes its ping and return, Other keeps
  /// its two sounds, and nothing chosen since is touched.
  func testTheSettingsOfBeforeMoveAcross() throws {
    let suite = "tinysa-screen-tests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    func moved(kind: String?, type: String?, enter: String?, leave: String?) -> (String?, String?) {
      for (key, value) in [
        (Preferences.Key.peakSoundKind, kind), (Preferences.Key.sonarType, type),
        (Preferences.Key.peakEnterSound, enter), (Preferences.Key.peakLeaveSound, leave),
      ] {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
      }
      Preferences.migrateSounds(in: defaults)
      XCTAssertNil(defaults.object(forKey: Preferences.Key.peakSoundKind))
      XCTAssertNil(defaults.object(forKey: Preferences.Key.sonarType))
      return (defaults.string(forKey: Preferences.Key.peakEnterSound), defaults.string(forKey: Preferences.Key.peakLeaveSound))
    }
    XCTAssertTrue(moved(kind: "sonar", type: "deepWater", enter: "Pop", leave: "Tink") == ("Sonar Deep Water", "Sonar Abyss"))
    XCTAssertTrue(moved(kind: nil, type: "shortPulse", enter: nil, leave: nil) == ("Sonar Short Pulse", "Sonar Return"))
    XCTAssertTrue(moved(kind: "sonar", type: nil, enter: nil, leave: nil) == ("Sonar", "Sonar Return"))
    XCTAssertTrue(moved(kind: "other", type: "deepWater", enter: "Pop", leave: "") == ("Pop", ""))
    XCTAssertTrue(moved(kind: nil, type: nil, enter: "Crystal", leave: "Sonar Echo") == ("Crystal", "Sonar Echo"), "chosen since")
    XCTAssertTrue(
      moved(kind: nil, type: nil, enter: "Sonar", leave: "Sonar Deep Water Return") == ("Sonar", "Sonar Abyss"),
      "its new name")
    // The one Volume: to the two sliders' steps, once.
    for (volume, enter, leave) in [("low", 7, 3), ("medium", 7, 3), ("high", 7, 3)] {
      defaults.set(volume, forKey: Preferences.Key.peakSoundVolume)
      Preferences.migrateSounds(in: defaults)
      XCTAssertEqual(defaults.integer(forKey: Preferences.Key.peakEnterVolume), enter, volume)
      XCTAssertEqual(defaults.integer(forKey: Preferences.Key.peakLeaveVolume), leave, volume)
      XCTAssertNil(defaults.object(forKey: Preferences.Key.peakSoundVolume))
    }
    defaults.set(3, forKey: Preferences.Key.peakEnterVolume)
    Preferences.migrateSounds(in: defaults)
    XCTAssertEqual(defaults.integer(forKey: Preferences.Key.peakEnterVolume), 3, "chosen since")
  }

  /// A Leave volume saved for a sonar return before the returns were evened, 20 dB louder, goes 4 steps down once,
  /// never under 1, to its key of now, so the return sounds as it did. One for another sound, an Enter volume, or one
  /// moved from the one Volume stays. One set since is never moved, and settings with none get nothing written.
  func testALeaveVolumeForAReturnGoesDownOnce() throws {
    func moved(
      leave step: Int?, sound: String?, enter: Int? = nil, volume: String? = nil, evened: Bool = false
    ) throws -> (Int, Int?) {
      let suite = "tinysa-screen-tests-\(UUID().uuidString)"
      let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      if let step { defaults.set(step, forKey: Preferences.Key.peakLeaveVolumeBefore) }
      if let sound { defaults.set(sound, forKey: Preferences.Key.peakLeaveSound) }
      if let enter { defaults.set(enter, forKey: Preferences.Key.peakEnterVolume) }
      if let volume { defaults.set(volume, forKey: Preferences.Key.peakSoundVolume) }
      if evened { defaults.set(true, forKey: Preferences.Key.peakSonarEvenedBefore) }
      Preferences.migrateSounds(in: defaults)
      Preferences.migrateSounds(in: defaults)  // once
      XCTAssertNil(defaults.object(forKey: Preferences.Key.peakLeaveVolumeBefore), "gone")
      XCTAssertNil(defaults.object(forKey: Preferences.Key.peakSonarEvenedBefore), "gone")
      let enterStep = defaults.object(forKey: Preferences.Key.peakEnterVolume).map { _ in
        defaults.integer(forKey: Preferences.Key.peakEnterVolume)
      }
      // What was saved, 0 for none: a default registered by another test for the whole process would read as set.
      let saved = defaults.persistentDomain(forName: suite)?[Preferences.Key.peakLeaveVolume] as? Int
      return (saved ?? 0, enterStep)
    }
    XCTAssertEqual(try moved(leave: 7, sound: nil, enter: 4).0, 3, "the default leave sound, a return")
    XCTAssertEqual(try moved(leave: 7, sound: nil, enter: 4).1, 4, "an Enter volume stays")
    XCTAssertEqual(try moved(leave: 9, sound: "Sonar Echo").0, 5)
    XCTAssertEqual(try moved(leave: 2, sound: "Sonar Abyss").0, 1, "never under 1")
    XCTAssertEqual(try moved(leave: 6, sound: "Sonar Deep Water Return").0, 2, "by its name then")
    XCTAssertEqual(try moved(leave: 7, sound: "Pop").0, 7, "another sound")
    XCTAssertEqual(try moved(leave: 6, sound: nil, evened: true).0, 6, "moved already by a trial build: as it is")
    XCTAssertEqual(try moved(leave: nil, sound: nil).0, 0, "none saved: the default")
    XCTAssertEqual(try moved(leave: nil, sound: nil, volume: "high").0, 3, "from the one Volume: its step of then")
    XCTAssertEqual(try moved(leave: nil, sound: nil, volume: "low").1, 7, "from the one Volume: its step of then")
    // With the defaults registered first, as at a second start: none of these, nothing written, Leave 1; set since,
    // never moved; a trial build's 7 for a return, 3.
    let suite = "tinysa-screen-tests-\(UUID().uuidString)"
    let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.register(defaults: [
      Preferences.Key.peakLeaveVolume: PeakSoundLevel.leave, Preferences.Key.peakLeaveSound: "Sonar Return",
    ])
    Preferences.migrateSounds(in: defaults)
    XCTAssertTrue((defaults.persistentDomain(forName: suite) ?? [:]).isEmpty, "nothing written")
    XCTAssertEqual(defaults.integer(forKey: Preferences.Key.peakLeaveVolume), 1, "the default, not moved")
    defaults.set(5, forKey: Preferences.Key.peakLeaveVolume)
    Preferences.migrateSounds(in: defaults)
    XCTAssertEqual(defaults.integer(forKey: Preferences.Key.peakLeaveVolume), 5, "set since")
    defaults.removeObject(forKey: Preferences.Key.peakLeaveVolume)
    defaults.set(7, forKey: Preferences.Key.peakLeaveVolumeBefore)
    Preferences.migrateSounds(in: defaults)
    Preferences.migrateSounds(in: defaults)
    XCTAssertEqual(defaults.integer(forKey: Preferences.Key.peakLeaveVolume), 3, "7 for a return, once")
    XCTAssertEqual(Array((defaults.persistentDomain(forName: suite) ?? [:]).keys), [Preferences.Key.peakLeaveVolume])
  }

  func testEveryFileIsListedAndCredited() throws {
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".caf") }
    let sonar = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Sonar").path)
      .filter { $0.hasSuffix(".caf") }.map { "Sonar/" + $0 }
    let own = PeakSounds.list.sounds.filter { $0.system == nil }
    XCTAssertEqual(Set(files + sonar), Set(own.flatMap { $0.versions ?? [$0.file!] }), "every file listed, and there")
    XCTAssertEqual(own.count, 48)
    XCTAssertTrue(own.allSatisfy { $0.sonar != nil || $0.group != nil }, "every sound of the app's own in a group")
    XCTAssertEqual(PeakSounds.files(of: "Sonar").count, 8)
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
    XCTAssertEqual(Preferences.defaultPeakEnterSound, "Sonar")
    XCTAssertEqual(Preferences.defaultPeakLeaveSound, "Sonar Return")
    let keys = [
      Preferences.Key.peakSounds, Preferences.Key.peakEnterVolume, Preferences.Key.peakLeaveVolume,
      Preferences.Key.peakEnterSound,
      Preferences.Key.peakLeaveSound,
    ]
    for key in keys { Preferences.defaults.removeObject(forKey: key) }
    Preferences.register()
    XCTAssertTrue(Preferences.peakSounds, "on")
    XCTAssertEqual(Preferences.enterVolume, 5)
    XCTAssertEqual(Preferences.leaveVolume, 1)
    XCTAssertEqual(Preferences.enterSound, "Sonar")
    XCTAssertEqual(Preferences.leaveSound, "Sonar Return")
    // Any two pair: a sonar ping with another leave sound, another enter sound with a sonar return.
    Preferences.defaults.set("Crystal", forKey: Preferences.Key.peakEnterSound)
    Preferences.defaults.set("Sonar Echo", forKey: Preferences.Key.peakLeaveSound)
    XCTAssertEqual(Preferences.enterSound, "Crystal")
    XCTAssertEqual(Preferences.leaveSound, "Sonar Echo")
    XCTAssertEqual(PeakSounds.queued("Sonar Echo")?.sonar, .return, "fades with its ring-down")
    for key in keys { Preferences.defaults.removeObject(forKey: key) }
  }

  /// At 10 a sound plays as its file is, and each step down is 5 dB quieter, whatever the sound: each keeps its own
  /// loudness, and none plays louder than its file. The defaults, Enter 5 and Leave 1, play a sonar ping at about
  /// -50 LUFS and a return 5 dB under it, the pings 15 dB under the returns at one step.
  func testTheVolume() throws {
    for step in PeakSoundLevel.steps {
      XCTAssertEqual(PeakSoundLevel.gain(step), -5 * Double(10 - step), accuracy: 1e-9)
      for name in ["Sonar", "Sonar Return", "Submarine", "Whoosh"] {
        for enter in [true, false] {
          let key = enter ? Preferences.Key.peakEnterVolume : Preferences.Key.peakLeaveVolume
          Preferences.defaults.set(step, forKey: key)
          let gain = PeakSounds.gain(of: name, enter: enter)
          XCTAssertEqual(gain, -5 * Double(10 - step), accuracy: 1e-9, "\(name) at \(step)")
          XCTAssertLessThanOrEqual(gain, 0, "never over its file")
        }
      }
    }
    for key in [Preferences.Key.peakEnterVolume, Preferences.Key.peakLeaveVolume] {
      Preferences.defaults.removeObject(forKey: key)
    }
    XCTAssertEqual(Preferences.enterVolume, 5)
    XCTAssertEqual(Preferences.leaveVolume, 1)
    let ping = Self.loudness(of: "Sonar") + PeakSounds.gain(of: "Sonar", enter: true)
    let back = Self.loudness(of: "Sonar Return") + PeakSounds.gain(of: "Sonar Return", enter: false)
    XCTAssertEqual(ping, -50, accuracy: 1, "Enter 5")
    XCTAssertEqual(back - ping, -5, accuracy: 1, "Leave 1")
  }

  /// Sound `name`'s loudness at its loudest moment, as it plays at 10: momentary LUFS (BS.1770, K-weighted, 400 ms
  /// windows every 100 ms), its versions' mean, as the sonar's gains were found.
  static func loudness(of name: String) -> Double {
    var tops: [Double] = []
    for url in PeakSounds.files(of: name) {
      guard let buffer = PeakSounds.buffer(url), let data = buffer.floatChannelData else { continue }
      let rate = buffer.format.sampleRate
      let frames = Int(buffer.frameLength)
      // The K-weighting's two stages, a high shelf and a high pass, for this rate: b0, b1, b2, a1, a2 each.
      var k = tan(Double.pi * 1681.974450955533 / rate)
      var q = 0.7071752369554196
      let vh = pow(10, 3.999843853973347 / 20)
      let vb = pow(vh, 0.4996667741545416)
      var a0 = 1 + k / q + k * k
      var sections = [
        (vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0, 2 * (k * k - 1) / a0,
        (1 - k / q + k * k) / a0,
      ]
      k = tan(Double.pi * 38.13547087602444 / rate)
      q = 0.5003270373238773
      a0 = 1 + k / q + k * k
      sections += [1, -2, 1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
      guard let setup = vDSP_biquad_CreateSetup(sections, 2) else { continue }
      defer { vDSP_biquad_DestroySetup(setup) }
      // The K-weighted power in each 100 ms, both channels summed: a window is four of them.
      let block = Int(0.1 * rate)
      var blocks = [Double](repeating: 0, count: frames / block)
      for c in 0..<Int(buffer.format.channelCount) {
        var delay = [Float](repeating: 0, count: 2 * 2 + 2)
        var out = [Float](repeating: 0, count: frames)
        vDSP_biquad(setup, &delay, data[c], 1, &out, 1, vDSP_Length(frames))
        out.withUnsafeBufferPointer { out in
          for k in blocks.indices {
            var squares: Float = 0
            vDSP_svesq(out.baseAddress! + k * block, 1, &squares, vDSP_Length(block))
            blocks[k] += Double(squares)
          }
        }
      }
      var most = -Double.infinity
      for k in 0..<max(blocks.count - 3, 0) {
        let mean = blocks[k..<k + 4].reduce(0, +) / Double(4 * block)
        most = max(most, -0.691 + 10 * log10(max(mean, 1e-12)))
      }
      tops.append(most)
    }
    return tops.isEmpty ? -.infinity : tops.reduce(0, +) / Double(tops.count)
  }

  /// Where sound `name`'s files peak, the loudest of its versions, in dBFS.
  static func peak(of name: String) -> Double {
    var most: Float = 0
    for url in PeakSounds.files(of: name) {
      guard let buffer = PeakSounds.buffer(url), let channels = buffer.floatChannelData else { continue }
      for channel in 0..<Int(buffer.format.channelCount) {
        for i in 0..<Int(buffer.frameLength) { most = max(most, abs(channels[channel][i])) }
      }
    }
    return 20 * log10(Double(most))
  }

  /// Every sound is evened, each at most -20 LUFS at its loudest moment and never over -1 dBTP, by a gain in its
  /// samples (sounds.json), and the sonar's among themselves, the returns at -10 LUFS over all their versions and
  /// the pings 15 dB under them (a trial); none goes over full scale. Whoosh, Soft Pop Out and Woodblock are files
  /// evened through a limiter, so theirs is 0.
  func testEverySoundIsEvened() {
    XCTAssertEqual(PeakSounds.list.sound(named: "Frog")?.gain ?? 0, 11.1, accuracy: 1e-9)
    XCTAssertEqual(PeakSounds.list.sound(named: "Two-Tone Up")?.gain ?? 0, -9.7, accuracy: 1e-9)
    XCTAssertEqual(PeakSounds.list.sound(named: "Hero")?.gain ?? 0, -2.0, accuracy: 1e-9)
    let sonar: [String: Double] = [
      "Sonar": -15.2, "Sonar Deep Water": -15.3, "Sonar Short Pulse": -12.7, "Sonar Return": 19.6,
      "Sonar Shallows": 19.8,
      "Sonar Undertow": 19.4, "Sonar Abyss": 19.7, "Sonar Echo": 20.0,
    ]
    for (name, gain) in sonar {
      XCTAssertEqual(PeakSounds.list.sound(named: name)?.gain ?? 0, gain, accuracy: 1e-9, name)
    }
    XCTAssertEqual(Set(PeakSounds.list.sounds.filter { $0.sonar != nil }.map(\.name)), Set(sonar.keys))
    XCTAssertEqual(PeakSounds.list.sounds.filter { $0.gain != nil }.count, 53, "all but those already even")
    // At one step, the pings within 1 LU of each other and 15 dB under the returns.
    let ping = Self.loudness(of: "Sonar")
    XCTAssertEqual(ping, -25, accuracy: 1)
    for name in sonar.keys {
      let under = PeakSounds.list.sound(named: name)?.sonar == .ping ? 0.0 : 15
      XCTAssertEqual(Self.loudness(of: name) - under, ping, accuracy: 1, name)
    }
    XCTAssertEqual(PeakSounds.list.sound(named: "Blow")?.gain ?? 0, -1.2, accuracy: 1e-9)
    for name in ["Whoosh", "Soft Pop Out", "Woodblock"] {
      XCTAssertNil(PeakSounds.list.sound(named: name)?.gain, "\(name): its file evened")
      XCTAssertEqual(Self.peak(of: name), -1.4, accuracy: 0.6, "\(name): the evened file, limited")
    }
    for sound in PeakSounds.list.sounds {
      XCTAssertLessThan(Self.peak(of: sound.name), 0, "\(sound.name): under full scale after its gain")
    }
    // Frog's gain in its samples: 11.1 dB over its file.
    let frog = PeakSounds.files(of: "Frog")[0]
    var most: Float = 0
    if let file = try? AVAudioFile(forReading: frog),
      let read = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
      (try? file.read(into: read)) != nil, let channels = read.floatChannelData
    {
      for c in 0..<Int(read.format.channelCount) {
        for i in 0..<Int(read.frameLength) { most = max(most, abs(channels[c][i])) }
      }
    }
    XCTAssertEqual(Self.peak(of: "Frog") - 20 * log10(Double(most)), 11.1, accuracy: 0.3)
  }

  /// Every sound listed reads, the Mac's from their files, each version with its length, and the sonar ping is sonar.
  func testEverySoundReads() {
    for sound in PeakSounds.list.sounds {
      let queued = PeakSounds.queued(sound.name)
      XCTAssertNotNil(queued, sound.name)
      XCTAssertTrue(queued?.durations.allSatisfy { $0 > 0.02 && $0 < 4 } ?? false, sound.name)
    }
    XCTAssertEqual(PeakSounds.queued("Sonar")?.sonar, .ping)
    XCTAssertNil(PeakSounds.queued("Whoosh")?.sonar)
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
    XCTAssertEqual(item.keyEquivalent, "s")
    XCTAssertEqual(item.keyEquivalentModifierMask, [.option], "⌥S")
    XCTAssertEqual(AppDelegate.soundItems()[2].action, #selector(AppDelegate.editPeakSounds(_:)))
  }

  /// A sonar sound's light keeps the standard shape, its timing the sound's: a ping's wash is full on its strike and
  /// only falls, held a fifth of the time, and lasts exactly as long as its version takes to ring down at its rate; a
  /// return's fade from full lasts as long as the return's.
  func testASonarLightIsTimedByItsSound() throws {
    for (name, enter) in [("Sonar", true), ("Sonar Return", false)] {
      let sound = try XCTUnwrap(PeakSounds.queued(name))
      for (version, finish) in sound.finishes.enumerated() {
        for rate in [0.996, 1, 1.004] {
          let light = PeakSounds.light(enter: enter, lasting: finish / rate)
          XCTAssertEqual(light.total, finish / rate, accuracy: 1e-9, "\(name) \(version + 1)")
          XCTAssertNil(light.curve, "never the loudness")
          let samples = stride(from: 0.0, through: light.total, by: 0.01).map(light.amount(at:))
          XCTAssertEqual(samples.first, 1, "full on the strike")
          XCTAssertEqual(samples, samples.sorted(by: >=), "\(name): no rise after the strike")
          XCTAssertEqual(light.amount(at: light.total), 0, "gone as it rings down")
          if enter { XCTAssertEqual(light.held / light.total, 0.2, accuracy: 1e-9, "held a fifth, as the standard wash") }
        }
      }
    }
    // A ping rung down at 2 s: held 0.4 s, faded 1.6 s.
    let two = PeakSounds.light(enter: true, lasting: 2)
    XCTAssertEqual(two.held, 0.4, accuracy: 1e-9)
    XCTAssertEqual(two.fade, 1.6, accuracy: 1e-9)
  }

  /// Each label's wash starts with its sound, a ping's following it; the others wait their turn, none skipped, and an
  /// enter sound of None lights them at once.
  func testEachLabelLightsWithItsSound() {
    let sounds = PeakSounds()
    var played: [Int] = []
    var lit: [(Int, Bool)] = []
    sounds.play = { played.append($0.event.label) }
    sounds.washes = { id, shape in lit.append((id, shape != nil)) }
    Preferences.peakSounds = true
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakEnterSound)  // the sonar's ping
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)  // and its return
    sounds.picture(entered: [1, 2, 3, 4, 5, 6], gone: [])
    XCTAssertEqual(played, [1])
    XCTAssertEqual(lit.map(\.0), [1], "the first with its ping")
    XCTAssertEqual(lit.map(\.1), [true], "timed by its ping")
    XCTAssertEqual(sounds.waiting, 5, "the rest wait their turn")
    sounds.stopWatching()
    Preferences.defaults.set("", forKey: Preferences.Key.peakEnterSound)
    sounds.picture(entered: [7, 8], gone: [])
    XCTAssertEqual(lit.map(\.0), [1, 7, 8])
    XCTAssertEqual(lit.suffix(2).map(\.1), [false, false], "at once, the usual way")
  }

  /// With leaving's sound off (`PeakSounds.leavesSound`), labels leaving play no sound, with Sonar or other sounds:
  /// those that go together fade out together at once, the standard way, nothing queued for them, and a ping still
  /// ringing as its label goes rings on.
  func testLabelsLeavingFadeTogetherAtOnceWithNoSound() {
    PeakSounds.leavesSound = false
    defer { PeakSounds.leavesSound = true }
    var played: [String] = []
    var faded: [(Int, LabelWash?)] = []
    Preferences.peakSounds = true
    for (kind, pair) in [("sonar", ("Sonar", "Sonar Return")), ("other", ("Pop", "Tink"))] {
      let sounds = PeakSounds()
      sounds.play = { played.append(($0.event.enter ? "+" : "-") + "\($0.event.label)") }
      sounds.fades = { faded.append(($0, $1)) }
      sounds.washes = { _, _ in }
      Preferences.defaults.set(pair.0, forKey: Preferences.Key.peakEnterSound)
      Preferences.defaults.set(pair.1, forKey: Preferences.Key.peakLeaveSound)
      XCTAssertFalse(sounds.timesFades, "\(kind): no fade waits for a sound")
      (played, faded) = ([], [])
      sounds.picture(entered: [1], gone: [])
      XCTAssertEqual(played, ["+1"])
      let three = [3, 4, 5].map { NewLabels.Gone(id: $0, column: 100 * $0, time: nil, at: Date()) }
      sounds.picture(entered: [], left: three)
      XCTAssertEqual(faded.map(\.0), [3, 4, 5], "\(kind): together, at once")
      XCTAssertTrue(faded.allSatisfy { $0.1 == nil }, "\(kind): the standard fade")
      XCTAssertEqual(sounds.waiting, 0, "\(kind): no leave sound queued")
      sounds.picture(entered: [], left: [NewLabels.Gone(id: 1, column: 100, time: nil, at: Date())])
      XCTAssertEqual(faded.last?.0, 1)
      XCTAssertNil(faded.last?.1, "its ping not cut short: no ending, the standard fade")
      XCTAssertEqual(played, ["+1"], "\(kind): no sound as labels leave")
      sounds.stopWatching()
    }
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakEnterSound)
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)
  }

  /// An enter sound and a leave sound play at once only when both are sonar, the return heard as the ping's echo. Any
  /// other two keep the sonar's spacing: the second starts once the first's loud part has passed (12 dB down for
  /// 50 ms, 0.15 s at the least), a group's leave sound after the enter sound playing, its labels as they are and
  /// those leaving meanwhile joining it, and the enter sounds waiting after a leave sound playing.
  func testOtherSoundsPlayOneAtATime() throws {
    var played: [(String, TimeInterval)] = []
    var faded: [Int] = []
    var lastVersion: Int?
    var fadedAt: TimeInterval = 0
    func sounding() -> PeakSounds {
      let sounds = PeakSounds()
      sounds.play = {
        lastVersion = $0.version
        played.append((($0.event.enter ? "+" : "-") + "\($0.event.label)", ProcessInfo.processInfo.systemUptime))
      }
      sounds.fades = { id, _ in
        faded.append(id)
        fadedAt = ProcessInfo.processInfo.systemUptime
      }
      sounds.washes = { _, _ in }
      return sounds
    }
    func gone(_ ids: [Int]) -> [NewLabels.Gone] {
      ids.map { NewLabels.Gone(id: $0, column: 50 * $0, time: nil, at: Date()) }
    }
    func pair(_ enter: String, _ leave: String) {
      Preferences.defaults.set(enter, forKey: Preferences.Key.peakEnterSound)
      Preferences.defaults.set(leave, forKey: Preferences.Key.peakLeaveSound)
    }
    Preferences.peakSounds = true
    // Each sound's loud part, as measured: Submarine's 12 dB down at 0.29 s, Whoosh's at 0.21.
    XCTAssertEqual(PeakSounds.strike(of: "Submarine"), 0.29, accuracy: 0.03)
    XCTAssertEqual(PeakSounds.strike(of: "Glass"), 0.26, accuracy: 0.03)
    XCTAssertEqual(PeakSounds.strike(of: "Whoosh"), 0.21, accuracy: 0.02, "its evened file")
    // A sonar ping's, its version's first fall of 12 dB, as a return would swell in: 0.21 to 0.54 s, not where its
    // rippling echo stays under (0.54 s for every version, the latest).
    let pings = (0..<8).map { PeakSounds.strike(of: "Sonar", version: $0) }
    XCTAssertEqual(pings, [0.26, 0.23, 0.38, 0.26, 0.32, 0.21, 0.34, 0.54], accuracy: 0.015)
    // Submarine and Whoosh in one sweep: the label fades at once, and Whoosh is loudest 0.75 s into its fade, about
    // 30% faded, after Submarine's loud part has passed.
    XCTAssertEqual(PeakSounds.soundInFade, 0.75)
    pair("Submarine", "Whoosh")
    XCTAssertFalse(PeakSounds.overlaps)
    var sounds = sounding()
    sounds.picture(entered: [1], left: gone([3]))
    XCTAssertEqual(played.map(\.0), ["+1"])
    XCTAssertEqual(faded, [3], "fading at once, with an enter playing")
    let started = try XCTUnwrap(played.first?.1)
    let whoosh = try XCTUnwrap(sounds.leaveSoundStartsAt)
    XCTAssertEqual(
      whoosh + PeakSounds.loudest(of: "Whoosh") - fadedAt, PeakSounds.soundInFade, accuracy: 0.05,
      "loudest 0.75 s into the fade")
    XCTAssertGreaterThanOrEqual(whoosh - started, PeakSounds.strike(of: "Submarine") - 0.01, "never with Submarine")
    // One leaving while Whoosh is to play or plays waits, as it is, then fades with a Whoosh of its own.
    sounds.picture(entered: [], left: gone([4]))
    XCTAssertEqual(sounds.leavesWaitingCount, 1)
    XCTAssertEqual(faded, [3])
    sounds.leaveSoundPlays()
    XCTAssertEqual(played.map(\.0), ["+1", "-3"])
    sounds.leaveFinishes()
    XCTAssertEqual(faded, [3, 4], "its own fade, as the first Whoosh ends")
    sounds.leaveSoundPlays()
    XCTAssertEqual(played.map(\.0), ["+1", "-3", "-4"], "and its own Whoosh")
    sounds.stopWatching()
    // An enter waits for a Whoosh to play, and for its loud part to pass.
    (played, faded) = ([], [])
    sounds = sounding()
    sounds.picture(entered: [], left: gone([5]))
    XCTAssertEqual(faded, [5], "fading at once")
    XCTAssertEqual(played.map(\.0), [], "its Whoosh 0.75 s into the fade")
    sounds.picture(entered: [6], gone: [])
    XCTAssertEqual(played.map(\.0), [], "the enter waits")
    sounds.leaveSoundPlays()
    XCTAssertEqual(played.map(\.0), ["-5"])
    XCTAssertEqual(sounds.waiting, 1)
    RunLoop.main.run(until: Date().addingTimeInterval(PeakSounds.strike(of: "Whoosh") + 0.15))
    XCTAssertEqual(played.map(\.0), ["-5", "+6"], "once Whoosh's loud part has passed")
    if played.count == 2 {
      XCTAssertGreaterThanOrEqual(played[1].1 - played[0].1, PeakSounds.strike(of: "Whoosh") - 0.02)
    }
    sounds.stopWatching()
    // A mixed pair, a sonar ping and Whoosh, or Pop and a sonar return: one at a time too.
    for (enter, leave) in [("Sonar", "Whoosh"), ("Pop", "Sonar Return")] {
      pair(enter, leave)
      XCTAssertFalse(PeakSounds.overlaps, "\(enter) with \(leave)")
      played = []
      sounds = sounding()
      sounds.picture(entered: [7], left: gone([8]))
      XCTAssertEqual(played.map(\.0), ["+7"], "\(enter) with \(leave): the leave waits")
      if enter == "Sonar", let at = played.first?.1, let version = lastVersion {
        // Whoosh 0.75 s into the fade, and no sooner than where a return would come.
        let into = PeakSounds.soundInFade - PeakSounds.loudest(of: "Whoosh")
        XCTAssertEqual(
          try XCTUnwrap(sounds.leaveSoundStartsAt) - at, max(into, PeakSounds.strike(of: "Sonar", version: version)),
          accuracy: 0.05)
        sounds.leaveSoundPlays()
      } else {
        sounds.leaveFinishes()  // a sonar return: once Pop's loud part has passed, the fade begins
        sounds.leaveSoundPlays()  // and the return comes into it
      }
      XCTAssertEqual(played.map(\.0), ["+7", "-8"])
      sounds.stopWatching()
    }
    // Sonar with sonar: at once, as before.
    pair("Sonar", "Sonar Return")
    XCTAssertTrue(PeakSounds.overlaps)
    played = []
    sounds = sounding()
    sounds.picture(entered: [9], left: gone([10]))
    XCTAssertEqual(played.map(\.0), ["+9"], "the return into its labels' fade")
    sounds.leaveSoundPlays()
    XCTAssertEqual(played.map(\.0), ["+9", "-10"], "the return with its ping, not held for it")
    sounds.picture(entered: [11], gone: [])
    XCTAssertEqual(sounds.waiting, 1, "the next ping by the queue's pace, not held for the return")
    sounds.stopWatching()
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakEnterSound)
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)
  }

  /// A volume slider plays its sound at a level held for a second, the button still down; moving on stops it and
  /// waits again; let go, it plays, but not again a level that has just played from a pause and still rings.
  func testAVolumeHeldASecondPlays() {
    let preview = VolumePreview()
    var clock: TimeInterval = 100
    var played: [Int] = []
    var stopped = 0
    var level = 5
    preview.now = { clock }
    preview.stop = { stopped += 1 }
    let play: () -> TimeInterval? = {
      played.append(level)
      return 1.5  // rings for 1.5 s
    }
    func move(_ to: Int) {
      level = to
      preview.moved(to: to, play: play)
    }
    XCTAssertEqual(VolumePreview.pause, 1)
    preview.began(at: 5)
    // Moves under a second apart: nothing till a pause.
    move(6)
    move(7)
    move(8)
    XCTAssertEqual(played, [])
    XCTAssertTrue(preview.waiting)
    preview.pauseEnds()
    XCTAssertEqual(played, [8], "held a second: plays once")
    XCTAssertFalse(preview.waiting)
    // Moved while it plays: it stops at once, and a pause plays the new level.
    clock += 0.5
    move(9)
    XCTAssertEqual(stopped, 1)
    XCTAssertEqual(played, [8])
    preview.pauseEnds()
    XCTAssertEqual(played, [8, 9])
    // Let go at the level just played, still ringing: not twice.
    clock += 0.5
    preview.released(at: 9, play: play)
    XCTAssertEqual(played, [8, 9])
    // Let go once it has rung out, or at a level not yet played: it plays.
    preview.began(at: 9)
    move(3)
    preview.released(at: 3, play: play)
    XCTAssertEqual(played, [8, 9, 3], "let go before the pause: at once")
    XCTAssertFalse(preview.waiting, "and nothing more")
    preview.began(at: 3)
    move(4)
    preview.pauseEnds()
    clock += 2
    preview.released(at: 4, play: play)
    XCTAssertEqual(played, [8, 9, 3, 4, 4], "rung out: plays again")
  }

  /// The second's wait runs while the slider has the mouse: the run loop is in its event-tracking mode then, and a
  /// timer of the default mode waited for the button to come up.
  func testAVolumeHeldPlaysWhileTheMouseIsDown() {
    let preview = VolumePreview()
    var played = 0
    preview.began(at: 5)
    preview.moved(to: 4) {
      played += 1
      return nil
    }
    let end = Date().addingTimeInterval(VolumePreview.pause + 0.3)
    while played == 0, Date() < end { RunLoop.main.run(mode: .eventTracking, before: end) }
    XCTAssertEqual(played, 1, "played during the drag")
  }

  /// With a leave sound that isn't the sonar's, a label leaving fades from full over a constant 2 s as its sound
  /// starts, however long the sound; a new label's light runs its usual course.
  func testAnotherLeaveSoundFadesInTwoSeconds() {
    var faded: [(Int, LabelWash?)] = []
    var lit: [(Int, LabelWash?)] = []
    func sounding() -> PeakSounds {
      let sounds = PeakSounds()
      sounds.play = { _ in }
      sounds.fades = { faded.append(($0, $1)) }
      sounds.washes = { lit.append(($0, $1)) }
      return sounds
    }
    Preferences.peakSounds = true
    for leave in ["Tink", "Whoosh", "Submarine"] {
      Preferences.defaults.set(leave, forKey: Preferences.Key.peakLeaveSound)
      faded = []
      let sounds = sounding()
      sounds.picture(entered: [], left: [NewLabels.Gone(id: 3, column: 300, time: nil, at: Date())])
      XCTAssertEqual(faded.map(\.0), [3], leave)
      XCTAssertEqual(faded.first?.1?.total ?? 0, 2, accuracy: 1e-9, "\(leave): 2 s, whatever its length")
      XCTAssertEqual(faded.first?.1?.amount(at: 0), 1, "from full")
      sounds.stopWatching()
    }
    Preferences.defaults.set("Pop", forKey: Preferences.Key.peakEnterSound)
    let sounds = sounding()
    sounds.picture(entered: [4], gone: [])
    XCTAssertEqual(lit.map(\.0), [4])
    XCTAssertNil(lit.first?.1, "the usual wash")
    sounds.stopWatching()
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakEnterSound)
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)
  }

  /// A label that leaves the graph while its ping rings: the ping rings on, and the label leaves with its own leave
  /// sound at once. One that leaves still waiting for its ping: no sound, and it fades at once.
  func testAPingRingsOnAndALabelLeavingBeforeItsPing() {
    let sounds = PeakSounds()
    var played: [String] = []
    var leftOut: [Int] = []
    var faded: [(Int, Bool)] = []
    sounds.play = { played.append(($0.event.enter ? "+" : "-") + "\($0.event.label)") }
    sounds.leftOut = { leftOut.append($0) }
    sounds.fades = { faded.append(($0, $1 != nil)) }
    Preferences.peakSounds = true
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakEnterSound)  // the sonar's ping
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)  // and its return
    sounds.picture(entered: [1, 2], gone: [])
    XCTAssertEqual(played, ["+1"])
    sounds.picture(entered: [], left: [NewLabels.Gone(id: 1, column: 100, time: nil, at: Date())])
    sounds.leaveSoundPlays()
    XCTAssertEqual(played, ["+1", "-1"], "its return into its fade, the ping not cut")
    XCTAssertEqual(faded.map(\.0), [1])
    XCTAssertEqual(faded.map(\.1), [true], "with its return")
    XCTAssertEqual(sounds.waiting, 1, "label 2's ping")
    sounds.picture(entered: [], left: [NewLabels.Gone(id: 2, column: 200, time: nil, at: Date())])
    XCTAssertEqual(sounds.waiting, 0, "no sound for label 2")
    XCTAssertEqual(leftOut, [2])
    XCTAssertEqual(faded.map(\.0), [1, 2])
    XCTAssertEqual(faded.last?.1, false, "at once, the standard way")
    XCTAssertEqual(played, ["+1", "-1"])
    sounds.stopWatching()
  }

  /// Labels gone together leave with one leave sound, at once, beside the pings, each fading with it. One gone while
  /// it plays waits, shown as it was, till it has finished, then leaves with the next group's one sound; with no
  /// leave sound, or Peak sounds off, they fade at once.
  func testLabelsGoneTogetherLeaveWithOneSoundAndTheNextWaitForIt() {
    let sounds = PeakSounds()
    var played: [String] = []
    var faded: [(Int, LabelWash?)] = []
    sounds.play = { played.append(($0.event.enter ? "+" : "-") + "\($0.event.label)") }
    sounds.fades = { faded.append(($0, $1)) }
    sounds.washes = { _, _ in }
    Preferences.peakSounds = true
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakEnterSound)  // the sonar's ping
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)  // and its return
    XCTAssertTrue(sounds.timesFades)
    func gone(_ ids: [Int]) -> [NewLabels.Gone] { ids.map { NewLabels.Gone(id: $0, column: 50 * $0, time: nil, at: Date()) } }
    sounds.picture(entered: [1], left: gone([3, 4, 5]))
    sounds.leaveSoundPlays()
    XCTAssertEqual(played, ["+1", "-3"], "one return for the three, into their fade, the ping not waited for")
    XCTAssertEqual(faded.map(\.0), [3, 4, 5], "together")
    let shapes = faded.compactMap(\.1)
    XCTAssertEqual(shapes.count, 3)
    XCTAssertTrue(shapes.allSatisfy { $0 == shapes[0] }, "the one fade, the return's")
    XCTAssertEqual(sounds.waiting, 0, "no leave queued")
    // Gone while the return plays: shown as they were, till it has rung down.
    sounds.picture(entered: [], left: gone([6]))
    sounds.picture(entered: [], left: gone([7]))
    XCTAssertEqual(played, ["+1", "-3"])
    XCTAssertEqual(faded.count, 3, "6 and 7 wait")
    XCTAssertEqual(sounds.leavesWaitingCount, 2)
    sounds.leaveFinishes()
    sounds.leaveSoundPlays()
    XCTAssertEqual(played, ["+1", "-3", "-6"], "one return for the two")
    XCTAssertEqual(faded.suffix(2).map(\.0), [6, 7])
    XCTAssertEqual(sounds.leavesWaitingCount, 0)
    sounds.leaveFinishes()
    XCTAssertEqual(played.count, 3, "none waiting, none played")
    sounds.stopWatching()
    // Another leave sound: one for the group, each fading over 2 s.
    Preferences.defaults.set("Tink", forKey: Preferences.Key.peakLeaveSound)
    faded = []
    sounds.picture(entered: [], left: gone([8, 9]))
    sounds.leaveSoundPlays()  // 0.75 s into their fade
    XCTAssertEqual(played.last, "-8")
    XCTAssertEqual(faded.map(\.0), [8, 9])
    XCTAssertTrue(faded.allSatisfy { abs(($0.1?.total ?? 0) - 2) < 1e-9 })
    sounds.stopWatching()
    // No leave sound, or Peak sounds off: at once.
    Preferences.defaults.set("", forKey: Preferences.Key.peakLeaveSound)
    XCTAssertFalse(sounds.timesFades)
    faded = []
    sounds.picture(entered: [], left: gone([10]))
    XCTAssertEqual(faded.map(\.0), [10])
    XCTAssertNil(faded.first?.1)
    Preferences.peakSounds = false
    sounds.picture(entered: [], left: gone([11]))
    XCTAssertEqual(faded.map(\.0), [10, 11])
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)
  }

  /// A sonar return's labels begin to fade the moment their group is due, from full with no hold, and the return
  /// comes so its loudest moment is `returnInFade` (0.5 s) into the fade, by its version's own loudest. The fade
  /// lasts till the return has rung down. A label gone meanwhile waits as it is till then, and leaves the same way.
  func testAReturnComesHalfASecondIntoItsLabelsFade() throws {
    let sounds = PeakSounds()
    var played: [(PeakSoundQueue.Start, TimeInterval)] = []
    var faded: [(Int, LabelWash?, TimeInterval)] = []
    sounds.play = { played.append(($0, ProcessInfo.processInfo.systemUptime)) }
    sounds.fades = { faded.append(($0, $1, ProcessInfo.processInfo.systemUptime)) }
    sounds.washes = { _, _ in }
    Preferences.peakSounds = true
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakEnterSound)  // the sonar's ping
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)  // and its return
    XCTAssertEqual(PeakSounds.returnInFade, 0.5)
    let back = try XCTUnwrap(PeakSounds.queued("Sonar Return"))
    func gone(_ ids: [Int]) -> [NewLabels.Gone] { ids.map { NewLabels.Gone(id: $0, column: 50 * $0, time: nil, at: Date()) } }
    func check(_ label: Int, _ what: String) throws {
      let fade = try XCTUnwrap(faded.last { $0.0 == label }, what)
      let shape = try XCTUnwrap(fade.1, what)
      XCTAssertEqual(shape.held, 0, "\(what): no hold")
      XCTAssertEqual(shape.amount(at: 0), 1, "\(what): from full")
      XCTAssertTrue(played.isEmpty, "\(what): the fade first")
      let startsAt = try XCTUnwrap(sounds.leaveSoundStartsAt, what)
      sounds.leaveSoundPlays()
      let (start, _) = try XCTUnwrap(played.first, what)
      XCTAssertEqual(start.event, PeakSoundQueue.Event(label: label, enter: false), what)
      let loudest = PeakSounds.loudest(of: "Sonar Return", version: start.version) / start.rate
      XCTAssertEqual(startsAt + loudest - fade.2, 0.5, accuracy: 0.05, "\(what): loudest 0.5 s into the fade")
      let rungDown = startsAt + back.finishes[start.version] / start.rate
      XCTAssertEqual(fade.2 + shape.total, rungDown, accuracy: 0.02, "\(what): gone as it rings down")
      XCTAssertEqual(try XCTUnwrap(sounds.leaveFinishesAt), rungDown, accuracy: 0.02, what)
    }
    sounds.picture(entered: [], left: gone([3, 4]))
    XCTAssertEqual(faded.map(\.0), [3, 4], "together")
    try check(3, "the first group")
    // Gone while it plays: shown as it was, then the same way.
    played = []
    sounds.picture(entered: [], left: gone([5]))
    XCTAssertEqual(faded.map(\.0), [3, 4], "5 waits")
    XCTAssertEqual(sounds.leavesWaitingCount, 1)
    sounds.leaveFinishes()
    XCTAssertEqual(faded.map(\.0), [3, 4, 5])
    try check(5, "a later leaver")
    sounds.stopWatching()
  }

  /// A ping's ending (Breaks up): its own sound from where it was cut, fluttering faster as it fades to nothing in
  /// 0.45 s.
  func testABreaksUpEnding() throws {
    let buffer = try XCTUnwrap(PeakSounds.buffer(try XCTUnwrap(PeakSounds.files(of: "Sonar").first)))
    let at = 24_000
    let ending = try XCTUnwrap(PeakSounds.makeEnding(buffer, at))
    XCTAssertEqual(Int(ending.frameLength), Int(0.45 * 48_000))
    let source = try XCTUnwrap(buffer.floatChannelData)
    let out = try XCTUnwrap(ending.floatChannelData)
    XCTAssertEqual(out[0][0], source[0][at], accuracy: abs(source[0][at]) * 0.01 + 1e-6, "no jump where it's cut")
    XCTAssertLessThan(abs(out[0][Int(ending.frameLength) - 1]), 1e-4, "faded to nothing")
  }

  /// A sonar sound has finished as it rings down, its light settled: before its file ends.
  func testASonarSoundFinishesAsItRingsDown() throws {
    let ping = try XCTUnwrap(PeakSounds.queued("Sonar"))
    XCTAssertEqual(ping.finishes.count, 8)
    for (finish, length) in zip(ping.finishes, ping.durations) {
      XCTAssertLessThanOrEqual(finish, length)
      XCTAssertGreaterThan(finish, 1)
    }
    let pop = try XCTUnwrap(PeakSounds.queued("Pop"))
    XCTAssertEqual(pop.finishes, pop.durations, "the others as they end")
    XCTAssertNil(pop.trims)
    // A ping falls 25 dB well before it rings down, where the next catching up after a run starts.
    for name in ["Sonar", "Sonar Deep Water", "Sonar Short Pulse"] {
      let sound = try XCTUnwrap(PeakSounds.queued(name))
      let trims = try XCTUnwrap(sound.trims)
      XCTAssertEqual(trims.count, sound.finishes.count)
      for (trim, finish) in zip(trims, sound.finishes) {
        XCTAssertGreaterThan(trim, 0.6)
        XCTAssertLessThan(trim, finish - 0.3)
      }
    }
    XCTAssertNil(try XCTUnwrap(PeakSounds.queued("Sonar Return")).trims, "a return isn't followed so")
  }

  /// A label added by hand sounds at once, jumping the queue, and the sounds waiting carry on after it; one taken away
  /// gives its leave sound, at a return's one level. No light of its own.
  func testALabelByHandSoundsAtOnce() {
    let sounds = PeakSounds()
    var played: [(Int, Bool, Double)] = []
    var lit: [Int] = []
    sounds.play = { played.append(($0.event.label, $0.event.enter, $0.decibels)) }
    sounds.washes = { id, _ in lit.append(id) }
    Preferences.peakSounds = true
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakEnterSound)  // the sonar's ping
    Preferences.defaults.removeObject(forKey: Preferences.Key.peakLeaveSound)  // and its return
    sounds.byHand(enter: false)
    XCTAssertEqual(played.count, 1)
    XCTAssertEqual(played[0].0, PeakSoundQueue.byHand)
    XCTAssertGreaterThan(played[0].2, -1.3, "a return on its own at its one level, only nudged")
    sounds.picture(entered: [1, 2], gone: [])
    XCTAssertEqual(played.count, 1, "the queue waits for the hand-made sound to ring down")
    sounds.byHand(enter: true)
    XCTAssertEqual(played.map(\.1), [false, true], "at once, jumping the queue")
    XCTAssertEqual(sounds.waiting, 2, "the waiting ones carry on after it")
    XCTAssertEqual(lit, [], "its label appears as it does today")
    sounds.stopWatching()
  }

  /// A hand-made sound ducks the one playing: 12 dB down in 0.1 s, ringing on.
  func testAHandMadeSoundDucksTheOnePlaying() {
    XCTAssertEqual(PeakSounds.ducked(at: 0), 1)
    XCTAssertEqual(20 * log10(Double(PeakSounds.ducked(at: 0.1))), -12, accuracy: 0.01)
    XCTAssertEqual(PeakSounds.ducked(at: 2), PeakSounds.ducked(at: 0.1), "it rings on, ducked")
  }
}

private extension Array where Element: Hashable {
  func uniqued() -> [Element] {
    var seen = Set<Element>()
    return filter { seen.insert($0).inserted }
  }
}

/// Two lists of numbers alike, each within `accuracy`.
private func XCTAssertEqual(
  _ a: [Double], _ b: [Double], accuracy: Double, file: StaticString = #filePath, line: UInt = #line
) {
  XCTAssertEqual(a.count, b.count, file: file, line: line)
  for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, "\(a)", file: file, line: line) }
}
