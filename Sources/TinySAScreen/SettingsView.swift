import AppKit
import Combine
import SwiftUI
import TinySAKit

/// Settings (⌘,): how recordings start and stop, how GIFs look, and whether clicks tap the analyzer.
struct SettingsView: View {
  @AppStorage(Preferences.Key.keepRecent, store: Preferences.defaults) private var keepRecent = true
  @AppStorage(Preferences.Key.keepRecentSeconds, store: Preferences.defaults) private var keepRecentSeconds = 300
  @AppStorage(Preferences.Key.recordLeadIn, store: Preferences.defaults) private var recordLeadIn = 5
  @AppStorage(Preferences.Key.recordLongest, store: Preferences.defaults) private var recordLongest = 300
  @AppStorage(Preferences.Key.gifShowsDate, store: Preferences.defaults) private var showsDate = true
  @AppStorage(Preferences.Key.gifShowsTime, store: Preferences.defaults) private var showsTime = true
  @AppStorage(Preferences.Key.gifShowsElapsed, store: Preferences.defaults) private var showsElapsed = true
  @AppStorage(Preferences.Key.gifShowsProgress, store: Preferences.defaults) private var showsProgress = true
  @AppStorage(Preferences.Key.gifShowsSpeed, store: Preferences.defaults) private var showsSpeed = true
  @AppStorage(Preferences.Key.gifScale, store: Preferences.defaults) private var scale = 2
  @AppStorage(Preferences.Key.gifLoops, store: Preferences.defaults) private var loops = true
  @AppStorage(Preferences.Key.gifPauseAtEnd, store: Preferences.defaults) private var pauseAtEnd = 3
  @AppStorage(Preferences.Key.controlEnabled, store: Preferences.defaults) private var controlEnabled = true
  @AppStorage(Preferences.Key.inkSeconds, store: Preferences.defaults) private var inkSeconds = 3
  @AppStorage(Preferences.Key.peakWindow, store: Preferences.defaults) private var peakWindow = 60
  @AppStorage(Preferences.Key.peakColor, store: Preferences.defaults) private var peakColor = PeakColor.cyan.rawValue
  @AppStorage(Preferences.Key.lineAtPeakMinimum, store: Preferences.defaults) private var lineAtPeakMinimum = false
  @AppStorage(Preferences.Key.allowLabelOverflow, store: Preferences.defaults) private var allowLabelOverflow = true
  @AppStorage(Preferences.Key.gifTheme, store: Preferences.defaults) private var gifTheme = GIFTheme.window.rawValue
  @AppStorage(Preferences.Key.gifAllowLabelOverflow, store: Preferences.defaults) private var gifAllowLabelOverflow = true
  @AppStorage(Preferences.Key.peakCount, store: Preferences.defaults) private var peakCount = Preferences.defaultPeakCount
  @AppStorage(Preferences.Key.peakMinHeight, store: Preferences.defaults)
    private var peakMinHeight = Int(PeakRule.standard.minimumHeight)
  @AppStorage(Preferences.Key.peakRelativeHeight, store: Preferences.defaults)
    private var peakRelativeHeight = Int(PeakRule.standard.relativeHeight)
  @AppStorage(Preferences.Key.peakTimes24, store: Preferences.defaults) private var peakTimes24 = false
  @AppStorage(Preferences.Key.customLabelsNeedCommand, store: Preferences.defaults)
    private var customLabelsNeedCommand = false
  @AppStorage(Preferences.Key.sideList, store: Preferences.defaults) private var sideList = false
  @AppStorage(Preferences.Key.sideListTextSize, store: Preferences.defaults)
    private var sideListTextSize = SideListTextSize.medium.rawValue
  @AppStorage(Preferences.Key.peakDisplay, store: Preferences.defaults)
    private var peakDisplay = PeakDisplay.labels.rawValue
  @AppStorage(Preferences.Key.peakLabelColor, store: Preferences.defaults)
    private var peakLabelColor = PeakColor.accent.rawValue
  @AppStorage(Preferences.Key.peakSounds, store: Preferences.defaults) private var peakSounds = true
  @AppStorage(Preferences.Key.peakEnterVolume, store: Preferences.defaults)
    private var peakEnterVolume = PeakSoundLevel.enter
  @AppStorage(Preferences.Key.peakLeaveVolume, store: Preferences.defaults)
    private var peakLeaveVolume = PeakSoundLevel.leave
  @AppStorage(Preferences.Key.peakEnterSound, store: Preferences.defaults)
    private var peakEnterSound = Preferences.defaultPeakEnterSound
  @AppStorage(Preferences.Key.peakLeaveSound, store: Preferences.defaults)
    private var peakLeaveSound = Preferences.defaultPeakLeaveSound
  @AppStorage(Preferences.Key.screenshotPeaks, store: Preferences.defaults) private var screenshotPeaks = true
  @AppStorage(Preferences.Key.bandList, store: Preferences.defaults) private var bandListData = Data()
  @AppStorage(Preferences.Key.setup(.trace2), store: Preferences.defaults) private var setupTrace2 = true
  @AppStorage(Preferences.Key.setup(.trace3), store: Preferences.defaults) private var setupTrace3 = true
  @AppStorage(Preferences.Key.setup(.trace4), store: Preferences.defaults) private var setupTrace4 = true
  @AppStorage(Preferences.Key.setup(.waterfall), store: Preferences.defaults) private var setupWaterfall = true
  @AppStorage(Preferences.Key.setup(.measure), store: Preferences.defaults) private var setupMeasure = true
  @AppStorage(Preferences.Key.setup(.markers), store: Preferences.defaults) private var setupMarkers = true
  @AppStorage(Preferences.Key.setup(.sweeping), store: Preferences.defaults) private var setupSweeping = true
  @AppStorage(Preferences.Key.setup(.analyzer), store: Preferences.defaults) private var setupAnalyzer = true
  @AppStorage(Preferences.Key.setup(.dBm), store: Preferences.defaults) private var setupDBm = true
  @AppStorage(Preferences.Key.setup(.span), store: Preferences.defaults) private var setupSpan = true
  @AppStorage(Preferences.Key.setup(.reference), store: Preferences.defaults) private var setupReference = true
  @AppStorage(Preferences.Key.setup(.attenuation), store: Preferences.defaults) private var setupAttenuation = true
  @AppStorage(Preferences.Key.setup(.multiBand), store: Preferences.defaults) private var setupMultiBand = true
  @AppStorage(Preferences.Key.setup(.points), store: Preferences.defaults) private var setupPoints = true
  @AppStorage(Preferences.Key.checkSetupAtLaunch, store: Preferences.defaults) private var checkSetupAtLaunch = true
  @AppStorage(Preferences.Key.refLevelHold, store: Preferences.defaults)
    private var refLevelHold = Preferences.refLevelHoldSameAsReplay
  @AppStorage(Preferences.Key.attenuationHold, store: Preferences.defaults)
    private var attenuationHold = Preferences.refLevelHoldSameAsReplay
  /// The theme as stored, read so the page is made again as it changes. What's shown is the theme in force
  /// (`Preferences.theme`), which is also what the settings before it said until one is chosen.
  @AppStorage(Preferences.Key.theme, store: Preferences.defaults) private var themeStored = ""
  @AppStorage(Preferences.Key.themeColor, store: Preferences.defaults)
    private var themeColor = ThemeColor.macOS.rawValue

  /// How many bands the Band menu has (its list read again as it changes).
  private var bandCount: Int {
    _ = bandListData
    return Preferences.bandList.entries.filter { $0.band != nil }.count
  }

  /// The section shown, chosen in the list at the left.
  @ObservedObject var choice: SettingsChoice
  /// The analyzer as Settings › Device describes it, and its input pad (its external gain), shown and set there.
  @ObservedObject private var input = AnalyzerInput.shared
  /// The themes' pictures.
  @ObservedObject private var artwork = ThemeArtwork.shared

