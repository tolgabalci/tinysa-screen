import AppKit
import Combine
import SwiftUI
import TinySAKit

/// Settings (⌘,): how recordings start and stop, how GIFs look, and whether clicks tap the analyzer.
struct SettingsView: View {
  @AppStorage(Preferences.Key.keepRecent) private var keepRecent = true
  @AppStorage(Preferences.Key.keepRecentSeconds) private var keepRecentSeconds = 300
  @AppStorage(Preferences.Key.recordLeadIn) private var recordLeadIn = 5
  @AppStorage(Preferences.Key.recordLongest) private var recordLongest = 300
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
  @AppStorage(Preferences.Key.peakMinHeight) private var peakMinHeight = Int(PeakRule.standard.minimumHeight)
  @AppStorage(Preferences.Key.peakRelativeHeight) private var peakRelativeHeight = Int(PeakRule.standard.relativeHeight)
  @AppStorage(Preferences.Key.peakTimes24) private var peakTimes24 = false
  @AppStorage(Preferences.Key.customLabelsNeedCommand) private var customLabelsNeedCommand = false
  @AppStorage(Preferences.Key.sideList) private var sideList = false
  @AppStorage(Preferences.Key.sideListTextSize) private var sideListTextSize = SideListTextSize.medium.rawValue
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
  @AppStorage(Preferences.Key.setup(.attenuation)) private var setupAttenuation = true
  @AppStorage(Preferences.Key.setup(.multiBand)) private var setupMultiBand = true
  @AppStorage(Preferences.Key.checkSetupAtLaunch) private var checkSetupAtLaunch = true
  @AppStorage(Preferences.Key.refLevelHold) private var refLevelHold = Preferences.refLevelHoldSameAsReplay

  /// How many bands the Band menu has (its list read again as it changes).
  private var bandCount: Int {
    _ = bandListData
    return Preferences.bandList.entries.filter { $0.band != nil }.count
  }

