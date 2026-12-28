import AppKit
import SwiftUI
import TinySAKit
import UniformTypeIdentifiers

/// The editor Stop opens, in a window of its own: the whole recording, the seconds kept from before Record included,
/// with the part the GIF keeps between two yellow handles. It starts as Stop & Save would save it (from the lead-in set
/// in Settings before Record, to Stop); a handle dragged back takes in more of the seconds before, either one dragged
/// in trims. The picture shows the frame at the playhead as the GIF will, strip and all, as large as the window lets
/// it, and follows a handle while it moves; Play plays the part kept in a loop, as the GIF will. Beside it: the GIF's
/// choices, in two columns only where one would have to scroll and the window is wide enough, or under it where the
/// window is tall; at the top right
/// its estimated size, always in view; at the bottom, the folder the GIF is saved in, kept for the next.
struct RecordingEditor: View {
  enum Action { case save, copy }

  @ObservedObject var model: TrimModel
  /// The pictures of the GIF's themes.
  @ObservedObject private var artwork = ThemeArtwork.shared
  /// Why the recording stopped by itself, when it did.
  let note: String?
  let done: (Action?) -> Void

  @StateObject private var stills = StillCache()
  @StateObject private var estimate = SizeEstimate()
  @FocusState private var typingFolder: Bool
  @State private var folderDropping = false
  /// Where the choices go: beside the picture, or under it.
  @State private var arrangement = Arrangement.beside
  /// The choices' height under the picture as last laid out there, and a guess before.
  @State private var belowHeight: CGFloat = 260
  /// The choices' height in one column beside the picture, measured even while they show in two, and a guess before.
  @State private var oneColumnHeight: CGFloat = 640
  /// The room at each side of the picture and the choices beside it, which keeps the two together in the middle of a
  /// window wider than they need, as last laid out: for the header, which goes with them.
  @State private var headerInset: CGFloat = 0
  @Environment(\.displayScale) private var displayScale
  /// The window's and Settings' light or dark, for a GIF whose own isn't chosen here: the preview follows both.
  @Environment(\.colorScheme) private var colorScheme
  @AppStorage(Preferences.Key.gifTheme, store: Preferences.defaults) private var gifTheme = ""

  /// The column beside the picture, the window's smallest content, and what isn't the picture in its size.
  static let side: CGFloat = 250
  /// The column as two, side by side (each wide enough for Resolution's two sizes on a line).
  static let wideSide: CGFloat = 2 * 280 + 20
  /// The two columns' height, about: the taller of them, the peaks, the labels and playing.
  static let twoColumns: CGFloat = 340
  /// Each of those two columns (less the scroller's margin), and each column under the picture.
  static let columnWidth: CGFloat = (wideSide - 20 - 4) / 2
  /// The room between one group of choices and the next: more than within a group, so that each reads as its own.
  static let groupSpacing: CGFloat = 22
  static let smallest = CGSize(width: 760, height: 540)
  static let aroundPicture = CGSize(width: 20 + 20 + side + 20, height: 262)

  private var screen: (width: Int, height: Int) {
    (model.clip.frames.last?.width ?? 480, model.clip.frames.last?.height ?? 320)
  }

  /// How the GIF is made: the editor's choices (`GIFChoices`), kept for the next GIF once this one is saved or copied.
  private var options: GIFOptions { model.choices.options(hasPeaks: model.clip.hasPeaks) }

  /// The GIF's peaks shown at all: the recording has them, and None isn't chosen.
  private var peaksShown: Bool { model.clip.hasPeaks && model.choices.peaks != .none }

  /// The strip's rows under the screen, at the screen's own size.
  private var captionRows: Int { options.hasCaption ? 16 : 0 }

  /// The column beside the picture, one or two wide; and the estimated size's room above it (above the picture's
  /// right where the choices are under it).
  private var sideWidth: CGFloat { arrangement == .besideInTwo ? Self.wideSide : Self.side }

  /// Where the choices go.
  enum Arrangement: Equatable {
    /// Beside the picture, in a column.
    case beside
    /// Beside it, in two columns.
    case besideInTwo
    /// Under it, in columns side by side.
    case below
  }

  var body: some View {
    let _ = (colorScheme, gifTheme)
    VStack(alignment: .leading, spacing: 14) {
      header
      GeometryReader { area in
        Group {
          if arrangement == .below {
            // The picture's room only as tall as the picture, so that the choices come right under it.
            let rows = CGFloat(screen.height + captionRows)
            let fit = min(area.size.width / CGFloat(screen.width), (area.size.height - belowHeight - 20) / rows)
            VStack(alignment: .leading, spacing: 20) {
              preview()
                .frame(height: max(rows * Self.crisp(max(fit, 0), displayScale: displayScale), 1))
              below
                .modifier(ThemeTint())  // the choices in the theme colour: the bottom bar's plain buttons not
                .fixedSize(horizontal: false, vertical: true)
                .background(
                  GeometryReader { block in
                    Color.clear
                      .onAppear { belowHeight = block.size.height }
                      .onChange(of: block.size.height) { belowHeight = $0 }
                  })
              Spacer(minLength: 0)
            }
          } else {
            // The picture and the choices together in the middle: the picture as large as it is with all the room
            // beside the choices, the room it leaves split between the two sides.
            let inset = besideInset(area.size)
            HStack(alignment: .top, spacing: 20) {
              preview(inset: inset)
              ScrollView(.vertical) {
                side
                  .modifier(ThemeTint())
              }
              .frame(width: sideWidth)
            }
            .padding(.horizontal, inset)
          }
        }
        .onAppear {
          arrange(area.size)
          headerInset = arrangement == .below ? 0 : besideInset(area.size)
        }
        .onChange(of: area.size) { arrange($0) }
        .onChange(of: arrangement == .below ? 0 : besideInset(area.size)) { headerInset = $0 }
        .onChange(of: belowHeight) { _ in arrange(area.size) }
        .onChange(of: oneColumnHeight) { _ in arrange(area.size) }
        .onChange(of: captionRows) { _ in arrange(area.size) }
      }
      VStack(spacing: 8) {
        TrimStrip(model: model, theme: options.theme)
        transport
      }
      bottomBar
    }
    .padding(20)
    .frame(
      minWidth: Self.smallest.width, maxWidth: .infinity, minHeight: Self.smallest.height, maxHeight: .infinity,
      alignment: .topLeading
    )
    .background(KeyCatcher(model: model))
    .task(id: estimateKey) {
      estimate.update(model.clip, trim: model.trim, options: options, hold: model.hold, size: estimateKey.size) {
        model.gifRoom = $0
        model.gifLayoutRoom = $1
      }
    }
    .task(id: holdKey) { model.makeHeldPeaks(wanted: options.peaks != nil) }
    .onDisappear {
      estimate.cancel()
      model.pause()
    }
    .alert("Delete the recording?", isPresented: $model.confirmingDelete) {
      Button("Delete", role: .destructive) { done(nil) }
      Button("Keep Editing", role: .cancel) {}
    } message: {
      Text("The recording hasn't been saved. You can't undo this action.")
    }
  }