  var body: some View {
    HStack(spacing: 0) {
      sections
      ScrollViewReader { proxy in
        // The page is laid out the same with a scroll bar as without one, the bar's room kept in the page's margin.
        // When the bar narrowed it, a page just too tall for the window never settled: Appearance's pictures went a
        // size smaller for the bar, the page fitted, the bar went and the pictures grew again, until AppKit ended
        // the app (1.8.1).
        GeometryReader { area in
          ScrollView {
            content(choice.section)
              .frame(width: area.size.width)
              .padding(.trailing, -Self.barRoom)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          // A scroll view for each section, so each opens at its top, not as far down as the last one was scrolled.
          .id(choice.section)
        }
        // A part of a section asked for: scrolled to its top once it's drawn.
        .onChange(of: choice.scrollTo) { place in
          guard let place else { return }
          DispatchQueue.main.async {
            withAnimation { proxy.scrollTo(place, anchor: .top) }
            choice.scrollTo = nil
          }
        }
      }
      .background(Color(nsColor: Look.window))
    }
    .font(.system(size: Look.textSize))
    .foregroundStyle(Color(nsColor: Look.text))
    .frame(minWidth: 640, idealWidth: Self.openingWidth, maxWidth: 920, minHeight: Self.leastHeight, idealHeight: 580)
    .ignoresSafeArea()
  }

  /// The window's width as it opens, and the width of its list of sections.
  static let openingWidth: CGFloat = 720
  static let sectionsWidth: CGFloat = 224
  /// The width a scroll bar takes where it's always shown (a mouse's, or System Settings › Appearance), kept in the
  /// page's margin whichever bars the Mac has now, since they change as a mouse comes and goes.
  static let barRoom = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
  /// The least height the window takes: a section taller than the window scrolls.
  static let leastHeight: CGFloat = 360

  /// A section as the window shows it beside the list: its name and its rows, with the room around them.
  private func content(_ section: SettingsSection) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(section.name)
        .font(.system(size: 20, weight: .semibold))
        .foregroundStyle(Color(nsColor: Look.text))
        .padding(.bottom, 10)
        .modifier(Tip(Self.tip(for: section)))
      page(section)
    }
    .padding(.horizontal, 28)
    .padding(.top, 44)
    .padding(.bottom, 24)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// How tall each section is in a window `width` points wide, as it is now (its rows come and go with what's
  /// chosen): the window opens tall enough for the tallest (`SettingsWindow.make`).
  static func heights(width: CGFloat = openingWidth) -> [SettingsSection: CGFloat] {
    let view = SettingsView(choice: SettingsChoice())
    var heights: [SettingsSection: CGFloat] = [:]
    for section in SettingsSection.allCases {
      let host = NSHostingView(
        rootView: view.content(section)
          .font(.system(size: Look.textSize))
          .frame(width: width - sectionsWidth)
          .fixedSize(horizontal: false, vertical: true))
      heights[section] = host.fittingSize.height.rounded(.up)
    }
    return heights
  }