  var body: some View {
    Form {
      recording
      Section {
        Toggle("Date", isOn: $showsDate)
          .help("Shows the day and date under the screen")
        Toggle("Time", isOn: $showsTime)
          .help("Shows the time of day under the screen, to the second")
        Toggle("Elapsed and total time", isOn: $showsElapsed)
          .help("Shows the elapsed and total time under the screen (0:10 / 2:30)")
        Toggle("Progress bar", isOn: $showsProgress)
          .help("Shows a bar under the screen that fills as the GIF plays")
        Toggle("Speed", isOn: $showsSpeed)
          .help("Shows the speed (20×) when a GIF plays faster than real time")
        Picker("Resolution", selection: $scale) {
          Text("Large (2×)").tag(2)
          Text("Actual (1×)").tag(1)
        }
        .help("Large draws each pixel of the screen as a 2 × 2 square, so the GIF stays sharp when shown larger")
        Toggle("Loop", isOn: $loops)
        Stepper(value: $pauseAtEnd, in: 0...10) {
          HStack {
            Text("Pause at the end")
              .foregroundStyle(loops ? .primary : .tertiary)  // a disabled stepper's label stays bright
            Spacer()
            Text(pauseAtEnd == 0 ? "None" : "\(pauseAtEnd) s").monospacedDigit()
              .foregroundStyle(loops ? .secondary : .tertiary)
          }
        }
        .accessibilityValue(pauseAtEnd == 0 ? "None" : "\(pauseAtEnd) seconds")
        .disabled(!loops)  // played once, a GIF stays on its last frame: no pause to set
        .help(
          loops
            ? "Holds the last frame this long before the GIF plays again. At 2 seconds or more, END OF RECORDING "
              + "appears under the screen."
            : "With Loop off, a GIF stops on its last frame, with END OF RECORDING under the screen.")
      } header: {
        Text("GIFs")
      } footer: {
        Text(
          "Stop & Save uses these settings, and the editor starts with them. GIFs and screenshots (⌘S) are saved to "
            + "the folder in the editor's Save to field. It's the Desktop until you change it.")
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Section {
        Picker("Peak hold time", selection: $peakWindow) {
          ForEach(Preferences.peakWindows, id: \.self) { seconds in
            Text(Self.holding(seconds)).tag(seconds)
          }
        }
        .help(Self.peakHoldTimeTip)
        Picker("Line color", selection: $peakColor) {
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
            Text("Number of peaks")
            Spacer()
            Text("\(peakCount)").monospacedDigit().foregroundStyle(.secondary)
          }
        }
        .accessibilityValue("\(peakCount) peaks")
        .help(
          "Sets how many of the highest peaks are labeled, up to \(PeakHold.mostPeaks). tinySA Markers marks the "
            + "same peaks, \(AnalyzerMarkers.count) at most, and turns off the markers with no peak to mark. Their "
            + "readouts go two to a row at the top of the tinySA's screen, so fewer markers leave more room above the "
            + "peaks.")
        Stepper(value: $peakMinHeight, in: Self.whole(PeakRule.minimumHeights)) {
          HStack {
            Text("Minimum height")
            Spacer()
            Text("\(peakMinHeight) dB").monospacedDigit().foregroundStyle(.secondary)
          }
        }
        .accessibilityValue("\(peakMinHeight) decibels")
        .help(
          "Labels a peak only when it stands at least this high over the noise floor and over the dips beside it. "
            + "The noise floor is the middle level of the held trace.")
        Stepper(value: $peakRelativeHeight, in: Self.whole(PeakRule.relativeHeights)) {
          HStack {
            Text("Relative height")
            Spacer()
            Text(peakRelativeHeight == 0 ? "Off" : "\(peakRelativeHeight)%").monospacedDigit()
              .foregroundStyle(.secondary)
          }
        }
        .accessibilityValue(peakRelativeHeight == 0 ? "Off" : "\(peakRelativeHeight) percent")
        .help(
          "Labels a peak only when it rises at least this share of the way from the noise floor to the strong peaks, "
            + "the average of the highest three quarters of the 20 highest. Strong signals raise the bar, so noise near "
            + "the floor beside them goes unlabeled. With no strong signal, the minimum height decides.")
        Toggle("24-hour time", isOn: $peakTimes24)
          .help("Shows peak times on a 24-hour clock (17:05:32) in labels, the box, the list, screenshots and GIFs")
        Picker("Show peaks as", selection: $peakDisplay) {
          ForEach(PeakDisplay.allCases) { display in Text(display.name).tag(display.rawValue) }
        }
        .help(
          "Labels shows each peak's time, frequency and level above it. Box numbers the peaks and shows the details in "
            + "a box.")
        Toggle("Side list", isOn: $sideList)
          .help(AppDelegate.sideListTip)
        Picker("Side list text size", selection: $sideListTextSize) {
          ForEach(SideListTextSize.allCases) { size in Text(size.name).tag(size.rawValue) }
        }
        .help(
          "Sets the size of everything in the side list. Larger sizes widen it. View › Larger Text "
            + "(\(Shortcut.largerText.text)) and Smaller Text (\(Shortcut.smallerText.text)) change it too.")
        Picker("Label color", selection: $peakLabelColor) {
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
          "Sets the color of label borders and arrows, and of the ring around the peak selected in the list")
        Toggle(CustomLabels.needCommandTitle, isOn: $customLabelsNeedCommand)
          .help(CustomLabels.needCommandTip)
        Toggle("Include in screenshots", isOn: $screenshotPeaks)
          .help(
            "Screenshots (\(Shortcut.saveScreenshot.text), \(Shortcut.copyScreenshot.text)) include the peak hold "
              + "while it's on, at twice the screen's size so it can be read")
      } header: {
        Text("Peak hold")
      } footer: {
        Text(
          "Peak hold (\(Shortcut.peakHold.text)) reads the live trace from the tinySA's screen after each sweep. "
            + "Levels are as precise as "
            + "the screen's pixels, about 0.4 dB at 10 dB per division."
        )
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      recommendedSetup
      Section {
        HStack {
          Text("Band menu: \(bandCount) bands")
          Spacer()
          Button("Edit Band List…") { BandListWindow.shared.show() }
        }
        Text(
          "Add, rename, reorder and remove bands, and group them with separators. To add any span as a band, use "
            + "Band › Custom Span."
        )
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      } header: {
        Text("Bands")
      }
      Section {
        Toggle("Send clicks to the tinySA", isOn: $controlEnabled)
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
          "Clicks work over USB, or through another program that sends the pictures, if it passes clicks on. While "
            + "Pointer (\(Shortcut.pointer.text)) or Pen (\(Shortcut.pen.text)) is on, clicks go to it instead. Press "
            + "Esc to turn it off.")
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .formStyle(.grouped)
    .frame(minWidth: 460, idealWidth: 480, maxWidth: 640, minHeight: 320, idealHeight: 620)
  }

  /// A setting's range in whole numbers, for its stepper.
  private static func whole(_ range: ClosedRange<Double>) -> ClosedRange<Int> {
    Int(range.lowerBound)...Int(range.upperBound)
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
      setupToggle(.multiBand, $setupMultiBand)
      setupToggle(.reference, $setupReference)
      Picker("Ref level hold", selection: $refLevelHold) {
        Text("Same as instant replay memory (\(Self.spoken(keepRecent ? keepRecentSeconds : 300)))")
          .tag(Preferences.refLevelHoldSameAsReplay)
        Divider()
        Text("Off").tag(0)
        ForEach(Self.refLevelHoldChoices, id: \.self) { Text(Self.spoken($0)).tag($0) }
      }
      .help(
        "After the tinySA's AUTO raises the reference level for a strong signal, tinySA Screen keeps it there until "
          + "nothing strong has come for this long and no recording is running, then turns AUTO back on")
      setupToggle(.attenuation, $setupAttenuation)
      Toggle("Check setup at launch", isOn: $checkSetupAtLaunch)
        .help(
          "Lists what differs from the checked items the first time the tinySA is found after launch, and offers to "
            + "set it up")
      HStack {
        Spacer()
        Button("Reset tinySA Setup") { NSApp.sendAction(#selector(AppDelegate.resetSetup(_:)), to: nil, from: nil) }
          .help(TraceController.resetTip)
      }
    } header: {
      Text("Recommended Setup")
    } footer: {
      Text(
        "Reset applies the checked items and changes only what differs. It's in the toolbar, View › Traces and each "
          + "Trace menu. When a program asks for screenshots, recordings, peaks or levels, they're applied first, unless "
          + "it uses --no-reset. Trace 1 is always set to Live because Peak hold reads it.")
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
        "Instant replay memory",
        selection: Binding(
          get: { kept },
          set: { seconds in
            keepRecent = seconds > 0
            if seconds > 0 { keepRecentSeconds = seconds }
          })
      ) {
        Text("Off").tag(0)
        ForEach(keptChoices, id: \.self) { Text("Last \(Self.spoken($0))").tag($0) }
      }
      Picker(
        "Start recording",
        selection: Binding(get: { leadIns.last { $0 <= recordLeadIn } ?? 0 }, set: { recordLeadIn = $0 })
      ) {
        ForEach(leadIns, id: \.self) { seconds in
          Text(seconds == 0 ? "Immediately" : "\(Self.spoken(seconds)) early").tag(seconds)
        }
      }
      .disabled(kept == 0)
      .help("Starts a recording this long before you press Record, from what's kept in memory")
      Picker(
        "Stop recording after",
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
        "Recent frames are kept in memory only. A recording can start before you press Record (⌘R), and the editor "
          + "can move its start earlier. To save without the editor, Option-click Stop (⌥⌘R)."
      )
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  /// How long Ref level hold can keep a level, besides Instant replay memory's length and off.
  static let refLevelHoldChoices = [60, 120, 300, 600]

  /// The latest seconds Settings offers to keep, the lead-ins, and the longest recordings.
  static let keptChoices = [15, 30, 60, 120, 180, 300, 600]
  static let leadInChoices = [0, 2, 5, 10, 15, 30, 60, 120, 180, 300]
  static let longestChoices = [60, 120, 180, 240, 300, 600]

  /// "2 seconds", "1 minute", "5 minutes", "90 seconds".
  static func spoken(_ seconds: Int) -> String {
    guard seconds >= 60, seconds % 60 == 0 else { return seconds == 1 ? "1 second" : "\(seconds) seconds" }
    return seconds == 60 ? "1 minute" : "\(seconds / 60) minutes"
  }

  /// Peak hold time's tooltip, in Settings and on View › Hold Peaks For.
  static let peakHoldTimeTip =
    "Keeps each level this long after the trace last reached it, or until you clear the peaks. With tinySA Markers, "
    + "the tinySA's Trace 2 keeps each of its levels as long. Under 1 minute, the tinySA's Max Decay trace is hidden "
    + "while peaks are kept, as its own hold and fade would be out of step with them. That's Trace 2, or Trace 3 "
    + "while tinySA Markers hold their peaks on Trace 2. The Max Decay button in the toolbar shows or hides it as you "
    + "choose."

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
  private(set) var window: NSWindow?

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
    #if DEBUG
      if Showcase.settingsAsked { return }  // drawn for a picture, never shown
    #endif
    window?.makeKeyAndOrderFront(nil)
  }
}