  /// At the left, how to trim, and under it in gray why the recording stopped (where it stopped by itself) and how far
  /// before Record it goes: two lines across from the estimated size's two, more where the window is narrow. At the
  /// right, above the choices, the GIF's estimated size.
  private var header: some View {
    HStack(alignment: .center, spacing: 20) {
      VStack(alignment: .leading, spacing: 4) {
        Text(Self.howToTrim)
          .fixedSize(horizontal: false, vertical: true)
        if let about = Self.about(note: note, before: model.began.timeIntervalSince(model.clip.start)) {
          Text(about)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .font(.callout)
      .frame(maxWidth: .infinity, alignment: .leading)
      sizeEstimate
        .frame(width: sideWidth, alignment: .leading)
    }
    // Over the picture and the choices wherever they are, in the middle of a wide window too.
    .padding(.horizontal, arrangement == .below ? 0 : headerInset)
  }

  /// The GIF's estimated size in large type, "Estimated GIF size" beside it: green under 2 MB, orange from 2 MB, red
  /// from 10 MB. Above the choices rather than among them, it stays in view however far they're scrolled.
  private var sizeEstimate: some View {
    HStack(alignment: .center, spacing: 10) {
      Group {
        if let bytes = estimate.bytes {
          Text(GIFController.size(bytes))
            .font(.system(size: 30, weight: .semibold, design: .rounded))
            .foregroundStyle(Self.sizeColor(bytes, light: colorScheme == .light))
            .help(
              "Green under 2 MB, orange from 2 MB, red from 10 MB. Many chats and sites don't accept files over "
                + "10 MB.")
        } else {
          ProgressView()
            .controlSize(.small)
        }
      }
      .fixedSize()
      // As tall with the size as with the spinner: a point taller with the spinner, the row moved the picture and the
      // choices by it each time the size was worked out again.
      .frame(height: 36)
      Text("Estimated\nGIF size")
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize()
    }
    .accessibilityElement(children: .combine)
  }

  /// The choices put where the picture is largest, in the room for both.
  private func arrange(_ area: CGSize) {
    let pixels = CGSize(width: screen.width, height: screen.height + captionRows)
    let wanted = Self.arrangement(
      for: area, screen: pixels, below: belowHeight, column: oneColumnHeight, largest: 4 / max(displayScale, 1))
    if wanted != arrangement { arrangement = wanted }
  }

  /// Where the choices go in `area` (the room for the picture and them) for a screen of `screen` pixels, its strip
  /// included, with the choices `below` tall under the picture, `column` tall in one column beside it, and the picture
  /// at most `largest` points a pixel: under it where that shows the picture a twentieth larger or more than beside it
  /// (a window taller than it's wide); else beside it, in one column where that fits the area's height, and in two only
  /// where one would scroll and two don't make the picture smaller than one does. The one column's height is the
  /// same in either, so the choice can't go back and forth; and two columns, by wrapping the header's words into more
  /// lines, only make the area shorter.
  static func arrangement(
    for area: CGSize, screen: CGSize, below: CGFloat, column: CGFloat, largest: CGFloat = .infinity
  ) -> Arrangement {
    guard screen.width > 0, screen.height > 0 else { return .beside }
    let byHeight = area.height / screen.height
    let beside = min((area.width - Self.side - 20) / screen.width, byHeight, largest)
    let under = min(area.width / screen.width, (area.height - below - 20) / screen.height, largest)
    if under > beside * 1.05 { return .below }
    guard column > area.height else { return .beside }
    // Within a point of the picture's width, as the window's first size for two columns can leave it (`firstSize`).
    return area.width - Self.wideSide - 20 + 1 >= byHeight * screen.width ? .besideInTwo : .beside
  }

  /// How to trim, in the words video editors use: QuickTime Player's yellow handles, and the In and Out points that
  /// I and O set in Final Cut Pro and Premiere Pro.
  static let howToTrim =
    "Drag the yellow handles to trim, or use ← and → to move the playhead and press I or O to set the In or Out "
    + "point."

  /// Why the recording stopped, where it stopped by itself, and how far before Record it goes (`before` seconds),
  /// whatever the trim; nil for neither.
  static func about(note: String?, before: TimeInterval) -> String? {
    let back = before >= 1 ? "You can set the In point up to \(TimeText.spoken(before)) before you pressed Record." : nil
    let words = [note, back].compactMap { $0 }
    return words.isEmpty ? nil : words.joined(separator: " ")
  }

  // MARK: The picture

  /// The frame at the playhead as the GIF shows it, strip and all, as large as fits: at a size where each of the
  /// screen's pixels is whole display pixels when that's near, drawn from a still made at least that sharp. Playing,
  /// it's the GIF's own moments (fewer at a faster speed with fewer frames a second), and its pause at the end. A
  /// click plays or pauses.
  private func preview(inset: CGFloat = 0) -> some View {
    GeometryReader { area in
      let room = model.labelRoom(options)
      let rows = screen.height + room + captionRows
      let shown = pointsAPixel(in: area.size)
      let exact = shown * displayScale
      let pixels = min(max(Int((exact - 0.01).rounded(.up)), 1), 4)
      var still = options
      let _ = still.scale = pixels
      let moment = model.shownMoment(options)
      let caption = model.clip.caption(
        at: moment, from: model.trim.start, to: model.trim.end, window: max(1, options.stepOfRecording),
        ended: model.pausing && options.pauseAtEnd > 1 || model.playedThrough && model.playhead >= model.trim.end)
      let image = stills.image(
        of: model.clip.frame(at: moment), caption: caption, options: still,
        peaks: still.peaks == nil ? nil : (model.heldPeaks ?? (freshWanted ? nil : model.clip))?.peaks(at: moment),
        playing: model.isPlaying, dragging: model.isDragging, window: model.clip.labels(at: moment),
        above: model.layoutRoom(options), room: room)
      let width = CGFloat(screen.width) * shown
      let height = CGFloat(rows) * shown
      // On whole display pixels, so a picture shown at its own pixels isn't blurred by half a pixel.
      let x = ((area.size.width - width) / 2 * displayScale).rounded(.down) / displayScale
      // The room counted with what's beside it in the middle of the window, which the picture would take were the
      // window narrower.
      let _ = model.pictureArea = (
        CGSize(width: area.size.width + 2 * inset, height: area.size.height), CGSize(width: width, height: height)
      )
      let _ = model.inTwoColumns = arrangement == .besideInTwo
      picture(image, width: width, height: height, whole: abs(exact - CGFloat(pixels)) < 0.01)
        .offset(x: x)
    }
  }

  /// Points a pixel of the screen takes in the picture's `room`: its rows, the labels' room and the strip's included.
  private func pointsAPixel(in room: CGSize) -> CGFloat {
    Self.pointsAPixel(in: room, pixels: shownPixels, displayScale: displayScale)
  }

  /// The picture's pixels: the screen's, with the labels' room above it and the strip under it.
  private var shownPixels: CGSize {
    CGSize(width: screen.width, height: screen.height + model.labelRoom(options) + captionRows)
  }

  static func pointsAPixel(in room: CGSize, pixels: CGSize, displayScale: CGFloat) -> CGFloat {
    crisp(min(room.width / pixels.width, room.height / pixels.height), displayScale: displayScale)
  }

  private func besideInset(_ area: CGSize) -> CGFloat {
    Self.besideInset(area, side: sideWidth, pixels: shownPixels, displayScale: displayScale)
  }

  /// The room at each side of the picture and the choices `side` wide beside it in `area`, for a picture of
  /// `pixels`: half of what the picture leaves of the room beside the choices, on whole display pixels and never
  /// more, so that the picture keeps its size.
  static func besideInset(_ area: CGSize, side: CGFloat, pixels: CGSize, displayScale: CGFloat) -> CGFloat {
    let room = CGSize(width: area.width - side - 20, height: area.height)
    let width = pixels.width * pointsAPixel(in: room, pixels: pixels, displayScale: displayScale)
    let scale = max(displayScale, 1)
    // A hundredth of a point short, so that the room left the picture is never a rounding less than its width.
    return max(((room.width - width - 0.02) / 2 * scale).rounded(.down) / scale, 0)
  }

  /// Points a pixel of the screen takes: as many as fit, or a few fewer where that shows each pixel as whole display
  /// pixels (every half point on a Retina display, every point elsewhere), and no more than four display pixels.
  static func crisp(_ fit: CGFloat, displayScale: CGFloat) -> CGFloat {
    let display = max(displayScale, 1)
    let fit = min(fit, 4 / display)
    guard fit >= 1 else { return max(fit, 0.25) }
    let whole = (fit * display).rounded(.down) / display
    return fit <= whole * 1.06 ? whole : fit
  }

  private func picture(_ image: CGImage?, width: CGFloat, height: CGFloat, whole: Bool) -> some View {
    let outside =
      model.playhead < model.trim.start
      ? "Before the GIF" : model.playhead > model.trim.end ? "After the GIF" : nil
    return Group {
      if let image {
        Image(decorative: image, scale: 1)
          .resizable()
          .interpolation(whole ? .none : .high)
      } else {
        Color(nsColor: options.theme == .light ? Frost.lightSheet : .black)
      }
    }
    .frame(width: width, height: height)
    .overlay(alignment: .topTrailing) {
      if model.workingOutPeaks, options.peaks != nil {
        Text("Working out the peaks…")
          .font(.caption.weight(.medium))
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .background(.thinMaterial, in: Capsule())
          .padding(6)
      }
    }
    .overlay(alignment: .bottomLeading) {
      if let outside {
        Text(outside)
          .font(.caption.weight(.medium))
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .background(.thinMaterial, in: Capsule())
          .padding(6)
      }
    }
    .contentShape(Rectangle())
    .onTapGesture {
      model.takeKeys()
      model.togglePlay()
    }
    .accessibilityElement()
    .accessibilityLabel(
      "Preview at \(TimeText.clock(model.playhead))" + (outside.map { ", \($0.lowercased())" } ?? ""))
    .accessibilityAddTraits(.isButton)
    .accessibilityHint(model.isPlaying ? "Pauses the GIF" : "Plays the GIF")
    .help(Shortcut.tip(.space, model.isPlaying ? "Pauses the GIF" : "Plays the GIF"))
  }

  /// The GIF's start and end, and between them Play and where the playhead is in the GIF.
  private var transport: some View {
    let into = model.playhead.timeIntervalSince(model.trim.start)
    return HStack(spacing: 10) {
      Text(TimeText.preciseClock(model.trim.start))
        .help("Start time of the GIF")
        .accessibilityLabel("Starts at \(TimeText.clock(model.trim.start))")
      Spacer()
      Button {
        model.takeKeys()
        model.togglePlay()
      } label: {
        Image(model.isPlaying ? .pause : .play, or: model.isPlaying ? "pause.fill" : "play.fill", size: 22)
          .frame(width: 30)
      }
      .buttonStyle(.borderless)
      .help(Shortcut.tip(.space, model.isPlaying ? "Pauses the GIF" : "Plays the GIF"))
      .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
      Text("\(TimeText.precise(into)) / \(TimeText.precise(model.trim.duration))")
        .help("Elapsed and total time")
        .accessibilityLabel(
          "\(TimeText.spoken(abs(into))) \(into < 0 ? "before the GIF" : "into the GIF"), of "
            + TimeText.spoken(model.trim.duration))
      Spacer()
      Text(TimeText.preciseClock(model.trim.end))
        .help("End time of the GIF")
        .accessibilityLabel("Ends at \(TimeText.clock(model.trim.end))")
    }
    .font(.system(size: 24).monospacedDigit())  // twice the callout size: the GIF's ends and length at a glance
    .foregroundStyle(.secondary)
  }

  // MARK: Beside the picture

  /// The GIF's choices beside the picture: first Theme, which changes all of it, then Resolution, Speed and Frames
  /// a second, which weigh most on its size (shown above them), then the peaks, the labels and how it plays. Where one column would scroll and the window is
  /// wide enough, two columns, and choices that fit on a line put on one. The one column's height is measured either
  /// way, from a hidden copy of it while two show, for the choice between them (`arrangement`) and the window's first
  /// size.
  @ViewBuilder private var side: some View {
    if arrangement == .besideInTwo {
      HStack(alignment: .top, spacing: 20) {
        column { making }
        column {
          peaks
          labelsAndPlaying
        }
      }
      .padding(.trailing, 4)
      .background(alignment: .topLeading) {
        oneColumn
          .frame(width: Self.side)
          .fixedSize(horizontal: false, vertical: true)
          .hidden()
          .accessibilityHidden(true)
      }
    } else {
      oneColumn
    }
  }

  /// The choices beside the picture in one column, its height measured as it's laid out.
  private var oneColumn: some View {
    VStack(alignment: .leading, spacing: Self.groupSpacing) {
      making
      peaks
      labelsAndPlaying
    }
    .padding(.trailing, 4)
    .background(
      GeometryReader { column in
        Color.clear
          .onAppear { measured(column.size.height) }
          .onChange(of: column.size.height) { measured($0) }
      })
  }

  private func measured(_ height: CGFloat) {
    guard height > 0 else { return }
    model.sideHeight = height
    if abs(height - oneColumnHeight) > 0.5 { oneColumnHeight = height }
  }

  /// The choices under the picture, where the window is tall: in three columns where they fit (Resolution, Speed and
  /// Frames a second; the peaks; the labels and playing), else two; spread evenly and centered under the picture,
  /// coming closer together as the window narrows (`EvenColumns`).
  private var below: some View {
    ViewThatFits(in: .horizontal) {
      EvenColumns {
        column { making }
        column { peaks }
        column { labelsAndPlaying }
      }
      EvenColumns {
        column { making }
        column {
          peaks
          labelsAndPlaying
        }
      }
    }
  }

  private func column<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: Self.groupSpacing) { content() }
      .frame(width: Self.columnWidth, alignment: .leading)
  }