  /// The sections, down the left: the one shown filled. The list is one stop for the keyboard, as System Settings'
  /// is (`SectionKeys`): ↑ and ↓ move through the sections while it has the keyboard, and Tab goes on to the
  /// page's controls. A click on a row gives it the keyboard too.
  private var sections: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(SettingsSection.allCases) { section in
        SectionRow(section: section, chosen: choice.section == section, keyboard: choice.listHasKeyboard) {
          choice.section = section
          choice.focusList()
        }
        .modifier(Tip(Self.tip(for: section)))
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 8)
    .padding(.top, 44)
    .padding(.bottom, 8)
    .frame(width: Self.sectionsWidth)
    .background(SectionKeys(choice: choice))
    .background(SidePanel(line: .trailing))
  }

  @ViewBuilder private func page(_ section: SettingsSection) -> some View {
    switch section {
    case .recording: recording
    case .gifs: gifs
    case .peaks: peaksPage
    case .sounds: peakSoundsPage
    case .setup: recommendedSetup
    case .device: device
    case .bands: bands
    case .clicks: clicks
    case .appearance: appearance
    }
  }

  /// What a section is about as a whole, where no one control says it: its tooltip, on its row in the list and on
  /// its heading. Explanations go in tooltips, never in a note under the controls.
  static func tip(for section: SettingsSection) -> String? {
    switch section {
    case .gifs:
      return "Stop & Save uses these settings, and the editor starts with them. GIFs and screenshots "
        + "(\(Shortcut.saveScreenshot.text)) are saved to the folder in the editor's Save to field. It's \(SaveFolder.usualInWords) "
        + "until you change it."
    case .peaks:
      return "Peak hold (\(Shortcut.peakHold.text)) reads the live trace from the tinySA's screen after each sweep. "
        + "Levels are as precise as the screen's pixels, about 0.4 dB at 10 dB per division."
    default:
      return nil
    }
  }

  // MARK: Rows

  private func toggle(_ label: String, _ isOn: Binding<Bool>, help: String? = nil, enabled: Bool = true) -> some View {
    SettingRow(label, help: help, enabled: enabled) {
      Toggle(label, isOn: isOn)
        .labelsHidden()
        .toggleStyle(.switch)
        .controlSize(.small)
        .tint(Color(nsColor: Look.checked))  // the theme colour, as Settings shows it now
        .id(themeColor)  // made again as it changes: a switch kept the colour it was made in
        .disabled(!enabled)
    }
  }

  private func popup<Value: Hashable>(
    _ label: String, _ selection: Binding<Value>, _ choices: [PopupChoice<Value>], help: String? = nil,
    enabled: Bool = true
  ) -> some View {
    SettingRow(label, help: help, enabled: enabled, wholeLabel: true) {
      SettingPopup(name: label, choices: choices, selection: selection).disabled(!enabled)
    }
  }

  /// A number with a stepper: `text` as it shows ("3 s", "Off"), `spoken` for VoiceOver.
  private func stepper(
    _ label: String, _ value: Binding<Int>, in range: ClosedRange<Int>, text: String, spoken: String,
    help: String? = nil, enabled: Bool = true
  ) -> some View {
    SettingRow(label, help: help, enabled: enabled) {
      HStack(spacing: 10) {
        Text(text).monospacedDigit().foregroundStyle(Color(nsColor: Look.secondary))
        SettingStepper(value: value, range: range)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(label)
      .accessibilityValue(spoken)
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: value.wrappedValue = min(range.upperBound, value.wrappedValue + 1)
        case .decrement: value.wrappedValue = max(range.lowerBound, value.wrappedValue - 1)
        @unknown default: break
        }
      }
      .disabled(!enabled)  // the whole element, which stands in for its stepper with VoiceOver
    }
  }

  /// The colours to choose from: the fixed ones, and for the labels the Mac's accent colour first.
  private static func colours(accent: Bool = false) -> [PopupChoice<String>] {
    (accent ? PeakColor.allCases : PeakColor.fixed).map { PopupChoice($0.rawValue, $0.name, image: $0.swatch) }
  }

  // MARK: Sections

  private var gifs: some View {
    VStack(alignment: .leading, spacing: 0) {
      // The theme as a picture of each, its name above them as the editor has it, for three to fit at their size.
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 10) {
          Text(GIFTheme.title)
          ThemePicker(
            title: GIFTheme.title, tiles: artwork.gifTiles(), chosen: $gifTheme, widths: [134, 120, 108, 96, 84],
            columns: 3, aspect: ThemeArtwork.gifAspect)
        }
        .padding(.vertical, 12)
        Hairline()
      }
      .onAppear { artwork.refresh() }
      toggle("Date", $showsDate, help: "Shows the day and date under the screen")
      toggle("Time", $showsTime, help: "Shows the time of day under the screen, to the second")
      toggle(
        "Elapsed and total time", $showsElapsed,
        help: "Shows the elapsed and total time under the screen (0:10 / 2:30)")
      toggle("Progress bar", $showsProgress, help: "Shows a bar under the screen that fills as the GIF plays")
      toggle("Speed", $showsSpeed, help: "Shows the speed (20×) when a GIF plays faster than real time")
      toggle(GIFChoices.labelOverflowTitle, $gifAllowLabelOverflow, help: GIFChoices.labelOverflowTip)
      popup(
        "Resolution", $scale, [PopupChoice(2, "Large (2×)"), PopupChoice(1, "Actual (1×)")],
        help: "Large draws each pixel of the screen as a 2 × 2 square, so the GIF stays sharp when shown larger")
      toggle("Loop", $loops)
      // Played once, a GIF stays on its last frame: no pause to set.
      stepper(
        "Pause at the end", $pauseAtEnd, in: 0...10, text: pauseAtEnd == 0 ? "None" : "\(pauseAtEnd) s",
        spoken: pauseAtEnd == 0 ? "None" : "\(pauseAtEnd) seconds",
        help: loops
          ? "Holds the last frame this long before the GIF plays again. At 2 seconds or more, END OF RECORDING "
            + "appears under the screen."
          : "With Loop off, a GIF stops on its last frame, with END OF RECORDING under the screen.",
        enabled: loops)
    }
  }

  private var peaksPage: some View {
    VStack(alignment: .leading, spacing: 0) {
      popup(
        "Peak hold time", $peakWindow, Preferences.peakWindows.map { PopupChoice($0, Self.holding($0)) },
        help: Self.peakHoldTimeTip)
      popup("Line color", $peakColor, Self.colours(), help: Self.lineColorTip)
      toggle("Line at peak minimum", $lineAtPeakMinimum, help: Self.lineAtPeakMinimumTip)
      toggle("Allow label overflow", $allowLabelOverflow, help: Self.allowLabelOverflowTip)
      stepper(
        "Number of peaks", $peakCount, in: 0...PeakHold.mostPeaks, text: "\(peakCount)", spoken: "\(peakCount) peaks",
        help: "Sets how many of the highest peaks are labeled, up to \(PeakHold.mostPeaks). tinySA Markers marks the "
          + "same peaks, \(AnalyzerMarkers.count) at most, and turns off the markers with no peak to mark. Their "
          + "readouts go two to a row at the top of the tinySA's screen, so fewer markers leave more room above the "
          + "peaks.")
      stepper(
        "Minimum height", $peakMinHeight, in: Self.whole(PeakRule.minimumHeights), text: "\(peakMinHeight) dB",
        spoken: "\(peakMinHeight) decibels",
        help: "Labels a peak only when it stands at least this high over the noise floor and over the dips beside it. "
          + "The noise floor is the middle level of the held trace.")
      stepper(
        "Relative height", $peakRelativeHeight, in: Self.whole(PeakRule.relativeHeights),
        text: peakRelativeHeight == 0 ? "Off" : "\(peakRelativeHeight)%",
        spoken: peakRelativeHeight == 0 ? "Off" : "\(peakRelativeHeight) percent",
        help: "Labels a peak only when it rises at least this share of the way from the noise floor to the strong peaks, "
          + "the average of the highest three quarters of the 20 highest. Strong signals raise the bar, so noise near "
          + "the floor beside them goes unlabeled. With no strong signal, the minimum height decides.")
      toggle(
        "24-hour time", $peakTimes24,
        help: "Shows peak times on a 24-hour clock (17:05:32) in labels, the box, the list, screenshots and GIFs")
      popup(
        "Show peaks as", $peakDisplay, PeakDisplay.allCases.map { PopupChoice($0.rawValue, $0.name) },
        help: "Labels shows each peak's time, frequency and level above it. Box numbers the peaks and shows the details "
          + "in a box.")
      toggle("Side list", $sideList, help: AppDelegate.sideListTip)
      sideListTextSizeRow()
      labelColorRow()
      toggle(CustomLabels.needCommandTitle, $customLabelsNeedCommand, help: CustomLabels.needCommandTip)
      toggle(
        "Include in screenshots", $screenshotPeaks,
        help: "Screenshots (\(Shortcut.saveScreenshot.text), \(Shortcut.copyScreenshot.text)) include the peak hold "
          + "while it's on, at twice the screen's size so it can be read")
    }
  }

  /// Settings › Peak Sounds: the switch, then each part's sound and its volume.
  private var peakSoundsPage: some View {
    VStack(alignment: .leading, spacing: 0) {
      toggle("Peak sounds", $peakSounds, help: Self.peakSoundsTip)
      soundRow(
        "Peak enter sound", $peakEnterSound, role: .enter, enabled: peakSounds,
        help: "Plays as peaks get labels on the live screen, one at a time, never in Replay or recordings. The sonar's "
          + "pings catch up in quick runs when labels come in a crowd.")
      volumeRow("Enter volume", $peakEnterVolume, sound: peakEnterSound, enter: true)
      soundRow(
        "Peak leave sound", $peakLeaveSound, role: .leave, enabled: peakSounds,
        help: "Plays once for the labels that go from the live screen together, never in Replay or recordings. Labels "
          + "that go while it plays wait for it, then go together with one sound of their own.")
      volumeRow("Leave volume", $peakLeaveVolume, sound: peakLeaveSound, enter: false)
    }
  }

  /// A sound's volume: 1 to 10, its file as it is at 10 and 5 dB less a step, under the Mac's own volume. Let go, it
  /// plays its sound at it, since a volume has nothing to see.
  private func volumeRow(_ label: String, _ step: Binding<Int>, sound: String, enter: Bool) -> some View {
    let enabled = peakSounds && !sound.isEmpty
    return SettingRow(
      label,
      help: "Sets how loud the sound plays under your Mac's own volume, from 1 to 10. At 10 every sound is as loud "
        + "as the others, the sonar's as loud as each other, and each step down is 5 dB quieter.",
      enabled: enabled
    ) {
      HStack(spacing: 10) {
        let preview = enter ? VolumePreview.enter : VolumePreview.leave
        let play = { PeakSounds.shared.preview(sound, enter: enter) }
        StepSlider(
          value: Binding(
            get: { step.wrappedValue },
            set: {
              guard $0 != step.wrappedValue else { return }
              step.wrappedValue = $0
              preview.moved(to: $0, play: play)
            }),
          range: PeakSoundLevel.steps, label: label,
          editing: { editing in
            if editing {
              preview.began(at: step.wrappedValue)
            } else {
              preview.released(at: step.wrappedValue, play: play)
            }
          })
        .frame(width: 180)
        .disabled(!enabled)
        Text("\(step.wrappedValue)").monospacedDigit().foregroundStyle(Color(nsColor: Look.secondary))
          .frame(width: 20, alignment: .trailing)
          .opacity(enabled ? 1 : Double(Look.dimmed) + 0.15)  // as the row's label is
      }
    }
  }

  /// Peak sounds' tooltip, the switch's and the Peaks menu's.
  static let peakSoundsTip =
    "Plays a sound as peaks get labels on the live screen and as labels go, never in Replay or recordings"

  /// A sound's row: its pop-up, which plays each sound under the pointer, and a button that plays the one chosen.
  private func soundRow(
    _ label: String, _ choice: Binding<String>, role: PeakSoundList.Role, enabled: Bool, help: String
  ) -> some View {
    SettingRow(label, help: help, enabled: enabled) {
      HStack(spacing: 8) {
        PlayButton(name: "Play \(label)") { PeakSounds.shared.preview(choice.wrappedValue, enter: role == .enter) }
          .disabled(!enabled || choice.wrappedValue.isEmpty)
        SettingPopup(
          name: label, choices: Self.peakSounds(for: role), selection: played(choice, enter: role == .enter),
          highlighted: { if let name = $0 { PeakSounds.shared.preview(name, enter: role == .enter) } }  // None: silence
        )
        .disabled(!enabled)
      }
    }
  }

  /// A choice that plays its sound as it's chosen, as System Settings › Sound does, at the volume for entering or
  /// leaving.
  private func played(_ choice: Binding<String>, enter: Bool) -> Binding<String> {
    Binding(
      get: { choice.wrappedValue },
      set: {
        choice.wrappedValue = $0
        PeakSounds.shared.preview($0, enter: enter)
      })
  }

  /// The sounds for `role`: None, the sonar's (its pings to enter, its returns to leave), then the app's own in their
  /// groups, each under its header, and the Mac's last (`PeakSoundList.sections`).
  static func peakSounds(for role: PeakSoundList.Role) -> [PopupChoice<String>] {
    var choices = [PopupChoice("", "None"), .divider]
    choices += PeakSounds.list.sonar(for: role).map { PopupChoice($0, $0) }
    for section in PeakSounds.list.sections(for: role) {
      choices += [.divider, .header(section.header ?? "")] + section.names.map { PopupChoice($0, $0) }
    }
    return choices
  }

  private var bands: some View {
    VStack(alignment: .leading, spacing: 0) {
      SettingRow(
        "Band menu: \(bandCount) bands",
        help: "Add, rename, reorder and remove bands, and group them with separators. To add any span as a band, use "
          + "Band › Custom Span."
      ) {
        LookButton("Edit Band List…") { BandListWindow.shared.show() }
      }
    }
  }

  /// What tooltips say of other programs, which the store edition doesn't work with (`Edition`).
  #if STORE_EDITION
    private static let clicksWork = "Clicks work over USB."
    private static let setUpForPrograms = ""
    private static let levelsElsewhere = " and the side list"
  #else
    private static let clicksWork =
      "Clicks work over USB, or through another program that sends the pictures, if it passes clicks on."
    private static let setUpForPrograms =
      " When a program asks for screenshots, recordings, peaks or levels, the checked items are applied first, unless "
      + "it uses --no-reset."
    private static let levelsElsewhere = ", the side list, programs and the command line"
  #endif

  private var clicks: some View {
    VStack(alignment: .leading, spacing: 0) {
      toggle(
        "Send clicks to the tinySA", $controlEnabled,
        help: Self.clicksWork + " While Pointer (\(Shortcut.pointer.text)) or Pen (\(Shortcut.pen.text)) is on, "
          + "clicks go to it instead. Press Esc to turn it off.")
      stepper(
        "Pen strokes fade after", $inkSeconds, in: 1...30, text: "\(inkSeconds) s", spoken: "\(inkSeconds) seconds")
    }
  }

  /// The windows light, dark or as the Mac is, and Liquid Glass where the Mac has it: a picture of the window's top
  /// in each, a row each under the Theme heading. Then the colours and sizes.
  private var appearance: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 0) {
        Text("Theme")
          .font(.system(size: Look.textSize, weight: .semibold))
          .padding(.top, 8)
          .padding(.bottom, 10)
          .modifier(Tip(Self.themeTip(glassOffered: LookChoice.offered)))
        // As wide as the section at Settings' opening width, narrower where the window is.
        ThemePicker(
          title: "Theme", tiles: artwork.tiles(AppTheme.choices(glassOffered: LookChoice.offered)),
          chosen: themeChoice, widths: Self.themeWidths, columns: 1, aspect: ThemeArtwork.stripAspect)
        .padding(.bottom, 14)
        Hairline()
      }
      .onAppear { artwork.refresh() }
      popup(
        "Theme color", $themeColor,
        [PopupChoice(ThemeColor.macOS.rawValue, ThemeColor.macOS.name, image: ThemeColor.macOS.swatch), .divider]
          + ThemeColor.allCases.dropFirst().map { PopupChoice($0.rawValue, $0.name, image: $0.swatch) },
        help: Self.themeColorTip)
      popup(Self.peaksLineColorName, $peakColor, Self.colours(), help: Self.lineColorTip)
      sideListTextSizeRow(Self.peaksSideListTextSizeName)
      labelColorRow(Self.peaksLabelColorName)
    }
  }

  /// The widths a theme's picture in Settings › Appearance can have: the section's at Settings' opening width (its
  /// ring and the room around it taken off), then narrower ones for a narrower window.
  static let themeWidths: [CGFloat] = [openingWidth - sectionsWidth - 56 - 6, 400, 370, 340, 310]

  /// The theme shown and chosen: the one in force. Choosing one stores it, shows light or dark at once, and offers
  /// a restart where Liquid Glass comes or goes, since the look is the program's from its start.
  var themeChoice: Binding<String> {
    Binding(
      get: {
        _ = themeStored
        return Preferences.theme.rawValue
      },
      set: { chosen in
        guard let theme = AppTheme(rawValue: chosen) else { return }
        Preferences.theme = theme
        themeStored = theme.rawValue
        AppAppearance.apply()
        DispatchQueue.main.async {
          NSApp.sendAction(#selector(AppDelegate.lookChanged(_:)), to: nil, from: nil)
        }
      })
  }

  static func themeTip(glassOffered: Bool) -> String {
    (glassOffered
      ? "Liquid Glass shows the window on the Mac's Liquid Glass, always dark. \(Edition.name) restarts to change "
        + "to it or from it. "
      : "")
      + "Dark and Light show \(Edition.name)'s windows that way. Auto follows the Mac's appearance."
  }

  static let lineAtPeakMinimumTip =
    "Draws the held line 1 dB below the level a signal must reach to be a peak, its Minimum height over the floor, "
    + "so every peak rises out of it. It's faint there, and what rises above it is drawn at full strength. Custom "
    + "labels go only on peaks. When this is off, the line follows the held levels, as a spectrum analyzer's max hold "
    + "does."

  static let allowLabelOverflowTip =
    "Labels can go above the analyzer's screen when that's their best spot. When they crowd near the top, the screen "
    + "moves down or shrinks a step to make room."

  static let themeColorTip =
    "Sets the color of buttons and switches that are on, checkmarks, highlighted rows, selected text, the circles "
    + "around the list's peaks, and the peak labels where their color is Theme Color. macOS Theme Color follows the "
    + "color chosen in "
    + PeakColor.themeColorPlace + ". The others set it for \(Edition.name) alone."

  /// The names the three Peaks settings have in Appearance, where nothing else says they're the peaks'. In Peaks
  /// they keep their short names. Each is one setting shown in both sections.
  static let peaksLineColorName = "Peaks line color"
  static let peaksSideListTextSizeName = "Peaks side list text size"
  static let peaksLabelColorName = "Peaks label color"
  static let lineColorTip = "Sets the color of the held line, the box and the peaks' numbers"

  /// The side list's text size: one setting, shown in Peaks and in Appearance, so a change in one shows in the other
  /// (and in View › Larger Text and Smaller Text).
  private func sideListTextSizeRow(_ name: String = sideListTextSizeName) -> some View {
    popup(
      name, sideListTextSizeChoice,
      SideListTextSize.allCases.map { PopupChoice($0.rawValue, $0.name) },
      help: "Sets the size of everything in the side list. Larger sizes widen it. View › Larger Text "
        + "(\(Shortcut.largerText.text)) and Smaller Text (\(Shortcut.smallerText.text)) change it too.")
  }
  static let sideListTextSizeName = "Side list text size"
  /// What that row shows and sets, in either section.
  var sideListTextSizeChoice: Binding<String> { $sideListTextSize }

  /// The peak labels' colour: one setting, shown in Peaks and in Appearance.
  private func labelColorRow(_ name: String = "Label color") -> some View {
    popup(
      name, $peakLabelColor, Self.colours(accent: true),
      help: "Sets the color of label borders and arrows, Box's arrows and custom labels too. Theme Color follows "
        + "Appearance › Theme color.")
    // Made again as the theme colour changes: its choice stays Theme Color, and SwiftUI kept the dot it had drawn
    // (1.8.0, on Appearance after a relaunch).
    .id(themeColor)
  }
  /// What the line's and the labels' colour rows show and set, in either section.
  var lineColorChoice: Binding<String> { $peakColor }
  var labelColorChoice: Binding<String> { $peakLabelColor }

  /// A setting's range in whole numbers, for its stepper.
  private static func whole(_ range: ClosedRange<Double>) -> ClosedRange<Int> {
    Int(range.lowerBound)...Int(range.upperBound)
  }

  /// The holds' first choice: as long as Instant replay memory, 5 minutes while that's off.
  private var sameAsReplay: String {
    keepRecent
      ? "Same as instant replay memory (\(Self.spoken(keepRecentSeconds)))"
      : "\(Self.spoken(300)) (instant replay memory off)"
  }

  /// What Reset sets, the check at launch and programs' work: Trace 1 always, the rest as checked.
  private var recommendedSetup: some View {
    VStack(alignment: .leading, spacing: 0) {
      toggle(AnalyzerSetup.Item.trace1.title, .constant(true), help: AnalyzerSetup.Item.trace1.help, enabled: false)
      setupToggle(.trace2, $setupTrace2)
      setupToggle(.trace3, $setupTrace3)
      setupToggle(.trace4, $setupTrace4)
      setupToggle(.waterfall, $setupWaterfall)
      setupToggle(.measure, $setupMeasure)
      setupToggle(.markers, $setupMarkers)
      setupToggle(.sweeping, $setupSweeping)
      setupToggle(.analyzer, $setupAnalyzer)
      setupToggle(.dBm, $setupDBm)
      Group {
        setupToggle(.span, $setupSpan)
        setupToggle(.multiBand, $setupMultiBand)
        setupToggle(.points, $setupPoints)
        setupToggle(.reference, $setupReference)
        popup(
          "Ref level hold", $refLevelHold,
          [
            PopupChoice(Preferences.refLevelHoldSameAsReplay, sameAsReplay),
            .divider, PopupChoice(0, "Off"),
          ] + Self.refLevelHoldChoices.map { PopupChoice($0, Self.spoken($0)) },
          help: "After the tinySA's AUTO raises the reference level for a strong signal, \(Edition.name) keeps it there "
            + "until nothing strong has come for this long and no recording is running, then turns AUTO back on")
        setupToggle(.attenuation, $setupAttenuation)
        popup(
          "Attenuation hold", $attenuationHold,
          [
            PopupChoice(Preferences.refLevelHoldSameAsReplay, sameAsReplay),
            .divider, PopupChoice(0, "Off"),
          ] + Self.refLevelHoldChoices.map { PopupChoice($0, Self.spoken($0)) },
          help: "While the tinySA's attenuation is on AUTO (LEVEL › ATTENUATE), \(Edition.name) sets it by hand to what the "
            + "signals need, raises it at once when a signal nears the tinySA's compression level, and lowers it once "
            + "the signals have needed less for this long and no recording is running.")
        toggle(
          "Check setup at launch", $checkSetupAtLaunch,
          help: "Lists what differs from the checked items the first time the tinySA is found after launch, and offers "
            + "to set it up")
        HStack {
          Spacer()
          LookButton("Reset tinySA Setup") {
            NSApp.sendAction(#selector(AppDelegate.resetSetup(_:)), to: nil, from: nil)
          }
          .help(
            "Applies the checked items and changes only what differs. Reset is in the toolbar, View › Traces and each "
              + "Trace menu too." + Self.setUpForPrograms + " Trace 1 is always set to Live because Peak hold reads "
              + "it.")
        }
        .padding(.top, 14)
      }
    }
  }

  /// The analyzer connected, as the app knows it (nothing asked for this page), and the hardware on its input. Nothing
  /// here is recommended: Reset, the check at launch and programs' set-ups leave the pad alone, and the analyzer's other
  /// settings are Recommended Setup's and its own.
  private var device: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let model = input.model {
        info("Model", model, help: "As the tinySA says it (CONFIG › VERSION)")
      }
      if let firmware = input.firmware {
        info("Firmware", firmware, help: "The tinySA's firmware version (CONFIG › VERSION)")
      }
      info("Connection", input.connection)
      if input.connection != AnalyzerInput.notConnected {
        info(
          "RBW", input.rbw.map(AnalyzerInput.rbwText) ?? "Not read yet",
          help: "The resolution bandwidth in use, AUTO's choice too (RBW in the tinySA's left panel)")
        info(
          "Sweep time", input.sweepTime.map(AnalyzerInput.sweepText) ?? "Not read yet",
          help: "How long a sweep takes (Scan in the tinySA's left panel)")
        info(
          "Attenuation", input.attenuation.map(AnalyzerInput.attenuationText) ?? "Not read yet",
          help: "As the tinySA's left panel shows it (LEVEL › ATTENUATE). Recommended Setup sets it.")
      }
      inputPad
    }
  }

  /// A row that says something of the analyzer, not a setting: its value in the secondary ink, selectable.
  private func info(_ label: String, _ value: String, help: String? = nil) -> some View {
    SettingRow(label, help: help) {
      Text(value)
        .foregroundStyle(Color(nsColor: Look.secondary))
        .monospacedDigit()
        .textSelection(.enabled)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
  }

  /// The pad on the tinySA's input, as its EXT GAIN: chosen here, it's set on the tinySA itself, so its own levels,
  /// markers and everything read from them are at the antenna.
  private var inputPad: some View {
    let current = input.externalGain.map(AnalyzerInput.padTenths)
    var values = AnalyzerInput.pads
    if let current, !values.contains(current) { values = (values + [current]).sorted() }
    let choices =
      (current == nil ? [PopupChoice(Int.min, input.available ? "Not read yet" : "No tinySA")] : [])
      + values.map { PopupChoice($0, AnalyzerInput.padName($0)) }
    return popup(
      "Input pad",
      Binding(get: { current ?? Int.min }, set: { tenths in if tenths != Int.min { input.set(-Double(tenths) / 10) } }),
      choices,
      help: "The attenuator on the tinySA's input, if you use one. It sets the tinySA's own EXT GAIN (LEVEL › EXT GAIN) "
        + "to minus the pad, so the tinySA, its markers, the labels" + Self.levelsElsewhere + " all "
        + "show levels at the antenna. Reset and Recommended Setup leave it as it is.",
      enabled: input.available && current != nil)
  }

  private func setupToggle(_ item: AnalyzerSetup.Item, _ isOn: Binding<Bool>) -> some View {
    toggle(item.title, isOn, help: item.help)
  }

  /// How far back a recording starts, how far back the editor can take it, and how long it runs.
  private var recording: some View {
    let kept = keepRecent ? min(max(keepRecentSeconds, 5), Int(FrameRecorder.longestAllowed)) : 0
    let keptChoices = Set(Self.keptChoices + (kept > 0 ? [kept] : [])).sorted()
    let leadIns = Self.leadInChoices.filter { $0 <= kept }
    return VStack(alignment: .leading, spacing: 0) {
      popup(
        "Instant replay memory",
        Binding(
          get: { kept },
          set: { seconds in
            keepRecent = seconds > 0
            if seconds > 0 { keepRecentSeconds = seconds }
          }),
        [PopupChoice(0, "Off")] + keptChoices.map { PopupChoice($0, "Last \(Self.spoken($0))") },
        help: "Keeps the most recent frames, in memory only. A recording can start before you press Record (⌘R), and "
          + "the editor can move its start earlier.")
      popup(
        "Start recording",
        Binding(get: { leadIns.last { $0 <= recordLeadIn } ?? 0 }, set: { recordLeadIn = $0 }),
        leadIns.map { PopupChoice($0, $0 == 0 ? "Immediately" : "\(Self.spoken($0)) early") },
        help: "Starts a recording this long before you press Record, from what's kept in memory",
        enabled: kept > 0)
      popup(
        "Stop recording after",
        Binding(
          get: { Self.longestChoices.last { $0 <= recordLongest } ?? Self.longestChoices[0] },
          set: { recordLongest = $0 }),
        Self.longestChoices.map { PopupChoice($0, Self.spoken($0)) },
        help: "Stops a recording that has run this long. To save without the editor, Option-click Stop (⌥⌘R).")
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


/// Settings' sections, each a page: the list at the window's left names them.
enum SettingsSection: String, CaseIterable, Identifiable {
  case appearance, recording, gifs, peaks, sounds, setup, device, bands, clicks

  var id: String { rawValue }

  var name: String {
    switch self {
    case .recording: "Recording"
    case .gifs: "GIFs"
    case .peaks: "Peaks"
    case .sounds: "Peak Sounds"
    case .setup: "Recommended Setup"
    case .device: "Device"
    case .bands: "Bands"
    case .clicks: "Clicks"
    case .appearance: "Appearance"
    }
  }

  var icon: LineIcon {
    switch self {
    case .recording: .record
    case .gifs: .film
    case .peaks: .peaks
    case .sounds: .speaker
    case .setup: .sliders
    case .device: .analyzer
    case .bands: .band
    case .clicks: .cursor
    case .appearance: .sidebar
    }
  }
}

/// A volume slider's sound as it's moved: a level held for a second plays, the button still down, and moving on stops
/// it and waits again; let go, it plays, unless that level has just played from a pause and still rings. One at a
/// time, on Settings' own voice.
@MainActor
final class VolumePreview {
  static let enter = VolumePreview()
  static let leave = VolumePreview()
  /// How long a level is held before it plays.
  static let pause: TimeInterval = 1

  private var level: Int?
  private var timer: Timer?
  /// The level played from a pause, and till when it rings.
  private var played: (level: Int, until: TimeInterval)?
  /// Stops the sound playing (tests note it instead).
  var stop: () -> Void = { PeakSounds.shared.stopPreview() }
  var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

  /// The slider taken at `level`.
  func began(at level: Int) {
    self.level = level
    played = nil
  }

  /// Moved to another level: the one playing stops, and a second's wait begins again.
  func moved(to level: Int, play: @escaping () -> TimeInterval?) {
    guard level != self.level else { return }
    self.level = level
    timer?.invalidate()
    if let played, now() < played.until { stop() }
    played = nil
    // In the event-tracking mode too: while the slider has the mouse the run loop runs in it, and a timer of the
    // default mode waited for the button to come up.
    let timer = Timer(timeInterval: Self.pause, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.paused(play: play) }
    }
    RunLoop.main.add(timer, forMode: .common)
    RunLoop.main.add(timer, forMode: .eventTracking)
    self.timer = timer
  }

  private func paused(play: () -> TimeInterval?) {
    timer = nil
    guard let level else { return }
    played = (level, now() + (play() ?? 0))
  }

  /// Let go at `level`: it plays, unless it has just played from a pause and still rings.
  func released(at level: Int, play: () -> TimeInterval?) {
    timer?.invalidate()
    timer = nil
    defer { (self.level, played) = (nil, nil) }
    if let played, played.level == level, now() < played.until { return }
    play()
  }

  #if DEBUG
    /// Whether a level waits to play (the tests), and the wait ends now.
    var waiting: Bool { timer != nil }
    func pauseEnds() { timer?.fire() }
  #endif
}

/// The section Settings shows.
final class SettingsChoice: ObservableObject {
  /// The first, Appearance, as Settings opens.
  @Published var section = SettingsSection.allCases[0]
  /// The view that takes the list's keys, once the window has made it.
  weak var keys: SectionKeysView?
  /// A row to scroll to, by its id, once the section shows (`SettingsWindow.showSounds`).
  @Published var scrollTo: String?
  /// Whether the list has the keyboard (its view the first responder of the window in front): the chosen row is
  /// filled in the theme colour then, and in the grey of a row out of reach otherwise, as the Mac's lists do.
  @Published var listHasKeyboard = false

  /// Gives the list of sections the keyboard, as the window opens and as a row is clicked.
  @discardableResult func focusList() -> Bool {
    guard let keys, let window = keys.window else { return false }
    return window.makeFirstResponder(keys)
  }
}

/// Where a key takes the list of sections.
enum SectionMove: Equatable {
  case up, down, first, last

  /// The move for a key as the system's lists take it: ↑ and ↓ a row, ⌥↑ and ⌥↓ the first and the last, Home and
  /// End those too, since this list has nothing to scroll. Nil for any other key, and for an arrow with ⌘ or ⌃,
  /// which a list leaves alone.
  init?(key: NSEvent.SpecialKey?, modifiers: NSEvent.ModifierFlags) {
    let held = modifiers.intersection([.command, .control, .option])
    switch (key, held) {
    case (.upArrow?, []): self = .up
    case (.downArrow?, []): self = .down
    case (.upArrow?, .option), (.home?, []): self = .first
    case (.downArrow?, .option), (.end?, []): self = .last
    default: return nil
    }
  }
}

extension SettingsSection {
  /// The section a move leads to: the one above or below, the first or the last. At an end it stays, with no
  /// going round, as the system's lists do.
  func moved(_ move: SectionMove) -> SettingsSection {
    let all = SettingsSection.allCases
    guard let index = all.firstIndex(of: self) else { return self }
    switch move {
    case .up: return all[max(index - 1, 0)]
    case .down: return all[min(index + 1, all.count - 1)]
    case .first: return all[0]
    case .last: return all[all.count - 1]
    }
  }
}

/// The list of sections as the keyboard has it: one view behind the rows that takes the keyboard, so the list is
/// one stop among the window's controls, whatever the Mac's keyboard navigation setting, as a list is. The rows
/// stay buttons for the pointer and for VoiceOver.
final class SectionKeysView: NSView {
  var choice: SettingsChoice?

  override var acceptsFirstResponder: Bool { true }
  override var canBecomeKeyView: Bool { true }

  override func becomeFirstResponder() -> Bool {
    defer { DispatchQueue.main.async { [weak self] in self?.sayKeyboard() } }
    return super.becomeFirstResponder()
  }

  override func resignFirstResponder() -> Bool {
    defer { DispatchQueue.main.async { [weak self] in self?.sayKeyboard() } }
    return super.resignFirstResponder()
  }

  private var watching: [NSObjectProtocol] = []

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    watching.forEach(NotificationCenter.default.removeObserver)
    watching = []
    guard let window else { return }
    for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
      watching.append(
        NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.sayKeyboard() }
        })
    }
    sayKeyboard()
  }

  /// Tells the choice whether the list has the keyboard now.
  func sayKeyboard() {
    let has = window.map { $0.isKeyWindow && $0.firstResponder === self } ?? false
    if choice?.listHasKeyboard != has { choice?.listHasKeyboard = has }
  }

  /// An arrow moves the section shown. Every other key goes on, so Tab leaves for the page's controls.
  override func keyDown(with event: NSEvent) {
    guard let choice, let move = SectionMove(key: event.specialKey, modifiers: event.modifierFlags) else {
      return super.keyDown(with: event)
    }
    let next = choice.section.moved(move)
    guard next != choice.section else { return }
    choice.section = next
    NSAccessibility.post(element: self, notification: .valueChanged)
  }

  // VoiceOver follows the keyboard: with the list focused it says the list and the section shown, and the new
  // section as an arrow changes it.
  override func isAccessibilityElement() -> Bool { true }
  override func accessibilityRole() -> NSAccessibility.Role? { .list }
  override func accessibilityLabel() -> String? { "Settings sections" }
  override func accessibilityValue() -> Any? { choice?.section.name }
}

