import AppKit
import Combine
import SwiftUI
import TinySAKit

/// Settings (⌘,): how recordings start and stop, how GIFs look, and whether clicks tap the analyzer.
struct SettingsView: View {
  @AppStorage(Preferences.Key.keepRecent) private var keepRecent = true
  @AppStorage(Preferences.Key.keepRecentSeconds) private var keepRecentSeconds = 60
  @AppStorage(Preferences.Key.recordLeadIn) private var recordLeadIn = 5
  @AppStorage(Preferences.Key.recordLongest) private var recordLongest = 120
  @AppStorage(Preferences.Key.gifShowsDate) private var showsDate = true
  @AppStorage(Preferences.Key.gifShowsTime) private var showsTime = true
  @AppStorage(Preferences.Key.gifShowsElapsed) private var showsElapsed = true
  @AppStorage(Preferences.Key.gifShowsProgress) private var showsProgress = true
  @AppStorage(Preferences.Key.gifShowsSpeed) private var showsSpeed = true
  @AppStorage(Preferences.Key.gifScale) private var scale = 2
  @AppStorage(Preferences.Key.gifLoops) private var loops = true
  @AppStorage(Preferences.Key.gifPauseAtEnd) private var pauseAtEnd = 3
  @AppStorage(Preferences.Key.controlEnabled) private var controlEnabled = true
  @AppStorage(Preferences.Key.inkSeconds) private var inkSeconds = 3
  @AppStorage(Preferences.Key.peakWindow) private var peakWindow = 60
  @AppStorage(Preferences.Key.peakColor) private var peakColor = PeakColor.cyan.rawValue
  @AppStorage(Preferences.Key.peakCount) private var peakCount = 5
  @AppStorage(Preferences.Key.peakTimes24) private var peakTimes24 = false
  @AppStorage(Preferences.Key.peakDisplay) private var peakDisplay = PeakDisplay.labels.rawValue
  @AppStorage(Preferences.Key.peakLabelColor) private var peakLabelColor = PeakColor.orange.rawValue
  @AppStorage(Preferences.Key.screenshotPeaks) private var screenshotPeaks = true
  @AppStorage(Preferences.Key.bandList) private var bandListData = Data()
  @AppStorage(Preferences.Key.setup(.trace2)) private var setupTrace2 = true
  @AppStorage(Preferences.Key.setup(.trace3)) private var setupTrace3 = true
  @AppStorage(Preferences.Key.setup(.trace4)) private var setupTrace4 = true
  @AppStorage(Preferences.Key.setup(.waterfall)) private var setupWaterfall = true
  @AppStorage(Preferences.Key.setup(.measure)) private var setupMeasure = true
  @AppStorage(Preferences.Key.setup(.markers)) private var setupMarkers = true
  @AppStorage(Preferences.Key.setup(.sweeping)) private var setupSweeping = true
  @AppStorage(Preferences.Key.setup(.analyzer)) private var setupAnalyzer = true
  @AppStorage(Preferences.Key.setup(.dBm)) private var setupDBm = true
  @AppStorage(Preferences.Key.setup(.span)) private var setupSpan = true
  @AppStorage(Preferences.Key.setup(.reference)) private var setupReference = true
  @AppStorage(Preferences.Key.checkSetupAtLaunch) private var checkSetupAtLaunch = true

  /// How many bands the Band menu has (its list read again as it changes).
  private var bandCount: Int {
    _ = bandListData
    return Preferences.bandList.entries.filter { $0.band != nil }.count
  }