  @ViewBuilder private var making: some View {
    // A picture of each, filling the column: what this GIF looks like light or dark. Two columns' and the one
    // column's widths, as the one beside the picture is narrower.
    group(GIFTheme.title) {
      ThemePicker(
        title: GIFTheme.title, tiles: artwork.editorTiles(),
        chosen: Binding(get: { options.theme }, set: { model.choices.theme = $0 }),
        widths: [(Self.columnWidth - 10) / 2 - 6, (Self.side - 4 - 10) / 2 - 6], columns: 2,
        aspect: ThemeArtwork.gifAspect)
    }
    .onAppear { artwork.refresh() }
    group("Resolution") {
      ViewThatFits(in: .horizontal) {
        resolution
          .horizontalRadioGroupLayout()
        resolution
      }
    }
    group("Speed") {
      HStack(spacing: 8) {
        StepSlider(
          value: Binding(get: { Int(model.speed.rounded()) }, set: { model.speed = Double($0) }), range: 1...20,
          label: "Speed", spoken: { "\($0) times" })
        Text("\(Int(model.speed))×")
          .monospacedDigit()
          .frame(width: 30, alignment: .trailing)
          .modifier(DimmedWhenDisabled())
      }
      Text("Plays in \(TimeText.duration(model.choices.playingTime(of: model.trim.duration)))")
        .font(.callout)
        .foregroundStyle(.secondary)
      // At 1× the GIF shows none.
      Toggle(
        model.speed > 1 ? "Show speed (\(Int(model.speed))×)" : "Show speed", isOn: $model.choices.showsSpeed)
        .help(
          "Shows the speed on the GIF when it plays faster than real time. It appears left of the date, or in the "
            + "screen's top right corner when no labels are under the screen.")
    }
    .help(
      "Sets how many times faster than real time the GIF plays. At 10×, a minute plays in 6 seconds. It starts at "
        + "10×, or at the last saved GIF's speed.")
    group("Frames a second") {
      HStack(spacing: 8) {
        // 1 to 10, then Full: every frame.
        StepSlider(
          value: Binding(
            get: { model.framesPerSecond ?? 11 },
            set: { model.framesPerSecond = $0 > 10 ? nil : $0 }),
          range: 1...11, label: "Frames a second", spoken: { $0 > 10 ? "Every frame" : "\($0) a second" })
        Text(model.framesPerSecond.map { "\($0)" } ?? "Full")
          .monospacedDigit()
          .frame(width: 34, alignment: .trailing)
          .modifier(DimmedWhenDisabled())
      }
    }
    .disabled(model.speed <= 1)
    .help(
      (model.speed <= 1 ? "Set Speed above 1× to choose fewer frames. " : "")
        + "Full keeps every frame of the recording, for the smoothest GIF and the largest file. Fewer frames make a "
        + "smaller file. At 10×, 1 frame per second shows the screen every tenth second of the recording.")
  }

  private var resolution: some View {
    Picker("Resolution", selection: $model.choices.scale) {
      Text(size(2)).tag(2)
      Text(size(1)).tag(1)
    }
    .pickerStyle(.radioGroup)
    .labelsHidden()
    .help("Large draws each pixel of the screen as a 2 × 2 square, so the GIF stays sharp when it's shown larger. "
      + "Actual keeps the screen's size and makes a smaller file.")
  }

  /// The peaks over the screen, and how long the GIF holds each level.
  @ViewBuilder private var peaks: some View {
    group("Peaks") {
      ChoiceSegments(
        name: "Peaks", choices: GIFPeaks.allCases.map { ($0, $0.name) }, selection: $model.choices.peaks)
      .disabled(!model.clip.hasPeaks)
      .help(
        model.clip.hasPeaks
          ? "Shows the peak hold wherever it was on during the recording. Labels puts a label beside each peak, and "
            + "Box lists the peaks in a box."
          : "Peak hold was off during this recording.")
      Toggle("New peak capture at the start", isOn: $model.choices.freshPeaks)
        .disabled(!peaksShown)
        .help(
          "Clears the peaks where the GIF starts, as Clear Peaks would. When off, the GIF keeps the peaks held before "
            + "it.")
      Stepper(value: $model.peakCount, in: 0...PeakHold.mostPeaks) {
        Text("Number of peaks: \(model.peakCount)")
          .monospacedDigit()
      }
      .disabled(!peaksShown)
      .help(
        "Sets how many of the highest peaks the GIF labels, up to \(PeakHold.mostPeaks). It starts at 10, or at the "
          + "last saved GIF's number.")
      .accessibilityValue("\(model.peakCount) peaks")
      Toggle(GIFChoices.labelOverflowTitle, isOn: $model.choices.labelsAbove)
        .disabled(!peaksShown || model.choices.peaks != .labels)
        .help(GIFChoices.labelOverflowTip)
    }
    group("Peak hold time") {
      HStack(spacing: 8) {
        StepSlider(
          value: Binding(
            get: { GIFHold.choices.firstIndex(of: model.holdSeconds) ?? 0 },
            set: { model.holdSeconds = GIFHold.choices[min(max($0, 0), GIFHold.choices.count - 1)] }),
          range: 0...(GIFHold.choices.count - 1), label: "Peak hold time",
          spoken: { GIFHold.spoken(GIFHold.choices[min(max($0, 0), GIFHold.choices.count - 1)]) })
        Text(GIFHold.name(model.holdSeconds))
          .monospacedDigit()
          .frame(width: 100, alignment: .trailing)  // "Entire recording" is 97 points
          .modifier(DimmedWhenDisabled())
      }
    }
    .disabled(!peaksShown)
    .help(
      "Sets how long the GIF holds each peak level, in recording time, from 1 to 5 minutes or the entire "
        + "recording. It applies to the whole GIF. It starts at the entire recording, or at the time chosen for the "
        + "last saved GIF.")
  }