private struct SectionKeys: NSViewRepresentable {
  var choice: SettingsChoice

  func makeNSView(context: Context) -> SectionKeysView {
    let view = SectionKeysView()
    view.choice = choice
    choice.keys = view
    return view
  }

  func updateNSView(_ view: SectionKeysView, context: Context) {
    view.choice = choice
    choice.keys = view
  }
}

/// A section's row in the list: its icon and name, filled while it's the one shown, lighter under the pointer.
private struct SectionRow: View {
  var section: SettingsSection
  var chosen: Bool
  /// The list has the keyboard: the chosen row in the theme colour, else in the grey of a row out of reach.
  var keyboard: Bool
  var choose: () -> Void
  @State private var hovering = false
  /// The chosen row is filled in the theme colour: given to its style, which is drawn again only when what it's
  /// given changes (it kept the colour before until the page was drawn again).
  @AppStorage(Preferences.Key.themeColor, store: Preferences.defaults)
    private var themeColor = ThemeColor.macOS.rawValue

  var body: some View {
    Button(action: choose) {
      HStack(spacing: 8) {
        Image(section.icon, size: 18)
        Text(section.name).lineLimit(1)
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 8)
      .frame(height: 30)
    }
    .buttonStyle(Fill(chosen: chosen, keyboard: keyboard, hovering: hovering, themeColor: themeColor))
    // Not a stop of its own with the Mac's keyboard navigation on: the list is one stop, its arrows choose.
    .focusable(false)
    .onHover { hovering = $0 }
    .accessibilityAddTraits(chosen ? .isSelected : [])
  }