  var body: some View {
    Form {
      recording
      Section {
        Toggle("Date under the screen", isOn: $showsDate)
        Toggle("Time under the screen, to the second", isOn: $showsTime)
        Toggle("Time into the GIF and its length under the screen (0:10 / 2:30)", isOn: $showsElapsed)
        Toggle("A bar under the screen that fills as the GIF plays", isOn: $showsProgress)
        Toggle("The speed when a GIF plays faster (20×), left of the date or in the screen's corner", isOn: $showsSpeed)
        Picker("Resolution", selection: $scale) {
          Text("Large: twice the screen's size").tag(2)
          Text("Actual: the screen's own size").tag(1)
        }
        Toggle("Loop", isOn: $loops)
        Stepper(value: $pauseAtEnd, in: 0...10) {
          HStack {
            Text("Pause at the end")
            Spacer()
            Text(pauseAtEnd == 0 ? "None" : "\(pauseAtEnd) s").monospacedDigit().foregroundStyle(.secondary)
          }
        }
        .accessibilityValue(pauseAtEnd == 0 ? "None" : "\(pauseAtEnd) seconds")
      } header: {
        Text("GIFs")
      } footer: {
        Text(
          "Stop & Save makes GIFs this way. The editor that Stop opens starts with them, and changes them too. A "
            + "pause longer than a second says \"END OF RECORDING\" under the screen. GIFs and screenshots (⌘S) go to "
            + "the folder the editor last saved to (its Save to), the Desktop at first.")
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Section {
        Picker("Peak hold time", selection: $peakWindow) {
          ForEach(Preferences.peakWindows, id: \.self) { seconds in
            Text(Self.holding(seconds)).tag(seconds)
          }
        }
        Picker("Color", selection: $peakColor) {
          ForEach(PeakColor.allCases) { color in
            Label {
              Text(color.name)
            } icon: {
              Image(nsImage: color.swatch)
            }
            .tag(color.rawValue)
          }
        }
        Stepper(value: $peakCount, in: 0...PeakHold.mostPeaks) {
          HStack {
            Text("Peaks labeled")
            Spacer()
            Text("\(peakCount)").monospacedDigit().foregroundStyle(.secondary)
          }
        }
        .accessibilityValue("\(peakCount) peaks")
        .help(
          "How many of the highest peaks are labeled, up to \(PeakHold.mostPeaks). The tinySA's own markers mark "
            + "\(AnalyzerMarkers.count) at most.")
        Toggle("Peak times in 24-hour time (17:05:32)", isOn: $peakTimes24)
          .help("The time each peak came in, on a 24-hour clock in the labels, the box, the list, screenshots and GIFs")
        Picker("Show peaks as", selection: $peakDisplay) {
          ForEach(PeakDisplay.allCases) { display in Text(display.name).tag(display.rawValue) }
        }
        .help(
          "Labels: each peak's time, megahertz and level above it. Box: each peak's number above it, and a box with "
            + "their times, frequencies and levels. List: each peak's number above it, and beside the screen every "
            + "peak since the app started, by time or by level, to save as a CSV file. GIFs and screenshots show the "
            + "list's peaks as the box.")
        Picker("Labels and arrows", selection: $peakLabelColor) {
          ForEach(PeakColor.allCases) { color in
            Label {
              Text(color.name)
            } icon: {
              Image(nsImage: color.swatch)
            }
            .tag(color.rawValue)
          }
        }
        .disabled(peakDisplay == PeakDisplay.box.rawValue)
        .help(
          "The color of the peaks' labels' edges and of the arrows from labels moved away from their peaks, where "
            + "peaks crowd together, so neither is taken for the held line; and of the ring around a peak in the list")
        Toggle("In screenshots too", isOn: $screenshotPeaks)
          .help("Screenshots (⌘S, ⌘C) show the peak hold while it's on, at twice the screen's size so it can be read")
      } header: {
        Text("Peak hold")
      } footer: {
        Text(
          "Peak hold (⌥⌘P) reads the analyzer's live trace from its screen after each sweep, so the analyzer's own settings stay as they are. Levels are as fine as the screen's pixels: half a decibel at 10 dB a division. View › Hold Peaks For sets how long too. Cyan is the one color none of the analyzer's own traces has (yellow, green, red and magenta), so the held line never passes for one of them."
        )
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      recommendedSetup
      Section {
        HStack {
          Text("\(bandCount) bands in the Band menu")
          Spacer()
          Button("Edit Band List…") { BandListWindow.shared.show() }
        }
        Text(
          "Add, rename, reorder and remove bands, with lines between groups. Band › Custom Span picks any span on a chart of the bands in the analyzer's range, and saves it as a band."
        )
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      } header: {
        Text("Bands")
      }
      Section {
        Toggle("Clicks on the picture tap the tinySA", isOn: $controlEnabled)
        Stepper(value: $inkSeconds, in: 1...30) {
          HStack {
            Text("Pen strokes fade after")
            Spacer()
            Text("\(inkSeconds) s").monospacedDigit().foregroundStyle(.secondary)
          }
        }
        .accessibilityValue("\(inkSeconds) seconds")
      } header: {
        Text("Clicks")
      } footer: {
        Text(
          "Clicks reach the tinySA over USB, and through a program that feeds the pictures when it passes them on. "
            + "The pointer (⌘L) and the pen (⌘D) take the mouse while they're on, for presenting in a call; Esc ends "
            + "them.")
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .formStyle(.grouped)
    .frame(minWidth: 460, idealWidth: 480, maxWidth: 640, minHeight: 320, idealHeight: 620)
  }

  /// What Reset sets, the check at launch and programs' work: Trace 1 always, the rest as checked.
  private var recommendedSetup: some View {
    Section {
      Toggle(AnalyzerSetup.Item.trace1.title, isOn: .constant(true))
        .disabled(true)
        .help(AnalyzerSetup.Item.trace1.help)
      setupToggle(.trace2, $setupTrace2)
      setupToggle(.trace3, $setupTrace3)
      setupToggle(.trace4, $setupTrace4)
      setupToggle(.waterfall, $setupWaterfall)
      setupToggle(.measure, $setupMeasure)
      setupToggle(.markers, $setupMarkers)
      setupToggle(.sweeping, $setupSweeping)
      setupToggle(.analyzer, $setupAnalyzer)
      setupToggle(.dBm, $setupDBm)
      setupToggle(.span, $setupSpan)
      setupToggle(.reference, $setupReference)
      Toggle("Check the tinySA's setup when tinySA Screen opens", isOn: $checkSetupAtLaunch)
        .help(
          "The first time the tinySA is found each launch, what differs from the items checked above is listed, and "
            + "set up if you choose Set Up")
      HStack {
        Spacer()
        Button("Reset tinySA Setup") { NSApp.sendAction(#selector(AppDelegate.resetSetup(_:)), to: nil, from: nil) }
          .help(TraceController.resetTip)
      }
    } header: {
      Text("Recommended Setup")
    } footer: {
      Text(
        "Reset (in the toolbar, View › Traces and each Trace menu) sets the checked items, only what differs. "
          + "Programs' screenshots, recordings, peaks and levels set them up first too, unless they ask not to "
          + "(--no-reset). Trace 1 is always set live: tinySA Screen's peaks follow it.")
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func setupToggle(_ item: AnalyzerSetup.Item, _ isOn: Binding<Bool>) -> some View {
    Toggle(item.title, isOn: isOn).help(item.help)
  }

  /// How far back a recording starts, how far back the editor can take it, and how long it runs.
  private var recording: some View {
    let kept = keepRecent ? min(max(keepRecentSeconds, 5), Int(FrameRecorder.longestAllowed)) : 0
    let keptChoices = Set(Self.keptChoices + (kept > 0 ? [kept] : [])).sorted()
    let leadIns = Self.leadInChoices.filter { $0 <= kept }
    return Section {
      Picker(
        "Keep in memory",
        selection: Binding(
          get: { kept },
          set: { seconds in
            keepRecent = seconds > 0
            if seconds > 0 { keepRecentSeconds = seconds }
          })
      ) {
        Text("Nothing").tag(0)
        ForEach(keptChoices, id: \.self) { Text("The last \(Self.spoken($0))").tag($0) }
      }
      Picker(
        "Start recordings",
        selection: Binding(get: { leadIns.last { $0 <= recordLeadIn } ?? 0 }, set: { recordLeadIn = $0 })
      ) {
        ForEach(leadIns, id: \.self) { seconds in
          Text(seconds == 0 ? "When Record is pressed" : "\(Self.spoken(seconds)) before Record").tag(seconds)
        }
      }
      .disabled(kept == 0)
      Picker(
        "Stop recordings after",
        selection: Binding(
          get: { Self.longestChoices.last { $0 <= recordLongest } ?? Self.longestChoices[0] },
          set: { recordLongest = $0 })
      ) {
        ForEach(Self.longestChoices, id: \.self) { Text(Self.spoken($0)).tag($0) }
      }
    } header: {
      Text("Recording")
    } footer: {
      Text(
        "The latest seconds stay in memory only, so a recording can start before Record (⌘R) is pressed. Stop opens "
          + "the editor, where the GIF can start as far back as they go and either end can be trimmed; ⌥ Stop & Save "
          + "(⌥⌘R) saves it as it is."
      )
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  /// The latest seconds Settings offers to keep, the lead-ins, and the longest recordings.
  static let keptChoices = [15, 30, 60, 120, 180, 300]
  static let leadInChoices = [0, 2, 5, 10, 15, 30, 60, 120, 180, 300]
  static let longestChoices = [60, 120, 180, 240, 300]

  /// "2 seconds", "1 minute", "5 minutes", "90 seconds".
  static func spoken(_ seconds: Int) -> String {
    guard seconds >= 60, seconds % 60 == 0 else { return seconds == 1 ? "1 second" : "\(seconds) seconds" }
    return seconds == 60 ? "1 minute" : "\(seconds / 60) minutes"
  }

  /// Peak hold time's choices: "Until Cleared", "10 seconds", "1 minute", "2 hours"…
  static func holding(_ seconds: Int) -> String {
    guard seconds > 0 else { return "Until Cleared" }
    let (count, unit) = Self.holdingUnit(seconds)
    return count == 1 ? "1 \(unit)" : "\(count) \(unit)s"
  }

  /// The same as menu items (View › Hold Peaks For): "Until Cleared", "10 Seconds", "1 Minute", "2 Hours"…
  static func holdingTitle(_ seconds: Int) -> String {
    guard seconds > 0 else { return "Until Cleared" }
    let (count, unit) = Self.holdingUnit(seconds)
    return count == 1 ? "1 \(unit.capitalized)" : "\(count) \(unit.capitalized)s"
  }

  /// A period in its largest whole unit: (2, "hour") for 7200 seconds, (90, "second") for 90.
  private static func holdingUnit(_ seconds: Int) -> (Int, String) {
    if seconds % 3600 == 0 { return (seconds / 3600, "hour") }
    if seconds % 60 == 0 { return (seconds / 60, "minute") }
    return (seconds, "second")
  }
}


/// The Settings window, made when first opened.
@MainActor
final class SettingsWindow {
  static let shared = SettingsWindow()
  private var window: NSWindow?

  func show() {
    if window == nil {
      let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
      window.title = "tinySA Screen Settings"
      // Resizable and scrolling: all of it is taller than a small display.
      window.styleMask = [.titled, .closable, .resizable]
      window.isReleasedWhenClosed = false
      let visible = NSScreen.main?.visibleFrame.height ?? 800
      window.setContentSize(NSSize(width: 480, height: min(620, visible - 80)))
      window.center()
      self.window = window
    }
    window?.makeKeyAndOrderFront(nil)
  }
}