  /// The labels in the strip under the screen, and how the GIF plays.
  @ViewBuilder private var labelsAndPlaying: some View {
    group("Labels") {
      HStack(spacing: 16) {
        Toggle("Date", isOn: $model.choices.showsDate)
          .help("Shows the day and date at the right, under the screen")
        Toggle("Time", isOn: $model.choices.showsTime)
          .help("Shows the time of day to the second, ticking as the GIF plays")
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 16) {
          elapsed
          progress
        }
        VStack(alignment: .leading, spacing: 5) {
          elapsed
          progress
        }
      }
    }
    group("Playing") {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 16) {
          loop
          pause
        }
        VStack(alignment: .leading, spacing: 5) {
          loop
          pause
        }
      }
    }
  }

  private var elapsed: some View {
    Toggle("Elapsed and total time", isOn: $model.choices.showsElapsed)
      .help("Shows the elapsed and total time at the left, under the screen (0:10 / 2:30)")
  }

  private var progress: some View {
    Toggle("Progress bar", isOn: $model.choices.showsProgress)
      .help("Shows a bar at the left, under the screen. It fills second by second as the GIF plays, with the time in it.")
  }

  private var loop: some View {
    Toggle("Loop", isOn: $model.choices.loops)
      .help("Plays the GIF in a loop. When this is off, it plays once and stops on the last frame.")
  }

  private var pause: some View {
    Stepper(value: $model.choices.pauseAtEnd, in: 0...10) {
      Text("Pause at the end: \(model.choices.pauseAtEnd == 0 ? "none" : "\(model.choices.pauseAtEnd) s")")
        .monospacedDigit()
        .foregroundStyle(model.choices.loops ? .primary : .tertiary)  // a disabled stepper's label stays bright
    }
    .disabled(!model.choices.loops)  // played once, it stays on the last frame: no pause to set
    .help(
      model.choices.loops
        ? "Holds the last frame this long before the GIF plays again. At 2 seconds or more, END OF RECORDING appears "
          + "under the screen."
        : "With Loop off, the GIF stops on its last frame, with END OF RECORDING under the screen.")
    .accessibilityValue(model.choices.pauseAtEnd == 0 ? "None" : "\(model.choices.pauseAtEnd) seconds")
  }

  private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(title)
        .font(.headline)
        .modifier(DimmedWhenDisabled())
      content()
    }
  }

  /// Green while small, orange from 2 MB, red from 10 MB (more than many chats and sites take). In the `light`
  /// appearance, where the Mac's lighter shades stand only 2 to 3.4 to 1 on the light window, each stands at least 4.5
  /// to 1: the green and the red are the light picture's Traces 2 and 4, the analyzer's own as the window draws them
  /// there, and the orange, which the picture hasn't, is a darker one of its own (`lightOrange`).
  static func sizeColor(_ bytes: Int, light: Bool = false) -> Color {
    switch bytes {
    case ..<2_000_000: return Color(nsColor: light ? LightPicture.nsColor(LightPicture.traces[1]) : .systemGreen)
    case ..<10_000_000: return Color(nsColor: light ? lightOrange : .systemOrange)
    default: return Color(nsColor: light ? LightPicture.nsColor(LightPicture.traces[3]) : .systemRed)
    }
  }

  /// The orange in the light appearance: the most orange shade that stands 4.5 to 1 on the editor's light background
  /// (#B85600, a hue of 28°, 4.53 to 1), so it reads as orange beside the red. The Mac's own with Increase contrast
  /// on, #C93400, read as a second red there.
  static let lightOrange = NSColor(srgbRed: 184 / 255, green: 86 / 255, blue: 0, alpha: 1)

  // MARK: The bottom: the copies, and where the GIF is saved

  /// Copy Frame and Copy GIF at the left, as the window's ⌘C and ⌥⌘C copy the picture and the recording; at the
  /// right, the folder the GIF goes to (the one kept from the last GIF saved, the usual one at first: typed over,
  /// chosen with Choose…, or a folder dropped on it), then Save and Cancel. The folder is kept for the next once the
  /// GIF is saved there, and made then if it's new.
  private var bottomBar: some View {
    HStack(spacing: 10) {
      Button("Copy Frame") { copyFrame() }
        .keyboardShortcut(typingFolder ? nil : KeyboardShortcut("c"))  // in the folder, ⌘C copies its text
        .help(Shortcut.tip(.copyFrame, "Copies the picture at the playhead, as the GIF shows it"))
        .modifier(HoverLift())
        .fixedSize()
      Button("Copy GIF") { done(.copy) }
        .buttonStyle(.borderedProminent)
        .tint(Color(nsColor: .systemGreen))
        .keyboardShortcut(KeyboardShortcut("c", modifiers: [.command, .option]))
        .help(Shortcut.tip(.copyGIF, "Copies the GIF to paste into a chat or an email"))
        .modifier(HoverLift())
        .fixedSize()
      if let copiedNote {
        Text(copiedNote)
          .font(.callout)
          .foregroundStyle(.secondary)
          .fixedSize()
          .transition(.opacity)
      }
      Spacer(minLength: 16)
        .frame(maxWidth: 16)
      Text("Save to:")
        .fixedSize()
      TextField("Folder", text: $model.folder, prompt: Text("~/\(SaveFolder.usualName)"))
        .textFieldStyle(.roundedBorder)
        .truncationMode(.head)  // a long path shows its end: the folder's own name
        .focused($typingFolder)
        .disabled(model.choosing)
        // The room the buttons leave, 199 points in Liquid Glass at the window's narrowest, less with Copy Frame's word.
        .frame(minWidth: 120, maxWidth: .infinity)
        .layoutPriority(1)
        .help("The folder for the GIF, remembered for next time. Type a path or drop a folder here.")
        .accessibilityLabel("Save to folder")
        .overlay {
          RoundedRectangle(cornerRadius: 6)
            .stroke(Color(nsColor: ThemeColor.color), lineWidth: 2)
            .opacity(folderDropping ? 1 : 0)
        }
        // Under the field, in the window's own margin, so it moves nothing as it comes. On the bar's line the field took
        // all the room, and the message had none at any width.
        .overlay {
          GeometryReader { field in
            if let note = folderNote {
              Text(note.text)
                .font(.subheadline)
                .foregroundStyle(note.problem ? Color(nsColor: .systemRed) : .secondary)
                .fixedSize()
                .offset(y: field.size.height + 2)
            }
          }
          .allowsHitTesting(false)
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $folderDropping) { providers in
          guard let provider = providers.first else { return false }
          _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            DispatchQueue.main.async {
              MainActor.assumeIsolated { model.dropped(url) }
            }
          }
          return true
        }
      Button("Choose…") { model.chooseFolder() }
        .help("Chooses the folder to save the GIF in")
        .disabled(model.choosing)
        .fixedSize()
      Button("Save") { save() }
        .keyboardShortcut(.defaultAction)
        .modifier(ThemeTint())
        .disabled(!model.canSave)
        .help(
          Shortcut.tip(
            either: [.returnKey, .saveGIF], "Saves the GIF in \(model.folder.isEmpty ? "the folder" : model.folder)"))
        .fixedSize()
      Button("Cancel") {
        model.pause()
        model.confirmingDelete = true
      }
      .keyboardShortcut(.cancelAction)
      .help(Shortcut.tip(.escape, "Deletes the recording without making a GIF"))
      .fixedSize()
      // ⌘S saves too, as the screenshot's does in the app's window.
      Button("") { save() }
        .keyboardShortcut("s")
        .disabled(!model.canSave)
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }
  }

  /// Said beside the copies for a moment once a frame is copied, with the Mac's shutter sound.
  @State private var copiedNote: String?

  /// ⌘C: the frame at the playhead on the pasteboard as a picture, as the GIF has it (its size, the peaks, the
  /// strip under the screen). The editor stays open.
  private func copyFrame() {
    // The peaks it shows made for the choices now first, however long that takes.
    model.whenHeld { copyFrameNow() }
  }

  private func copyFrameNow() {
    guard let frame = Self.frame(model, options: options, fresh: freshWanted), Self.copy(frame) else {
      NSSound.beep()
      return
    }
    Shutter.play()
    withAnimation(.easeOut(duration: 0.15)) { copiedNote = Self.frameCopied }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
      withAnimation(.easeIn(duration: 0.3)) { copiedNote = nil }
    }
  }

  static let frameCopied = "Frame copied."

  /// The frame at the playhead as the GIF shows it: the recording's picture at that moment at the GIF's own size,
  /// with its peaks and the strip under it. `fresh`: New peak capture, whose peaks are the editor's own hold's.
  static func frame(_ model: TrimModel, options: GIFOptions, fresh: Bool) -> Snapshot? {
    let moment = model.shownMoment(options)
    let caption = model.clip.caption(
      at: moment, from: model.trim.start, to: model.trim.end, window: max(1, options.stepOfRecording),
      ended: model.pausing && options.pauseAtEnd > 1 || model.playedThrough && model.playhead >= model.trim.end)
    let peaks = options.peaks == nil ? nil : (model.heldPeaks ?? (fresh ? nil : model.clip))?.peaks(at: moment)
    let (above, shown) = (model.layoutRoom(options), model.labelRoom(options))
    return model.clip.frame(at: moment)?.snapshot().map {
      GIF.still($0, caption: caption, options: options, peaks: peaks, above: above, shown: shown)
    }
  }

  /// A picture on the pasteboard, for an app that takes images. Whether it went.
  @discardableResult static func copy(_ frame: Snapshot, to pasteboard: NSPasteboard = .general) -> Bool {
    guard let image = frame.image() else { return false }
    pasteboard.clearContents()
    return pasteboard.writeObjects([NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))])
  }

  private var folderNote: (text: String, problem: Bool)? {
    if model.panelFailed { return ("Couldn't open the folder panel. Drop a folder on Save to.", true) }
    if model.folder == model.keptFolder, model.keptFolderMissing {
      return ("Folder not found. GIFs go to \(SaveFolder.usualInWords) until it's available again.", false)
    }
    switch model.folderStatus {
    case .ready: return nil
    case .new: return ("New folder. It's created when the GIF is saved.", false)
    case .file: return ("That's a file, not a folder.", true)
    case .locked:
      // In the sandbox a folder typed is the app's to use only once it's been picked in the panel.
      return SaveFolder.scoped
        ? ("Can't save here yet. Click Choose… and select the folder.", true)
        : ("This location is read-only. Choose another folder.", true)
    case .empty: return ("Type a folder, or choose one.", true)
    }
  }

  /// Save, while Save to is somewhere it can save (a key can come before the button shows it can't).
  private func save() {
    guard model.canSave else {
      NSSound.beep()
      return
    }
    done(.save)
  }

  private var estimateKey: EstimateKey {
    EstimateKey(
      size: SizeKey(start: model.trim.start, end: model.trim.end, options: options, hold: model.hold),
      hold: model.hold, labelsAbove: options.labelsAbove)
  }

  /// What the GIF is made again for in the background: its size's (`SizeKey`), and what moves its labels, whose room
  /// above the screen the preview has (`TrimModel.labelRoom`).
  struct EstimateKey: Equatable {
    let size: SizeKey
    let hold: GIFHold
    let labelsAbove: Bool
  }

  /// What the estimated size is measured again for: the part kept, light or dark, the resolution, the speed and frames a second,
  /// whether there's a strip under the screen, how the peaks are drawn and how many of them are labeled (past ten, the
  /// box lists them in two columns). Not the peak hold time or New peak capture, a label more or less in a strip that
  /// stays, the speed shown, Loop or the pause at the end: they change the size a little at most, and the spinner would
  /// say otherwise.
  struct SizeKey: Equatable {
    let start: Date
    let end: Date
    let scale: Int
    let speed: Double
    let framesPerSecond: Int?
    let strip: Bool
    let theme: PictureTheme
    let peaks: PeakLook?
    /// Number of peaks, while the GIF draws them: nil without them, when the number changes nothing.
    let peakCount: Int?

    init(start: Date, end: Date, options: GIFOptions, hold: GIFHold) {
      self.start = start
      self.end = end
      scale = options.scale
      speed = options.speed
      framesPerSecond = options.framesPerSecond
      strip = options.hasCaption
      theme = options.theme
      peaks = options.peaks
      peakCount = options.peaks == nil ? nil : hold.count
    }
  }

  /// New peak capture asked for, where there's a peak hold to capture.
  private var freshWanted: Bool { model.choices.freshPeaks && options.peaks != nil }

  /// The picture's hold made again when the GIF's start (for New peak capture), the period or the choices change.
  private var holdKey: String {
    "\(model.trim.start.timeIntervalSinceReferenceDate) \(model.hold.hashValue) \(options.peaks != nil)"
  }

  private func size(_ scale: Int) -> String {
    let name = scale == 1 ? "Actual" : "Large"
    return "\(name), \(screen.width * scale) × \(screen.height * scale + captionRows * scale)"
  }
}

/// The editor's window, over the app's: at first as large as the screen comfortably takes, its picture at the largest
/// size whose pixels show whole (up to two points a pixel of the screen), or the size the last one was left at; it
/// can be resized, and closing it asks first, as Cancel does. Not a sheet: the app's window stays where it is and keeps
/// showing the analyzer, and Record can start again while it's open.
@MainActor
final class EditorWindow: NSObject, NSWindowDelegate {
  let window: NSWindow
  let model: TrimModel

  /// `inFront`: drawn as the window in front though it never is, for the showcase's pictures (debug builds): its
  /// controls in the theme colour, where SwiftUI draws a window that isn't key in grey (macOS 27's look did, for the
  /// README's editor GIFs), and AppKit's, its default button and its sliders' fill, as in the key window
  /// (`InFrontWindow`).
  init(model: TrimModel, note: String?, inFront: Bool = false, done: @escaping (RecordingEditor.Action?) -> Void) {
    self.model = model
    // The theme colour on the choices and Save alone (`ThemeTint`): on the whole window it put Choose…, Cancel and
    // Copy Frame's words in it too, Cancel reading as an action, as in Custom Span (1.8.0).
    let editor = RecordingEditor(model: model, note: note, done: done)
    let host = NSHostingController(
      rootView: inFront ? AnyView(editor.environment(\.controlActiveState, .key)) : AnyView(editor))
    host.sizingOptions = [.minSize]
    #if DEBUG
      window = inFront ? InFrontWindow(contentViewController: host) : ThemedWindow(contentViewController: host)
    #else
      window = ThemedWindow(contentViewController: host)
    #endif
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    window.title = "Recording at \(TimeText.clock(model.began))"
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.collectionBehavior.insert(.fullScreenAuxiliary)  // over the app's window in full screen too
    super.init()
    window.delegate = self
    model.window = window
    model.undoManager = window.undoManager
  }

  /// Opens it over `parent`, within its screen; the `nth` open at once a little lower and to the right.
  func show(over parent: NSWindow?, nth: Int = 0) {
    let screen = parent?.screen ?? NSScreen.main
    let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 870)
    let chrome = window.frameRect(forContentRect: .zero).size  // the title bar
    let room = NSSize(width: visible.width - 16 - chrome.width, height: visible.height - 16 - chrome.height)
    let remembered = Preferences.editorSize
    let (estimate, picture) = Self.size(for: model.clip, room: room, displayScale: screen?.backingScaleFactor ?? 2)
    var size = remembered ?? estimate
    let least = NSSize(
      width: min(RecordingEditor.smallest.width, room.width), height: min(RecordingEditor.smallest.height, room.height))
    size.width = max(min(size.width, room.width), least.width)
    size.height = max(min(size.height, room.height), least.height)
    let center = parent.map { NSPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? NSPoint(x: visible.midX, y: visible.midY)
    let step = CGFloat(nth * 24)
    func place(_ size: NSSize) {
      window.setContentSize(size)
      let frame = window.frame
      let x = min(max(center.x - frame.width / 2 + step, visible.minX + 8), visible.maxX - 8 - frame.width)
      let y = min(max(center.y - frame.height / 2 - step, visible.minY + 8), visible.maxY - 8 - frame.height)
      window.setFrameOrigin(NSPoint(x: x, y: y))
    }
    place(size)
    if remembered == nil {
      // Laid out, the window is made the size that gives the picture its own: room for it and the choices beside it,
      // no more (`firstSize`). Three times, as the header can wrap the first time and again in two columns.
      for _ in 0..<3 {
        window.contentView?.layoutSubtreeIfNeeded()
        // What isn't the room for the picture and the choices: the header, the trim strip and the bar at the bottom.
        let rest = CGSize(
          width: size.width - model.pictureArea.0.width, height: size.height - model.pictureArea.0.height)
        let column = model.inTwoColumns ? RecordingEditor.wideSide : RecordingEditor.side
        let wanted = Self.firstSize(
          picture: picture, column: model.sideHeight,
          rest: CGSize(width: rest.width - column - 20, height: rest.height), room: room)
        guard abs(wanted.width - size.width) > 1 || abs(wanted.height - size.height) > 1 else { break }
        size.width = min(max(wanted.width, least.width), room.width)
        size.height = min(max(wanted.height, least.height), room.height)
        place(size)
      }
    }
    #if DEBUG
      if Showcase.editorAsked { return }  // drawn for the README's pictures, never shown
    #endif
    window.makeKeyAndOrderFront(nil)
  }