  private struct Fill: ButtonStyle {
    var chosen: Bool
    var keyboard: Bool
    var hovering: Bool
    /// The theme colour's choice: only so a change of it draws the row again.
    var themeColor: String

    func makeBody(configuration: Configuration) -> some View {
      let lit = chosen && keyboard
      let colour =
        lit
        ? Look.selectionFill(hovering: hovering, pressed: configuration.isPressed)
        : chosen
          ? (configuration.isPressed ? Look.pressed : hovering ? Look.onHover : Look.on)
          : configuration.isPressed ? Look.pressed : hovering ? Look.hover : .clear
      return configuration.label
        .foregroundStyle(lit ? Color(nsColor: Look.onSelection) : Color(nsColor: Look.text))
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: colour)))
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }
  }
}

/// A setting: its name at the left, its control at the right, a line under it.
private struct SettingRow<Control: View>: View {
  var label: String
  var help: String?
  var enabled: Bool
  /// The label on one line whatever the width, its control giving way: "Ref level hold" stood a letter a line beside
  /// its pop-up's longest choice in a window 640 points wide (up to 1.9.0).
  var wholeLabel: Bool
  @ViewBuilder var control: () -> Control

  init(
    _ label: String, help: String? = nil, enabled: Bool = true, wholeLabel: Bool = false,
    @ViewBuilder control: @escaping () -> Control
  ) {
    self.label = label
    self.help = help
    self.enabled = enabled
    self.wholeLabel = wholeLabel
    self.control = control
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Text(label).opacity(enabled ? 1 : Double(Look.dimmed) + 0.15)
          .lineLimit(wholeLabel ? 1 : nil).layoutPriority(wholeLabel ? 1 : 0)
        Spacer(minLength: 0)
        control()
      }
      .frame(minHeight: 42)
      Hairline()
    }
    .modifier(Help(help))
  }

  private struct Help: ViewModifier {
    var text: String?
    init(_ text: String?) { self.text = text }

    func body(content: Content) -> some View {
      if let text { content.help(text) } else { content }
    }
  }
}