  /// The content size that gives a `picture` its own room and the choices theirs beside it, where `column` is the
  /// choices' height in one column and `rest` the content that's neither (the header, the trim strip and the bottom
  /// bar, with the room around them): one column as tall as it is, where `room` has the height; else two columns, as
  /// tall as the picture, where it has the width (`arrangement` puts them in two there, as one would scroll); else one
  /// column as tall as `room` lets it be, which scrolls.
  nonisolated static func firstSize(picture: CGSize, column: CGFloat, rest: CGSize, room: NSSize) -> NSSize {
    let one = NSSize(
      width: rest.width + picture.width + 20 + RecordingEditor.side,
      height: rest.height + max(picture.height, column))
    guard one.height > room.height else { return one }
    let two = NSSize(
      width: rest.width + picture.width + 20 + RecordingEditor.wideSide,
      height: rest.height + max(picture.height, RecordingEditor.twoColumns))
    return two.width <= room.width ? two : one
  }

  /// The content size, roughly, for the picture at the largest scale whose pixels show whole (half points on a Retina
  /// display, whole points elsewhere, up to two points a pixel) that leaves the window within `room`; and the
  /// picture's size then.
  static func size(for clip: Clip, room: NSSize, displayScale: CGFloat) -> (NSSize, CGSize) {
    let width = CGFloat(clip.frames.last?.width ?? 480)
    let caption = GIFChoices.kept().hasCaption ? 16 : 0
    let rows = CGFloat((clip.frames.last?.height ?? 320) + caption)
    let around = RecordingEditor.aroundPicture
    let scales: [CGFloat] = displayScale >= 2 ? [2, 1.5, 1] : [2, 1]
    let fits = scales.first { width * $0 + around.width <= room.width && rows * $0 + around.height <= room.height }
    let scale = fits ?? 1
    let picture = CGSize(width: width * scale, height: rows * scale)
    return (NSSize(width: picture.width + around.width, height: picture.height + around.height), picture)
  }

  /// The close button and ⌘W ask, as Cancel does: the recording is nowhere else.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    model.pause()
    model.confirmingDelete = true
    return false
  }

  /// The size it's left at is the next one's.
  func windowDidEndLiveResize(_ notification: Notification) {
    Preferences.editorSize = window.contentLayoutRect.size
  }

  func close() {
    window.delegate = nil
    window.orderOut(nil)
    window.close()
  }
}

/// The filmstrip of the whole recording: the part the GIF keeps framed in yellow between two handles, the rest dimmed,
/// the playhead across it, and above it where Record was pressed. A handle dragged moves that end (⌥ for finer steps),
/// the playhead with it; a drag anywhere else moves the playhead. Its pictures are in the GIF's theme, and on light ones
/// the dimming, the handles' edges and the playhead are dark enough to be seen (`Colours`).
struct TrimStrip: View {
  @ObservedObject var model: TrimModel
  /// The GIF's, light or dark, as it's chosen.
  var theme = PictureTheme.dark
  @StateObject private var filmstrip = Filmstrip()
  @State private var drag: Drag?
  /// The presses: a second on the same handle as soon after as a double click is one.
  @State private var presses = HandlePresses<Part>()

  /// What a press moves; `done`, nothing more (a double click on a handle moved it all the way).
  private enum Part { case start, end, playhead, done }
  /// A drag under way: what it moves, where that is (ahead of or behind the mouse after a finer step or a stop at the
  /// other handle), and where the mouse was.
  private struct Drag {
    var part: Part
    var x: CGFloat
    var mouse: CGFloat
  }

  static let height: CGFloat = 56
  static let handle: CGFloat = 13
  static let border: CGFloat = 3
  static let yellow = Color(red: 1, green: 0.8, blue: 0.04)

  /// What's over the pictures, for dark ones and for light ones.
  struct Colours {
    /// Behind the pictures, and where one isn't made yet.
    var ground: Color
    /// Over the parts the GIF leaves out.
    var shade: Color
    var playhead: Color
    var playheadShadow: Color
    /// Along the yellow of the handles and the frame, which a light picture is too near to: none on a dark one.
    var edge: Color?

    static let dark = Colours(
      ground: .black, shade: .black.opacity(0.62), playhead: .white, playheadShadow: .black.opacity(0.7), edge: nil)
    static let light = Colours(
      ground: Color(nsColor: Frost.lightSheet), shade: .black.opacity(0.42), playhead: Color(white: 0.1),
      playheadShadow: .white.opacity(0.9), edge: Color(red: 0.62, green: 0.43, blue: 0))
  }
  private var colours: Colours { theme == .light ? .light : .dark }

  var body: some View {
    VStack(spacing: 1) {
      GeometryReader { geometry in marker(width: geometry.size.width) }
        .frame(height: 20)
      GeometryReader { geometry in strip(width: geometry.size.width) }
        .frame(height: Self.height)
    }
  }

  // MARK: Where moments are

  private func x(_ moment: Date, _ width: CGFloat) -> CGFloat {
    let inner = max(width - 2 * Self.handle, 1)
    let fraction = model.total > 0 ? moment.timeIntervalSince(model.clip.start) / model.total : 0
    return Self.handle + inner * CGFloat(min(max(fraction, 0), 1))
  }

  private func moment(_ x: CGFloat, _ width: CGFloat) -> Date {
    let inner = max(width - 2 * Self.handle, 1)
    let fraction = Double(min(max((x - Self.handle) / inner, 0), 1))
    return model.clip.start.addingTimeInterval(fraction * model.total)
  }

  // MARK: Drawing

  /// "Record" over the moment it was pressed.
  private func marker(width: CGFloat) -> some View {
    let at = x(model.began, width)
    return VStack(spacing: 0) {
      Text("Record")
        .font(.caption2.weight(.medium))
      Image(.marker, or: "arrowtriangle.down.fill", size: 9, weight: 1)
        .font(.system(size: 7))
    }
    .foregroundStyle(Color(nsColor: .systemRed))
    .fixedSize()
    .position(x: min(max(at, 20), width - 20), y: 10)
    .help("Where you pressed Record. The seconds before it were kept in memory.")
    .accessibilityLabel("Record pressed at \(TimeText.clock(model.began))")
  }

  private func strip(width: CGFloat) -> some View {
    let start = x(model.trim.start, width)
    let end = x(model.trim.end, width)
    let head = x(model.playhead, width)
    let height = Self.height
    let colours = colours
    let shade = colours.shade
    return ZStack(alignment: .topLeading) {
      thumbnails(width: width)
      // The parts the GIF leaves out.
      shade
        .frame(width: max(start - Self.handle, 0), height: height)
        .offset(x: Self.handle)
      shade
        .frame(width: max(width - Self.handle - end, 0), height: height)
        .offset(x: end)
      // The part it keeps, framed, a handle at each end.
      Self.yellow
        .frame(width: max(end - start, 0), height: Self.border)
        .offset(x: start)
      Self.yellow
        .frame(width: max(end - start, 0), height: Self.border)
        .offset(x: start, y: height - Self.border)
      if let edge = colours.edge {
        // Along the frame's inside and its outside, a point each.
        ForEach([0, Self.border - 1, height - Self.border, height - 1], id: \.self) { y in
          edge
            .frame(width: max(end - start, 0), height: 1)
            .offset(x: start, y: y)
        }
      }
      handle(.start)
        .offset(x: start - Self.handle)
      handle(.end)
        .offset(x: end)
      // The playhead, over the frame the picture shows.
      Capsule()
        .fill(colours.playhead)
        .frame(width: 3, height: height + 8)
        .shadow(color: colours.playheadShadow, radius: 1.5)
        .offset(x: head - 1.5, y: -4)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel("Playhead")
        .accessibilityValue(TimeText.clock(model.playhead))
        .accessibilityAdjustableAction { direction in model.step(forward: direction == .increment) }
    }
    .frame(width: width, height: height, alignment: .topLeading)
    #if DEBUG
      .background(
        GeometryReader { geometry in
          let _ = EditorDemo.strip = geometry.frame(in: .global)
          Color.clear
        })
    #endif
    .contentShape(Rectangle())
    .help(
      "Drag a yellow handle to trim the GIF, or double-click one to move it to the very start or end. Drag anywhere "
        + "else to move the playhead. Space plays, ← and → step a frame, and I and O set the start and end at the "
        + "playhead.")
    .gesture(
      DragGesture(minimumDistance: 0)
        .onChanged { value in dragged(value, width: width, start: start, end: end) }
        .onEnded { _ in
          drag = nil
          model.endDrag()
        }
    )
    .task(id: Int(width)) {
      let tile = Self.height * CGFloat(screenAspect)
      let inner = width - 2 * Self.handle
      filmstrip.make(
        model.clip, count: max(1, Int((inner / tile).rounded(.up))), tileSeconds: model.total * Double(tile / inner),
        pixels: (Int(tile * 2), Int(Self.height * 2)))
    }
  }

  private var screenAspect: Double {
    guard let frame = model.clip.frames.last, frame.height > 0 else { return 1.5 }
    return Double(frame.width) / Double(frame.height)
  }

  private func thumbnails(width: CGFloat) -> some View {
    let tile = Self.height * CGFloat(screenAspect)
    return HStack(spacing: 0) {
      ForEach(filmstrip.tiles.indices, id: \.self) { i in
        Group {
          if let image = filmstrip.tiles[i].image(theme) {
            Image(decorative: image, scale: 2)
              .resizable()
              .interpolation(.medium)
          } else {
            colours.ground
          }
        }
        .frame(width: tile, height: Self.height)
      }
    }
    .frame(width: max(width - 2 * Self.handle, 0), height: Self.height, alignment: .leading)
    .background(colours.ground)
    .clipped()
    .offset(x: Self.handle)
    .accessibilityHidden(true)
  }

  private func handle(_ part: Part) -> some View {
    let isStart = part == .start
    let moment = isStart ? model.trim.start : model.trim.end
    return HandleShape(leading: isStart)
      .fill(Self.yellow)
      .overlay {
        if let edge = colours.edge { HandleShape(leading: isStart).inset(by: 0.5).stroke(edge, lineWidth: 1) }
      }
      .overlay {
        Image(isStart ? .chevronLeft : .chevronRight, or: isStart ? "chevron.compact.left" : "chevron.compact.right",
          size: 22, weight: 2.25)
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(.black.opacity(0.75))
      }
      .frame(width: Self.handle, height: Self.height)
      .accessibilityElement()
      .accessibilityLabel(isStart ? "GIF start" : "GIF end")
      .accessibilityValue(TimeText.clock(moment))
      .accessibilityAdjustableAction { direction in
        let step: TimeInterval = direction == .increment ? 1 : -1
        model.change {
          if isStart {
            model.moveStart(to: model.trim.start.addingTimeInterval(step))
          } else {
            model.moveEnd(to: model.trim.end.addingTimeInterval(step))
          }
        }
      }
      .help(
        "Drag to set where the GIF \(isStart ? "starts" : "ends"). Hold ⌥ for finer steps, or double-click to move "
          + "it to the very \(isStart ? "start" : "end") of the recording.")
  }

  // MARK: Dragging

  private func dragged(_ value: DragGesture.Value, width: CGFloat, start: CGFloat, end: CGFloat) {
    if drag == nil {
      let down = value.startLocation.x
      // A handle is caught a little beyond its edges; between them, the playhead jumps to the mouse.
      let part: Part
      if down >= start - Self.handle - 4, down <= start + 3 {
        part = .start
      } else if down >= end - 3, down <= end + Self.handle + 4 {
        part = .end
      } else {
        part = .playhead
      }
      drag = Drag(part: part, x: part == .start ? start : part == .end ? end : down, mouse: down)
      model.takeKeys()
      model.beginDrag()
      // A double click on a handle: the GIF from the very start of the recording, or to its very end.
      if presses.double(part, at: value.time), part != .playhead {
        if part == .start { model.moveStart(to: model.clip.start) } else { model.moveEnd(to: model.clip.end) }
        drag?.part = .done
        return
      }
    }
    guard var current = drag, current.part != .done else { return }
    // ⌥: a tenth as far as the mouse goes, for the frame wanted when the recording is long.
    let fine = NSEvent.modifierFlags.contains(.option)
    current.x += (value.location.x - current.mouse) * (fine ? 0.1 : 1)
    current.mouse = value.location.x
    current.x = min(max(current.x, 0), width)
    drag = current
    let moment = moment(current.x, width)
    switch current.part {
    case .start: model.moveStart(to: moment)
    case .end: model.moveEnd(to: moment)
    case .playhead: model.seek(to: moment)
    case .done: break
    }
  }
}

/// The presses on a pair of handles, as the recording editor's and Custom Span's take them: a second press on the
/// same one within the Mac's double-click time is a double click, which moves that handle all the way. Timed by the
/// presses themselves, not when they're handled, so one comes through while the Mac is busy (drawing the frame the
/// first press shows, say). The press after a double click starts over.
struct HandlePresses<Part: Equatable> {
  private var last: (part: Part, at: Date)?

  /// Whether a press on `part` at `time` is the second of a double click.
  mutating func double(
    _ part: Part, at time: Date, within interval: TimeInterval = NSEvent.doubleClickInterval
  ) -> Bool {
    let double = last.map { $0.part == part && time.timeIntervalSince($0.at) <= interval } == true
    last = double ? nil : (part, time)
    return double
  }
}

/// A trim handle: rounded on its outer side, square where it meets the frame.
struct HandleShape: InsettableShape {
  let leading: Bool
  private var inset: CGFloat = 0

  init(leading: Bool) { self.leading = leading }

  func inset(by amount: CGFloat) -> HandleShape {
    var shape = self
    shape.inset += amount
    return shape
  }

  func path(in rect: CGRect) -> Path {
    let rect = rect.insetBy(dx: inset, dy: inset)
    let radius = min(6, rect.width / 2)
    var path = Path()
    if leading {
      path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.minY))
      path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.minY + radius), control: CGPoint(x: rect.minX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - radius))
      path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.maxY), control: CGPoint(x: rect.minX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    } else {
      path.move(to: CGPoint(x: rect.minX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
      path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
      path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
      path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
      path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
    }
    path.closeSubpath()
    return path
  }
}

/// The editor's state: the recording, the part the GIF keeps, the playhead, and playing.
@MainActor
final class TrimModel: ObservableObject {
  let clip: Clip
  /// When Record was pressed.
  let began: Date
  @Published private(set) var trim: Trim
  @Published private(set) var playhead: Date {
    didSet { if playedThrough, playhead != oldValue { playedThrough = false } }  // moved off the end
  }
  @Published private(set) var isPlaying = false
  /// Times the strip was clicked, for the keys to go to it.
  @Published private(set) var keyRequests = 0
  /// Cancel, or the window's close button, is asking before the recording is deleted.
  @Published var confirmingDelete = false
  /// Save to: the folder as typed, chosen or dropped, and what it comes to.
  @Published var folder: String {
    didSet {
      folderStatus = status(of: folder)
      panelFailed = false
    }
  }
  @Published private(set) var folderStatus: SaveFolder.Typed.Status
  /// The folder kept from the last GIF saved, as Save to first shows it, and whether it's missing (on a drive that's
  /// unplugged, say: the GIF then goes to the usual folder, as before).
  let keptFolder: String
  let keptFolderMissing: Bool
  /// The folder kept, whose own folders can be typed too, and the last one dropped or picked, the app's to use while
  /// it's held.
  private let saveFolder: SaveFolder
  private(set) var heldFolder: FolderAccess?
  /// Choose…'s panel is open in the app's main program (`FolderHelper`), and it couldn't be opened there.
  @Published private(set) var choosing = false
  @Published private(set) var panelFailed = false
  #if STORE_EDITION
    private var helper: FolderHelper?
    /// The folder last picked there, with the bookmark to keep.
    private(set) var pickedFolder: SaveFolder?
  #endif
  /// The editor's window: for Choose…'s panel, and its undo (⌘Z takes a change of the GIF's ends back).
  weak var window: NSWindow?
  /// The room for the picture and the picture's size, and the choices' height in one column beside it, at their last
  /// layout: the window opens without the room neither takes, and with the one column in sight where the screen lets
  /// it.
  var pictureArea = (CGSize.zero, CGSize.zero)
  var sideHeight: CGFloat = 0
  /// The choices beside the picture in two columns at the last layout.
  var inTwoColumns = false
  /// The GIF's choices, all but its ends: as the last GIF saved or copied from the editor left them, kept again
  /// (`GIFChoices.keep`) once this one is; Cancel keeps none.
  @Published var choices = GIFChoices.kept()
  /// How long the GIF's peak hold keeps each level, in seconds (0: the entire recording): the one chosen, here or for
  /// the last GIF saved, else the entire recording; one period all through.
  var holdSeconds: Int {
    get { choices.holdSeconds }
    set { choices.holdSeconds = newValue }
  }
  /// How many of the highest peaks the GIF labels.
  var peakCount: Int {
    get { choices.peakCount }
    set { choices.peakCount = newValue }
  }

  /// How the GIF holds the peaks.
  var hold: GIFHold { choices.hold }

  /// The room above the screen the GIF's labels used when it was last made in the background (`SizeEstimate`), in the
  /// screen's pixels: nil before the first.
  @Published var gifRoom: Int?
  /// The room above the screen that GIF's labels were laid out with (`GIFResult.layoutRoom`): nil before the first.
  @Published var gifLayoutRoom: Int?

  /// The room above the screen the picture has, as the GIF's: what its labels used when it was last made, and till it's
  /// made, or over what the window's labels took in the part kept now (`Clip.labelRoom`), the window's.
  func labelRoom(_ options: GIFOptions) -> Int {
    let most = layoutRoom(options)
    return min(gifRoom ?? most, most)
  }

  /// The room above the screen the picture's labels are laid out with, as the GIF's: what they had when it was last
  /// made, two rows where a third spared none, and till it's made the most the window's took in the part kept, which
  /// it's never more than. Laid out with the window's third row where the GIF had two, they were in other places than
  /// the GIF's.
  func layoutRoom(_ options: GIFOptions) -> Int {
    let most = options.labelRoom(clip.labelRoom(from: trim.start, to: trim.end))
    return min(gifLayoutRoom ?? most, most)
  }

  /// The recording with its peak hold made again as the GIF will have it, for the picture: made in the background a
  /// moment after the period, the choice or (for New peak capture) the start stops changing; nil until then, or
  /// without a hold.
  @Published private(set) var heldPeaks: Clip?
  private var heldFor: (hold: GIFHold, start: Date)?
  private var wanted: (hold: GIFHold, start: Date)?
  private var heldWork: DispatchWorkItem?

  /// The GIF's peak hold being made again for the choices now: till it's ready the preview shows the one before (or
  /// none) and says so, and Copy Frame waits for it (`whenHeld`). Up to 1.7 the preview showed another hold's peaks,
  /// or none, as this one's, and Copy Frame copied them.
  @Published private(set) var workingOutPeaks = false
  private var waitingForHold: [() -> Void] = []

  /// `then` once the peak hold for the choices now is ready: at once when it is.
  func whenHeld(_ then: @escaping () -> Void) {
    guard workingOutPeaks else { return then() }
    waitingForHold.append(then)
  }

  private func heldReady() {
    workingOutPeaks = false
    let waiting = waitingForHold
    waitingForHold.removeAll()
    for then in waiting { then() }
  }