/// A tooltip where there's one to show.
private struct Tip: ViewModifier {
  var text: String?
  init(_ text: String?) { self.text = text }

  func body(content: Content) -> some View {
    if let text { content.help(text) } else { content }
  }
}

/// A popup's choice: a value with its name and, for a colour, its dot; or a line between choices.
struct PopupChoice<Value: Hashable> {
  var value: Value?
  var title: String
  var image: NSImage?

  init(_ value: Value, _ title: String, image: NSImage? = nil) {
    self.value = value
    self.title = title
    self.image = image
  }

  private init(title: String = "") { self.title = title }

  static var divider: PopupChoice { PopupChoice() }
  /// A list's section header: its name, not a choice.
  static func header(_ title: String) -> PopupChoice { PopupChoice(title: title) }
  var isHeader: Bool { value == nil && !title.isEmpty }
}

/// A control that stands filled at rest, as Settings' popups and buttons do: more filled under the pointer, most while
/// pressed or while its menu is open.
struct FilledControlStyle: ButtonStyle {
  var hovering: Bool
  var held = false
  var height: CGFloat = 28
  @Environment(\.isEnabled) private var enabled

  func makeBody(configuration: Configuration) -> some View {
    let corner = Look.corner(height: height)
    configuration.label
      .frame(height: height)
      .background(
        RoundedRectangle(cornerRadius: corner)
          .fill(
            Color(
              nsColor: configuration.isPressed || held
                ? Look.pressed : hovering && enabled ? Look.onHover : Look.button)))
      .contentShape(RoundedRectangle(cornerRadius: corner))
      .opacity(enabled ? 1 : Double(Look.dimmed) + 0.15)
  }
}