  func makeHeldPeaks(wanted asked: Bool) {
    guard asked, clip.hasPeaks else {
      heldWork?.cancel()
      heldPeaks = nil
      heldFor = nil
      wanted = nil
      heldReady()
      return
    }
    let hold = hold
    let key = (hold: hold, start: hold.fresh ? trim.start : clip.start)
    if let heldFor, heldFor.hold == key.hold, heldFor.start == key.start, heldPeaks != nil {
      if workingOutPeaks { heldReady() }  // back to the hold made: the one under way not wanted
      heldWork?.cancel()
      wanted = key
      return
    }
    // Meanwhile the one before, unless it starts elsewhere: New peak capture from another start would show peaks
    // from before this one.
    heldWork?.cancel()
    if let heldFor, heldFor.hold.fresh != key.hold.fresh || heldFor.start != key.start { heldPeaks = nil }
    wanted = key
    workingOutPeaks = true
    let clip = clip
    let work = DispatchWorkItem { [weak self] in
      let made = clip.peaksReplayed(
        window: key.hold.window, from: key.start, fresh: key.hold.fresh, count: key.hold.count, rule: key.hold.rule,
        passingOverMarkers: true)
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self, let wanted = self.wanted, wanted.hold == key.hold, wanted.start == key.start else { return }
          self.heldPeaks = made
          self.heldFor = key
          self.heldReady()
        }
      }
    }
    heldWork = work
    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.2, execute: work)
  }

  /// How fast the GIF plays (1 to 20 times), and its frames a second at most when faster (1 to 10; nil, every frame).
  var speed: Double {
    get { choices.speed }
    set { choices.speed = newValue }
  }
  var framesPerSecond: Int? {
    get { choices.framesPerSecond }
    set { choices.framesPerSecond = newValue }
  }
  /// Playing reached the GIF's end and holds there for its pause, as the GIF does.
  @Published private(set) var pausing = false
  /// Played once (Loop off) to the end, and stopped there as the GIF does, END OF RECORDING under the screen: until
  /// it plays again or the playhead moves.
  @Published private(set) var playedThrough = false

  /// Frames a second: every frame at the GIF's own speed.
  var effectiveFramesPerSecond: Int? { choices.effectiveFramesPerSecond }

  /// The moment the picture shows: while playing, the GIF's own moment then (fewer when it plays faster with fewer
  /// frames a second); else the playhead.
  func shownMoment(_ options: GIFOptions) -> Date {
    guard isPlaying, !pausing else { return playhead }
    let step = options.stepOfRecording
    let moment = Date(
      timeIntervalSinceReferenceDate: (playhead.timeIntervalSinceReferenceDate / step).rounded(.down) * step)
    return max(moment, trim.start)
  }
  weak var undoManager: UndoManager?
  private var timer: Timer?
  /// Where playing went from, and when.
  private var played: (from: Date, at: Date)?
  /// A drag under way: the ends before it, and whether it was playing (it goes on after, as in other editors).
  private var dragging: (trim: Trim, playing: Bool)?
  /// An end of the part kept being dragged.
  var isDragging: Bool { dragging != nil }

  init(clip: Clip, began: Date, trim: Trim, saveFolder: SaveFolder = Preferences.saveFolder) {
    self.clip = clip
    self.began = began
    self.trim = trim
    playhead = trim.start
    self.saveFolder = saveFolder
    let place = saveFolder.place()
    let shown = place.missing != nil ? saveFolder.path.map { URL(fileURLWithPath: $0) } ?? place.url : place.url
    keptFolder = SaveFolder.shortPath(shown)
    keptFolderMissing = place.missing != nil
    folder = keptFolder
    let access = saveFolder.open()
    folderStatus = SaveFolder.typed(keptFolder).status
    access.close()
  }

  private func status(of folder: String) -> SaveFolder.Typed.Status {
    let access = saveFolder.open()
    defer { access.close() }
    return SaveFolder.typed(folder).status
  }

  /// Save can save: to the folder kept (or the usual one while it's missing), or to one typed that's there to write in
  /// or can be made.
  var canSave: Bool { folder == keptFolder || folderStatus == .ready || folderStatus == .new }

  /// Choose…: a folder panel over the editor, starting where Save to points (or the nearest folder above that's there).
  func chooseFolder() {
    guard !choosing else { return }
    var start = SaveFolder.typed(folder).url ?? SaveFolder.usualURL
    while !FileManager.default.fileExists(atPath: start.path), start.path != "/" {
      start = start.deletingLastPathComponent()
    }
    panelFailed = false
    #if STORE_EDITION
      guard FolderPanel.opensHere else {
        guard !FolderHelper.isPicking else { return NSSound.beep() }  // another editor's panel is open
        choosing = true
        let request = FolderRequest(.pick, start: start.path, over: window?.frame)
        helper = FolderHelper.ask(request) { [weak self] in self?.chose($0) }
        return
      }
    #endif
    let panel = FolderPanel.make(at: start)
    let chosen = { [weak self] (response: NSApplication.ModalResponse) in
      guard response == .OK, let url = panel.url else { return }
      self?.folder = SaveFolder.shortPath(url)
    }
    if let window {
      panel.beginSheetModal(for: window, completionHandler: chosen)
    } else {
      chosen(panel.runModal())
    }
  }

  #if STORE_EDITION
    /// What came of the panel the main program showed.
    private func chose(_ outcome: FolderHelper.Outcome) {
      choosing = false
      helper = nil
      switch outcome {
      case .folder(let picked):
        pickedFolder = picked
        heldFolder = picked.open()
        folder = SaveFolder.shortPath(picked.place().url)
      case .cancelled: break
      case .failed: panelFailed = true
      }
      NSApp.activate(ignoringOtherApps: true)
      window?.makeKeyAndOrderFront(nil)
    }

    /// The editor is closing: a panel still open goes too.
    func stopChoosing() {
      helper?.cancel()
      helper = nil
      choosing = false
    }
  #endif

  /// A folder dropped on Save to, or a file: its folder.
  func dropped(_ url: URL) {
    heldFolder = FolderAccess.dropped(url)
    var isFolder: ObjCBool = false
    let there = FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder)
    folder = SaveFolder.shortPath(there && isFolder.boolValue ? url : url.deletingLastPathComponent())
  }

  /// The whole recording's length.
  var total: TimeInterval { clip.duration }

  /// The GIF's start moved to `moment`, the playhead with it, so the picture shows the frame there.
  func moveStart(to moment: Date) {
    pause()
    trim.moveStart(to: moment)
    playhead = trim.start
  }

  func moveEnd(to moment: Date) {
    pause()
    trim.moveEnd(to: moment)
    playhead = trim.end
  }

  /// I and O: the GIF starts, or ends, at the playhead.
  func startAtPlayhead() { change { trim.moveStart(to: playhead) } }
  func endAtPlayhead() { change { trim.moveEnd(to: playhead) } }

  /// A change of the GIF's ends that ⌘Z takes back.
  func change(_ body: () -> Void) {
    let before = trim
    body()
    registerUndo(from: before)
  }

  func beginDrag() {
    guard dragging == nil else { return }
    dragging = (trim, isPlaying)
    pause()
  }

  func endDrag() {
    guard let (before, wasPlaying) = dragging else { return }
    dragging = nil
    registerUndo(from: before)
    if wasPlaying { play() }
  }

  private func registerUndo(from before: Trim) {
    guard before != trim, let undoManager else { return }
    undoManager.registerUndo(withTarget: self) { model in
      // On the main thread, as undo is (the handler counts as Sendable with some SDKs).
      MainActor.assumeIsolated {
        let after = model.trim
        model.pause()
        model.trim = before
        model.playhead = min(max(model.playhead, model.clip.start), model.clip.end)
        model.registerUndo(from: after)  // and ⇧⌘Z puts it back
      }
    }
    undoManager.setActionName("Trim")
  }

  func seek(to moment: Date) {
    pause()
    playhead = min(max(moment, clip.start), clip.end)
  }

  /// The next frame, or back to the start of the one on the screen, then to the one before.
  func step(forward: Bool) {
    seek(to: forward ? clip.frameTime(after: playhead) : clip.frameTime(before: playhead))
  }

  func skip(_ seconds: TimeInterval) { seek(to: playhead.addingTimeInterval(seconds)) }
  func toStart() { seek(to: trim.start) }
  func toEnd() { seek(to: trim.end) }

  func togglePlay() {
    if isPlaying { pause() } else { play() }
  }

  /// Plays the GIF's part from the playhead, or from its start when the playhead is outside it or at its end, as fast
  /// as the GIF will; at the end it holds for the pause, then starts over, as the GIF does, or stops there when it
  /// plays once.
  func play() {
    guard !isPlaying else { return }
    if playhead < trim.start || playhead >= trim.end.addingTimeInterval(-0.05) { playhead = trim.start }
    played = (playhead, Date())
    pausing = false
    playedThrough = false
    isPlaying = true
    let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  private func tick() {
    guard let played else { return }
    let speed = min(max(speed, 1), 20)
    let moment = played.from.addingTimeInterval(Date().timeIntervalSince(played.at) * speed)
    guard moment >= trim.end else {
      playhead = moment
      return
    }
    playhead = trim.end
    guard choices.loops else {
      // Played once: it stops on the last frame, as the GIF does.
      pause()
      playedThrough = true
      return
    }
    let held = moment.timeIntervalSince(trim.end) / speed
    if held < TimeInterval(choices.pauseAtEnd) {
      if !pausing { pausing = true }
    } else {
      pausing = false
      self.played = (trim.start, Date())
      playhead = trim.start
    }
  }

  func pause() {
    timer?.invalidate()
    timer = nil
    played = nil
    pausing = false
    isPlaying = false
  }

  /// The strip was clicked: the keys go to it.
  func takeKeys() { keyRequests += 1 }
}

/// The editor's keys, while no other control has them, as in QuickTime Player: Space plays and pauses, ← and → step a
/// frame (⇧ a second), ⌥← and ⌥→ (or ↑ and ↓, Home and End) go to the GIF's start and end, and I and O set them at
/// the playhead. Return, Esc, ⌘C, ⌘S and ⌘Z are the buttons' and the menus'. The keys go here when the editor opens
/// and when the strip is clicked; with keyboard navigation on, Tab takes them to the other controls (Space then ticks a
/// box).
struct KeyCatcher: NSViewRepresentable {
  @ObservedObject var model: TrimModel

  func makeNSView(context: Context) -> CatcherView {
    let view = CatcherView()
    view.model = model
    return view
  }

  func updateNSView(_ view: CatcherView, context: Context) {
    view.model = model
    if view.keyRequests != model.keyRequests {
      view.keyRequests = model.keyRequests
      view.window?.makeFirstResponder(view)
    }
  }

  final class CatcherView: NSView {
    weak var model: TrimModel?
    var keyRequests = 0

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      DispatchQueue.main.async { [weak self] in
        guard let self, let window = self.window else { return }
        window.makeFirstResponder(self)
      }
    }

    override func keyDown(with event: NSEvent) {
      guard let model, handle(event, model) else {
        super.keyDown(with: event)
        return
      }
    }

    private func handle(_ event: NSEvent, _ model: TrimModel) -> Bool {
      let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
      guard !modifiers.contains(.command), !modifiers.contains(.control) else { return false }
      let shift = modifiers.contains(.shift)
      let option = modifiers.contains(.option)
      switch event.specialKey {
      case .leftArrow?:
        if option { model.toStart() } else if shift { model.skip(-1) } else { model.step(forward: false) }
        return true
      case .rightArrow?:
        if option { model.toEnd() } else if shift { model.skip(1) } else { model.step(forward: true) }
        return true
      case .upArrow?, .home?:
        model.toStart()
        return true
      case .downArrow?, .end?:
        model.toEnd()
        return true
      default:
        break
      }
      switch event.charactersIgnoringModifiers?.lowercased() {
      case " ":
        model.togglePlay()
        return true
      case "i":
        model.startAtPlayhead()
        return true
      case "o":
        model.endAtPlayhead()
        return true
      default:
        return false
      }
    }
  }
}

/// How times read in the editor, the toolbar and Settings.
enum TimeText {
  /// "0:15", "1:00", "10:00": whole seconds.
  static func duration(_ seconds: TimeInterval) -> String {
    let whole = Int(max(seconds, 0).rounded())
    return String(format: "%d:%02d", whole / 60, whole % 60)
  }

  /// "0:15.3", "−0:20.0": to the tenth.
  static func precise(_ seconds: TimeInterval) -> String {
    let tenths = Int((abs(seconds) * 10).rounded())
    let sign = seconds < 0 && tenths > 0 ? "−" : ""
    return String(format: "%@%d:%02d.%d", sign, tenths / 600, tenths / 10 % 60, tenths % 10)
  }

  /// "14:32:05", as the Mac shows times.
  static func clock(_ moment: Date) -> String {
    moment.formatted(date: .omitted, time: .standard)
  }

  /// "14:32:05.3": the Mac's time, to the tenth.
  static func preciseClock(_ moment: Date) -> String {
    moment.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(1)))
  }

  /// "1 second", "15 seconds", "1 minute 5 seconds", for VoiceOver and the hints.
  static func spoken(_ seconds: TimeInterval) -> String {
    let whole = Int(seconds.rounded())
    let (minutes, rest) = (whole / 60, whole % 60)
    let secondsText = rest == 1 ? "1 second" : "\(rest) seconds"
    guard minutes > 0 else { return secondsText }
    let minutesText = minutes == 1 ? "1 minute" : "\(minutes) minutes"
    return rest == 0 ? minutesText : "\(minutesText) \(secondsText)"
  }
}

/// The picture of the frame at the playhead as the GIF shows it, made again only when the frame, the second the strip
/// shows or the choices change.
@MainActor
final class StillCache: ObservableObject {
  private var key:
    (
      frame: Date, words: Caption, options: GIFOptions, peaks: PeakHold.State?, playing: Bool, dragging: Bool,
      above: Int, room: Int?
    )?
  /// Where the labels went in the frame shown before, carried to the next while playing or stepping on, as the GIF
  /// saved carries them; a scrub or a jump elsewhere starts afresh.
  private var labels = LabelMemory()
  private var shownBefore: Date?
  private var image: CGImage?
  /// A picture being made, and the newest one asked for meanwhile, made next.
  private var making = false
  private var next: (() -> Void)?
  private static let queue = DispatchQueue(label: "io.github.tolgabalci.tinysa-screen.still", qos: .userInitiated)
  /// Made on the spot, as tests and the editor's showcase want them.
  static var inline = PeakOverlay.inline || ProcessInfo.processInfo.environment["TINYSA_SCREEN_SHOWCASE_EDITOR"] != nil

  /// The picture, made off the main thread with its labels as the GIF saved lays them out, with no time limit: till
  /// it's ready, the one before shows, and it's shown as it's ready (`objectWillChange`). A busy Mac shows the frames
  /// later, never with smaller labels: a time limit while playing made them smaller with room to spare (1.8.0).
  /// `dragging` (an end of the part kept): the labels start afresh, as for a scrub. Afresh, they start from where the
  /// window had them then (`window`), where the preview's hold goes on from the window's. `above`: the room above the
  /// screen they're laid out with, and `room`, how much of it the picture keeps (`GIF.still`).
  func image(
    of frame: RecordedFrame?, caption: Caption, options: GIFOptions, peaks: PeakHold.State?, playing: Bool = false,
    dragging: Bool = false, window: LabelPlaces? = nil, above: Int = 0, room: Int? = nil
  ) -> CGImage? {
    guard let frame else { return nil }
    // The same words make the same picture: the clock to the second, the count, the ink, the end.
    var words = caption
    words.clock = Date(timeIntervalSinceReferenceDate: caption.clock.timeIntervalSinceReferenceDate.rounded(.down))
    if key?.frame != frame.time || key?.words != words || key?.options != options || key?.peaks != peaks
      || key?.playing != playing || key?.dragging != dragging || key?.above != above || key?.room != room
    {
      // Another room above, or the same at another scale: where the labels went was measured from the old room's top.
      let roomChanged = key.map { $0.above * $0.options.scale != above * options.scale } ?? false
      key = (frame.time, words, options, peaks, playing, dragging, above, room)
      // The frame after the one shown (playing, or a step on): the labels go on from where they were. Otherwise, as
      // a scrub or a drag, they start afresh.
      let next = shownBefore.map { frame.time >= $0 && frame.time.timeIntervalSince($0) <= 2 } ?? false
      if !next || dragging || roomChanged {
        labels = LabelMemory()
        let scale = min(max(options.scale, 1), 4)
        if let window { labels.seed(window, scale: CGFloat(scale), above: CGFloat(above * scale)) }
      }
      shownBefore = frame.time
      #if DEBUG
        let began = Date()
      #endif
      let labels = labels
      let make: @Sendable () -> CGImage? = {
        frame.snapshot().flatMap {
          GIF.still(
            $0, caption: caption, options: options, peaks: peaks, labels: labels, above: above, shown: room
          ).image()
        }
      }
      if Self.inline {
        image = make()
      } else {
        start(make)
      }
      #if DEBUG
        let second = words.clock.timeIntervalSinceReferenceDate
        EditorDemo.renders.append((Date(), Date().timeIntervalSince(began), second))
      #endif
    }
    return image
  }

  private func start(_ make: @escaping @Sendable () -> CGImage?) {
    guard !making else {
      next = { [weak self] in self?.start(make) }
      return
    }
    making = true
    Self.queue.async {
      let made = make()
      DispatchQueue.main.async { [weak self] in
        MainActor.assumeIsolated {
          guard let self else { return }
          self.making = false
          self.image = made
          self.objectWillChange.send()
          if let next = self.next {
            self.next = nil
            next()
          }
        }
      }
    }
  }
}

/// The strip's pictures: the recording's frames, one a tile across it, made small in the background. Each is made light
/// and dark from the same frame, so a change of the GIF's theme only shows the other: nothing is made again, and the
/// strip never goes blank. There are only as many as fit across the strip, however long the recording.
@MainActor
final class Filmstrip: ObservableObject {
  /// A tile's picture in both themes, made in the background and not changed after. Nil where there's no frame.
  struct Tile: @unchecked Sendable {
    var dark: CGImage?
    var light: CGImage?

    func image(_ theme: PictureTheme) -> CGImage? { theme == .light ? light : dark }
  }

  @Published private(set) var tiles: [Tile] = []
  private var made: Int?
  /// Pictures asked for: those of an older ask (a width the window was resized through) are let go.
  private var asked = 0

  func make(_ clip: Clip, count: Int, tileSeconds: TimeInterval, pixels: (width: Int, height: Int)) {
    guard made != count, pixels.width > 0, pixels.height > 0 else { return }
    made = count
    asked += 1
    let ask = asked
    let frames = (0..<count).map { clip.frame(at: clip.start.addingTimeInterval((Double($0) + 0.5) * tileSeconds)) }
    DispatchQueue.global(qos: .userInitiated).async {
      let made = Self.tiles(of: frames, pixels: pixels)
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard ask == self.asked else { return }
          self.tiles = made
        }
      }
    }
  }

  /// The tiles of `frames`, each `pixels` in size. A frame that's the one before has its pictures.
  nonisolated static func tiles(of frames: [RecordedFrame?], pixels: (width: Int, height: Int)) -> [Tile] {
    let light = LightPicture.Painter()
    var tiles: [Tile] = []
    var last: (time: Date, tile: Tile)?
    for frame in frames {
      if let frame, let last, last.time == frame.time {
        tiles.append(last.tile)  // the screen kept still: the same picture
        continue
      }
      let screen = frame?.snapshot()
      let tile = Tile(
        dark: screen?.image().flatMap { scaled($0, to: pixels) },
        light: screen.flatMap { light.picture(of: $0).image() }.flatMap { scaled($0, to: pixels) })
      if let frame { last = (frame.time, tile) }
      tiles.append(tile)
    }
    return tiles
  }

  private nonisolated static func scaled(_ image: CGImage, to size: (width: Int, height: Int)) -> CGImage? {
    guard
      let context = CGContext(
        data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return nil }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
    return context.makeImage()
  }
}

/// The size of the GIF the editor would make, measured by making it in the background a moment after the choices stop
/// changing; a measurement no longer wanted stops. The GIF made says the room its labels use too.
@MainActor
final class SizeEstimate: ObservableObject {
  @Published private(set) var bytes: Int?
  #if DEBUG
    /// The sizes measured so far, by any editor: the showcase waits for the first (`Showcase.whenEditorReady`).
    @MainActor static var measured = 0
  #endif
  /// What `bytes` is of.
  private var size: RecordingEditor.SizeKey?
  private var current: Ticket?
  private static let queue = DispatchQueue(label: "GIF size", qos: .userInitiated)

  /// A measurement, until a newer one is asked for.
  final class Ticket: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false

    var isStopped: Bool {
      lock.lock()
      defer { lock.unlock() }
      return stopped
    }

    func stop() {
      lock.lock()
      stopped = true
      lock.unlock()
    }
  }

  /// The GIF of the part of `clip` that `trim` keeps, its peak hold made again as `hold` says, as Save makes it. The
  /// size before shows till this one's ready where `size` is the same. `room` is given the GIF made where its labels
  /// may have room above the screen, for how much they use and were laid out with.
  func update(
    _ clip: Clip, trim: Trim, options: GIFOptions, hold: GIFHold, size: RecordingEditor.SizeKey,
    room: @escaping @MainActor (_ used: Int, _ layout: Int) -> Void
  ) {
    current?.stop()
    let ticket = Ticket()
    current = ticket
    if self.size != size { bytes = nil }
    self.size = size
    Self.queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
      guard !ticket.isStopped else { return }
      let part = options.peaks == nil || !clip.hasPeaks ? clip.part(trim) : hold.apply(to: clip, trim: trim)
      let made = GIF.make(part, options: options, stop: { ticket.isStopped })
      let bytes = made?.data.count
      let rooms = made.map { (used: $0.labelRoom, layout: $0.layoutRoom) }
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self, !ticket.isStopped else { return }
          self.bytes = bytes
          #if DEBUG
            if bytes != nil { Self.measured += 1 }
          #endif
          if let rooms, options.labelRoom(1) > 0 { room(rooms.used, rooms.layout) }
        }
      }
    }
  }

  /// No more measuring (the editor closed).
  func cancel() {
    current?.stop()
    current = nil
  }
}

/// Columns side by side, spread evenly and centered: the width left over shared alike between them and either side,
/// each gap between two at least `narrowest` and at most `widest` (the rest either side). As the room narrows they
/// come closer together; at `narrowest` they need all of it, the most they take where they must fit (`ViewThatFits`).
struct EvenColumns: Layout {
  var narrowest: CGFloat = 20
  var widest: CGFloat = 72

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let least = Self.least(sizes, narrowest: narrowest)
    return CGSize(width: max(proposal.width ?? least, least), height: sizes.map(\.height).max() ?? 0)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let places = Self.places(sizes.map(\.width), in: bounds.width, narrowest: narrowest, widest: widest)
    for (index, subview) in subviews.enumerated() {
      subview.place(
        at: CGPoint(x: bounds.minX + places[index], y: bounds.minY), anchor: .topLeading,
        proposal: ProposedViewSize(sizes[index]))
    }
  }

  /// The least width the columns take: side by side, `narrowest` apart.
  static func least(_ sizes: [CGSize], narrowest: CGFloat) -> CGFloat {
    sizes.reduce(0) { $0 + $1.width } + narrowest * CGFloat(max(sizes.count - 1, 0))
  }

  /// Where each column of `widths` begins, from the left of `room`: the room left over shared alike between the
  /// columns and either side, a gap between two `narrowest` to `widest`, the whole centered.
  static func places(_ widths: [CGFloat], in room: CGFloat, narrowest: CGFloat, widest: CGFloat) -> [CGFloat] {
    guard !widths.isEmpty else { return [] }
    let content = widths.reduce(0, +)
    let gap = min(max((room - content) / CGFloat(widths.count + 1), narrowest), widest)
    var x = (room - content - gap * CGFloat(widths.count - 1)) / 2
    return widths.map { width in
      defer { x += width + gap }
      return x
    }
  }
}

/// A button a little brighter under the pointer, as the app's own buttons fill there: the editor's copies, which
/// are the system's buttons.
struct HoverLift: ViewModifier {
  @State private var hovering = false
  @Environment(\.isEnabled) private var enabled

  func body(content: Content) -> some View {
    content
      .brightness(hovering && enabled ? 0.08 : 0)
      .onHover { hovering = $0 }
  }
}