/// A popup in Settings: its choice's name and a chevron, and its menu of choices in the window's look, the chosen one
/// checked.
struct SettingPopup<Value: Hashable>: View {
  var name: String
  var choices: [PopupChoice<Value>]
  @Binding var selection: Value
  /// Told of each choice as the pointer or the keyboard highlights it in the open menu (a sound plays it).
  var highlighted: ((Value?) -> Void)?
  @State private var hovering = false
  @State private var open = false
  @State private var anchor = MenuAnchor.Box()

  init(
    name: String, choices: [PopupChoice<Value>], selection: Binding<Value>, highlighted: ((Value?) -> Void)? = nil
  ) {
    self.name = name
    self.choices = choices
    _selection = selection
    self.highlighted = highlighted
  }

  private var chosen: PopupChoice<Value>? { choices.first { $0.value == selection } }

  var body: some View {
    Button {
      showMenu()
    } label: {
      HStack(spacing: 6) {
        // Made again with each picture: a swatch drawn in the theme colour kept the colour it first had.
        if let image = chosen?.image { Image(nsImage: image).id(ObjectIdentifier(image)) }
        Text(chosen?.title ?? "").lineLimit(1)
        Image(.chevronDown, size: 10).foregroundStyle(Color(nsColor: Look.secondary))
      }
      .padding(.leading, 10)
      .padding(.trailing, 8)
      .fixedSize(horizontal: false, vertical: true)  // its choice cut short with "…" where its row has no room
    }
    .buttonStyle(FilledControlStyle(hovering: hovering, held: open))
    .background(MenuAnchor(box: anchor))
    .onHover { hovering = $0 }
    .accessibilityLabel(name)
    .accessibilityValue(chosen?.title ?? "")
  }

  private func showMenu() {
    guard let view = anchor.view else { return }
    let target = MenuTarget()
    let menu = Self.menu(choices, chosen: selection, target: target)
    target.chosen = { k in
      if let value = choices[k].value { selection = value }
    }
    open = true
    let watcher = highlighted.map { told in
      HighlightWatcher { tag in told(tag.flatMap { choices.indices.contains($0) ? choices[$0].value : nil }) }
    }
    menu.delegate = watcher
    MenuLook.adopt(menu)
    withExtendedLifetime(watcher) {
      menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 4 : -4), in: view)
    }
    open = false
  }

  /// The popup's menu: a row a choice, the chosen one checked.
  static func menu(_ choices: [PopupChoice<Value>], chosen: Value, target: MenuTarget) -> NSMenu {
    let menu = NSMenu()
    for (k, choice) in choices.enumerated() {
      guard let value = choice.value else {
        if choice.isHeader {
          menu.addItem(MenuLook.header(choice.title))
        } else {
          menu.addItem(.separator())
        }
        continue
      }
      let item = NSMenuItem(title: choice.title, action: #selector(MenuTarget.chose(_:)), keyEquivalent: "")
      item.target = target
      item.tag = k
      item.image = choice.image
      // A colour's dot shows in macOS 27's menus too, which hide items' pictures unless they ask.
      #if compiler(>=6.4)
        if #available(macOS 27.0, *), choice.image != nil { item.preferredImageVisibility = .visible }
      #endif
      item.state = value == chosen ? .on : .off
      menu.addItem(item)
    }
    return menu
  }
}

/// Less and more, side by side in one filled control: a step down, a step up.
struct SettingStepper: View {
  @Binding var value: Int
  var range: ClosedRange<Int>

  var body: some View {
    HStack(spacing: 0) {
      StepButton(icon: .minus) { value = max(range.lowerBound, value - 1) }.disabled(value <= range.lowerBound)
      Rectangle().fill(Color(nsColor: Look.hairline)).frame(width: 1, height: 14)
      StepButton(icon: .plus) { value = min(range.upperBound, value + 1) }.disabled(value >= range.upperBound)
    }
    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: Look.button)))
  }

  private struct StepButton: View {
    var icon: LineIcon
    var action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
      Button(action: action) {
        Image(icon, size: 14)
          .frame(width: 30, height: 28)
          .contentShape(Rectangle())
      }
      .buttonStyle(Pressed(hovering: hovering && enabled))
      .opacity(enabled ? 1 : Double(Look.dimmed))
      .onHover { hovering = $0 }
    }
  }

  private struct Pressed: ButtonStyle {
    var hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
      configuration.label.background(
        RoundedRectangle(cornerRadius: 8)
          .fill(Color(nsColor: configuration.isPressed ? Look.pressed : hovering ? Look.hover : .clear)))
    }
  }
}

/// A button with words, filled at rest.
/// An open menu's highlighted item, by its tag (nil for none): a pop-up's choice under the pointer.
final class HighlightWatcher: NSObject, NSMenuDelegate {
  let told: (Int?) -> Void
  init(_ told: @escaping (Int?) -> Void) { self.told = told }
  func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) { told(item.map(\.tag)) }
}

/// A choice of a few, side by side, in the app's own look: on a filled track, the chosen one in the theme colour (in
/// the window in front, else the grey of what's on behind), each other filling more under the pointer and while
/// pressed. Every choice is as wide as the widest, as the system's segments are, or with `fills` as wide as the room
/// given shared out, and as tall as the control size says. A choice's tooltip says what it is, where it has one.
struct SettingSegments<Value: Hashable>: View {
  var name: String
  var choices: [(value: Value, title: String, help: String?)]
  @Binding var selection: Value
  var fills = false
  @State private var hovered: Value?
  @Environment(\.isEnabled) private var enabled
  @Environment(\.controlSize) private var size
  @Environment(\.controlActiveState) private var active

  /// A choice's height and words for the control size: the system's segmented control's.
  private var metrics: (height: CGFloat, font: NSFont) {
    switch size {
    case .mini: (14, .systemFont(ofSize: NSFont.systemFontSize(for: .mini)))
    case .small: (16, .systemFont(ofSize: NSFont.systemFontSize(for: .small)))
    case .large: (24, .systemFont(ofSize: NSFont.systemFontSize(for: .large)))
    default: (20, .systemFont(ofSize: NSFont.systemFontSize))
    }
  }

  var body: some View {
    let (height, font) = metrics
    let inFront = active != .inactive
    let width = ceil(choices.map { ($0.title as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0) + 20
    HStack(spacing: 2) {
      ForEach(choices, id: \.value) { choice in
        let chosen = choice.value == selection
        Button {
          selection = choice.value
        } label: {
          Text(choice.title)
            .font(Font(font))
            .lineLimit(1)
            .frame(minWidth: width, maxWidth: fills ? .infinity : width, minHeight: height, maxHeight: height)
            .foregroundStyle(Color(nsColor: chosen && inFront ? Look.onAccent : Look.text))
        }
        .buttonStyle(SegmentStyle(chosen: chosen, inFront: inFront, hovering: hovered == choice.value))
        .onHover { hovered = $0 ? choice.value : (hovered == choice.value ? nil : hovered) }
        .help(choice.help ?? "")
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(chosen ? [.isSelected] : [])
      }
    }
    .padding(2)
    .background(
      RoundedRectangle(cornerRadius: Look.corner(height: height + 4)).fill(Color(nsColor: Look.button)))
    .fixedSize(horizontal: !fills, vertical: true)
    .opacity(enabled ? 1 : Double(Look.dimmed) + 0.15)
    .accessibilityElement(children: .contain)
    .accessibilityLabel(name)
  }

  private struct SegmentStyle: ButtonStyle {
    var chosen: Bool
    var inFront: Bool
    var hovering: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
      let pressed = configuration.isPressed
      let hovering = hovering && enabled
      // Chosen, in the theme colour in the window in front and the grey of what's on behind.
      let fill: NSColor =
        chosen && inFront
        ? Look.accentFill(hovering: hovering, pressed: pressed)
        : pressed ? Look.pressed : hovering ? Look.onHover : chosen ? Look.on : .clear
      return configuration.label
        .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: fill)))
        .contentShape(RoundedRectangle(cornerRadius: 5))
    }
  }
}

/// A choice of a few as segments: the app's own (`SettingSegments`) in its own look, where the system's chosen segment
/// is white or grey whatever the theme colour, and the system's segmented picker in macOS 26's look, which fills the
/// chosen one with the accent itself. Either fills the width it's given, as the system's does. `tinted` gives the
/// system's the theme colour chosen in Settings (`ThemeTint`).
struct ChoiceSegments<Value: Hashable>: View {
  var name: String
  var choices: [(value: Value, title: String)]
  @Binding var selection: Value
  var tinted = false

  var body: some View {
    if ToolbarLook.glass {
      // A tint of its own only when asked: one put on the window's choices around it stays in force otherwise.
      if tinted { picker.modifier(ThemeTint()) } else { picker }
    } else {
      SettingSegments(
        name: name, choices: choices.map { ($0.value, $0.title, nil) }, selection: $selection, fills: true)
    }
  }

  private var picker: some View {
    Picker(name, selection: $selection) {
      ForEach(choices, id: \.value) { choice in Text(choice.title).tag(choice.value) }
    }
    .pickerStyle(.segmented)
    .labelsHidden()
  }
}

/// A button with the play icon, filled as Settings' buttons are: plays a sound.
struct PlayButton: View {
  var name: String
  var action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(.play, size: 12).frame(width: 28)
    }
    .buttonStyle(FilledControlStyle(hovering: hovering))
    .onHover { hovering = $0 }
    .accessibilityLabel(name)
    .help("Plays the sound chosen")
  }
}

struct LookButton: View {
  var title: String
  var action: () -> Void
  @State private var hovering = false

  init(_ title: String, action: @escaping () -> Void) {
    self.title = title
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      Text(title).lineLimit(1).padding(.horizontal, 12).fixedSize()
    }
    .buttonStyle(FilledControlStyle(hovering: hovering))
    .onHover { hovering = $0 }
  }
}

/// The Settings window, made when first opened.
@MainActor
final class SettingsWindow {
  static let shared = SettingsWindow()
  private var window: NSWindow?
  /// The section it shows.
  let choice = SettingsChoice()

  /// Settings › Peak Sounds (Peaks › Edit Sounds…).
  func showSounds() {
    choice.section = .sounds
    show()
  }

  /// Shows the window with the keyboard in its list of sections, as System Settings opens.
  func show() {
    let window = make()
    window.makeKeyAndOrderFront(nil)
    focusList(of: window)
  }

  /// Gives the list the keyboard: at once where the window has made its views, else as soon as it has.
  func focusList(of window: NSWindow) {
    window.contentView?.layoutSubtreeIfNeeded()
    if let keys = choice.keys { window.initialFirstResponder = keys }
    guard !choice.focusList() else { return }
    DispatchQueue.main.async { [choice] in
      if let keys = choice.keys { window.initialFirstResponder = keys }
      choice.focusList()
    }
  }

  /// The window, made when first asked for, not yet shown: its sections' list down its left side to the top, under
  /// the window's buttons, the title bar one surface with the rest.
  /// `screen`: the room for windows of the screen it opens on (the main screen's when nil; tests say).
  func make(on screen: NSRect? = nil) -> NSWindow {
    if let window { return window }
    let host = NSHostingController(rootView: SettingsView(choice: choice))
    #if DEBUG
      // Drawn as the key window for the showcase's pictures (`InFrontWindow`).
      let window =
        Showcase.settingsAsked
        ? InFrontWindow(contentViewController: host) : ThemedWindow(contentViewController: host)
    #else
      let window = ThemedWindow(contentViewController: host)
    #endif
    window.title = "\(Edition.name) Settings"
    // Resizable and scrolling: a section can be taller than a small display.
    window.styleMask = [.titled, .closable, .resizable, .fullSizeContentView]
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.backgroundColor = Look.window
    window.isReleasedWhenClosed = false
    // Tall enough that no section scrolls, on a screen that has the room. On a shorter one, as tall as fits with
    // room above and below, and the taller sections scroll.
    let visible = screen ?? NSScreen.main?.visibleFrame
    let tallest = SettingsView.heights().values.max() ?? 580
    let height = Self.openingHeight(tallest: tallest, visible: visible?.height)
    window.setContentSize(NSSize(width: SettingsView.openingWidth, height: height))
    window.center()
    if let visible { window.setFrameOrigin(Self.placed(window.frame, in: visible).origin) }
    self.window = window
    return window
  }

  /// The room left between the window and its screen's top and bottom, where the screen is too short for it.
  nonisolated static let margin: CGFloat = 24

  /// The window's height as it opens: the tallest section's (`tallest`), on a screen whose room for windows
  /// (`visible` points tall) fits it with `margin` above and below; else as tall as fits so. Never under the least
  /// height the window takes.
  nonisolated static func openingHeight(tallest: CGFloat, visible: CGFloat?) -> CGFloat {
    let wanted = max(tallest, SettingsView.leastHeight)
    guard let visible else { return wanted }
    return max(SettingsView.leastHeight, min(wanted, visible - 2 * margin))
  }

  /// `frame` where it is across, moved up or down as far as it takes to keep `margin` between it and the top and
  /// the bottom of `visible`, a screen's room for windows; in the middle of it where it's too tall for both.
  nonisolated static func placed(_ frame: NSRect, in visible: NSRect) -> NSRect {
    var frame = frame
    let (low, high) = (visible.minY + margin, visible.maxY - margin - frame.height)
    frame.origin.y = low <= high ? min(max(frame.origin.y, low), high) : visible.midY - frame.height / 2
    frame.origin.x = min(max(frame.origin.x, visible.minX), max(visible.minX, visible.maxX - frame.width))
    return frame
  }
}
