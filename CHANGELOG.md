# Changelog

All notable changes are listed here, newest first. Versions follow [Semantic Versioning](https://semver.org).

## 1.9.1 (unreleased)

### Added

- With no tinySA connected, the window shows how to connect one: an animation of the USB cable going into the Mac, the
  tinySA switched on and its picture on both screens, in the window's own theme and theme color. With the Mac's Reduce
  Motion on, it's one still picture.

### Fixed

- A marker or the trigger line dragged on the picture no longer stops the tinySA. The app waited for the end of a drawing
  that goes on for as long as the marker is held, so the tinySA stood still until the app was quit.
- The tinySA's MARKER › MODIFY MARKERS menu opens after the app turned the tinySA's markers off. A tinySA Ultra+ (ZS406,
  v1.4-345) locked up there until it was switched off and on, as its firmware had no marker chosen. The app now
  leaves one chosen, on firmware v1.4-109 to v1.4-366.
- Reset turns MULTI BAND off and unlocks the tinySA's display on firmware up to v1.4-366 too. It did so up to v1.4-345, as the
  places of those buttons in later versions weren't known.
- Restarting into or out of Liquid Glass saves a recording under way or open in the editor. The app stopped answering at
  "Saving…", and the recording was lost.
- After another span, the resolution bandwidth and sweep time are the new span's at once, in Settings › Device, `status`, the
  side list's CSV and what AI apps read. The app could go on saying the span before's for half a minute.
- A command run as the app opens waits for it. It took the tinySA for itself, so the app went without it for some 13 seconds and a
  second command was refused.
- A command sent just after a setting no longer takes 10 seconds now and then. The live screen had just come back on, the tinySA
  was drawing, and the command's reply was lost. The commands behind it waited too.
- A replay that ends with no tinySA connected no longer says "Live", and a stopped one no longer says "Back to live".
- A new burst has its own time and its own row in the side list. One with the same frequency and level as a peak from long
  before was labeled with that peak's time, and had no row.
- Record works as soon as the window opens: the recording starts with the tinySA's first picture. Before that picture, a second or
  two later, it did nothing.
- Another SCALE/DIV, reference level or span set on the tinySA itself leaves no false peaks and no false line. The tinySA shows its
  new labels over the old trace until its next sweep ends, and noise at −75 dBm was held at −37 after a change from 10 to
  5 dB. Back at 10 dB the held line stayed flat at −40 dBm for the whole Peak hold time.
- Another center or span typed on the tinySA itself is no longer taken for SHIFT FREQ. `status`, `sweep` and AI apps were told that
  the frequencies were shifted until a span was set from the app.
- In a GIF, the peaks, labels and line of the span before go as the span changes, or as the peaks are cleared. They faded out over
  the new span's graph, for half a minute of it at 20×.
- The peaks' Box stays off the peaks while the graph has room for it elsewhere. A few peaks could have it in the middle of the
  graph, over the tallest.
- The time under a GIF turns pink only where pictures stopped coming. With a sweep of about a second it flickered pink in a fast GIF
  with nothing missing.
- A signal in the side list that never had a label has no number, where it said 0, in the list, its copied text and its CSV.
- A section of Settings opens at its top. In a window it didn't fit, it opened as far down as the section before it was
  scrolled.
- In Settings › Recommended Setup, "Attenuation hold" stays on one line, and in a narrow window "Ref level hold" no longer stands a
  letter a line. While instant replay memory is off, both holds say so beside their 5 minutes.
- With VoiceOver, the sliders in Settings and the editor say their name and value and move a step at a time. In the
  app's own look their value didn't change.
- With VoiceOver, a number in Settings that's dimmed no longer changes, such as Pause at the end with Loop off.
- Custom Span's boxes show a value such as 3452.561728 MHz whole. A message about a box's text shows under the boxes.
- At 1× the recording editor says "Show speed" without a speed, as the GIF shows none. It said 2×.
- Custom Span's boxes show the span after a fast drag. They could stay on a value from the middle of it, 13 MHz for a span of
  10 MHz.
- The recording editor's picture and controls stay where they are while the estimated GIF size is worked out. They moved by
  a point with each change, and the picture could shrink by one.
- The recording editor says why it can't save to a folder, such as "That's a file, not a folder.", and when the folder is
  new or isn't found. The message had no room at any window width, so Save was dimmed and nothing said why.
- In Liquid Glass, the recording editor's bottom buttons keep their margin in the narrowest window. Cancel came 12 points
  too close to the edge.
- Custom Span no longer gets too narrow for its row of band uses. The last, Weather and science, was cut off.
- With tinySA Markers, a quick drag the tinySA doesn't follow no longer keeps another marker in place until Clear Peaks.
- Peaks seen in the first seconds after a span was set in the app stay. The app cleared them a second time once it had
  read the tinySA's settings.
- Quitting right after another choice than tinySA Markers in the Peaks menu puts the tinySA's traces back. Trace 3 stayed
  on, and the next launch asked to set up the tinySA.
- A small change of a narrow span is set. At 2.4 GHz, a span of 10 kHz widened to 14 kHz stayed at 10 kHz, and no
  message said so.
- With tinySA Markers, a marker moved at the tinySA stays where it was put until Clear Peaks. Where peaks come and go, the
  app could put it back on a peak.
- With tinySA Markers, a marker turned off on the tinySA (MARKER › MODIFY MARKERS › DELETE) stays off while the peak it was
  on is held. It came back as soon as the app moved it or placed the markers afresh. Clear Peaks brings it back, and so
  does turning it on again there.
- With tinySA Markers, a measurement started on the tinySA (MEASURE) keeps its markers to itself. The app could put its own
  in it for the first second or two, and −3dB WIDTH read 25.5 MHz.
- Turning MEASURE off on the tinySA no longer leaves its Trace 2 frozen. Max Decay stood still, and tinySA Markers held no
  new peaks, until the traces were set up again.
- With tinySA Markers, Clear Peaks keeps the side list clear. Rows of the cleared peaks came back for a few seconds, and a
  new peak near a cleared one had its time.
- With tinySA Markers, a burst that comes while the tinySA's menu is open has its marker as soon as the menu closes. With
  Peak hold time at Until Cleared it could take a minute.
- With tinySA Markers, a signal with two tops of the same level has one marker. A dip of 1.5 dB between them was enough for
  two.
- With tinySA Markers, no marker is placed while the tinySA's menu is open. MODIFY MARKERS › DELETE could take the marker
  just placed instead of the one chosen.
- With tinySA Markers, the side list starts with the peaks the app puts the markers on. It could start with rows of
  noise, where the tinySA had the markers in the 2 seconds before.
- tinySA Markers stay on once signals fill the band, as with Peak hold time at Until Cleared. They all went off.
- With tinySA Markers, a burst is held for its whole Peak hold time. One could be lost if it came just as the app put
  another level back at the same frequency.
- The side list no longer fills the Mac's log with "invalid numeric value" errors as rows come.
- MEASURE on the tinySA itself leaves the Peaks menu as it is. In Labels, a measurement changed it to tinySA Markers as it started
  or a minute after it ended, as the tinySA's own markers were taken for ones turned on there. The marker the tinySA
  leaves on as a measurement ends now goes off, and the labels carry on.
- With tinySA Markers, a weak peak beside a strong one has its marker on its own top. It could go on the strong one's slope,
  beside the marker already there.
- With tinySA Markers, a peak goes whole once its Peak hold time is over. Two points of its sides could stay up to a minute
  longer, each with a marker and a row in the side list.
- With tinySA Markers and the waterfall on, a strong burst has one marker, on its top. Others went on its sides, for up to a
  minute after it came or a few seconds after its top went, each with a row in the side list.
- With tinySA Markers, a strong peak's side is no longer taken for a new burst. It could stay a Peak hold time longer than its top,
  with a marker and a row in the side list.
- With tinySA Markers, a row of the side list keeps the frequency its highest level was read at. A weaker signal nearby gave
  the row its own frequency beside the stronger one's level.
- With tinySA Markers, a burst under another marker's symbol has its marker on its own top. It could have two, one on each side,
  for up to a minute.
- The sweep time in Settings › Device, `status` and a saved side list is the tinySA's own again after the Peaks menu or a trace is
  changed. It could stay at an estimate the tinySA gives for one sweep, such as 0.249 s for a sweep of 0.538 s.

## 1.9.0 (2026-12-24)

### Added

- **An edition for the Mac App Store.** It has the window, the peaks, the side list, the sounds, the bands, the
  recordings and the editor, in all the looks. It runs in Apple's sandbox, without the command line, the MCP server and
  the rest of what other programs work with the app through. GIFs and screenshots go to Downloads, or to a folder chosen
  in the editor. Its icon has no red dot. It's in Apple's review and not in the store yet.

### Changed

- **The download is called tinySA Screen+.** The name is in its title bar, its menus and About, and its icon has an
  orange + where the red dot was. The command is still `tinysa-screen`, Homebrew's cask is too, and the settings stay.
  `brew upgrade` puts it in the place of tinySA Screen. If you installed from the zip, put the old one in the Trash.
  Set-ups that name the old app's path keep working through a hidden link.

### Fixed

- The app no longer quits as Settings opens or its window is resized. In 1.8.1 and 1.8.2 it could, at some window
  heights, on a Mac whose scroll bars are always shown. In Liquid Glass the page flickered instead.

## 1.8.2 (2026-12-23)

### Changed

- **A replay shows the labels as they were.** Each label is where the window had it, in the same form and with the same
  arrow, where up to 1.8.1 a replay worked their places out again and a busy band's labels went elsewhere. The live
  screen's labels are back where they were as the replay ends.

### Fixed

- In a replay of a busy band, a label no longer stands where another signal's label was, with an arrow right across the
  graph to its own peak.
- A slider dragged with a trackpad past the edge of its window stays at its end. In Settings and the recording editor
  its knob could jump back and forth between its two ends, and be let go at the wrong one.
- A click on a slider's track puts the knob right on its step. It could stop up to half a step off the value shown.

## 1.8.1 (2026-12-22)

### Changed

- **The light look is light all over.** With the Light theme, or Auto on a light Mac, the analyzer's picture has dark
  words and traces on a light frosted sheet, and what's behind the window shows through in colour, as in Dark. The
  waterfall is clear where it's quiet and blue to red where there are signals. Traces 1 to 4 are gold, green, magenta
  and red there, and so are the dots on their buttons. The peak labels and the Box are black words on white that lets
  the traces show through a little, and the side list has dark words too. With Reduce transparency on, the grey is
  plain. The analyzer's own menus and keypads keep their colours, and so do the pictures programs get. Dark and Liquid
  Glass are as they were.
- **Light GIFs and screenshots.** While the window is light, the GIFs you make and the screenshots you take are light
  too, with the light window's colours and labels on a plain light grey and a light strip under the screen. The editor
  has **Theme**, Light or Dark for the GIF at hand, which its preview and its filmstrip follow at once, and
  **Settings › GIFs › Theme** chooses the default: Match Window, Light or Dark. A recording keeps the analyzer's own
  picture, so one recording can be saved either way. Dark GIFs are as they were.
- **Programs can ask for a light GIF or picture.** `--theme light`, `dark` or `window` goes with `tinysa-screen record`,
  `record-start`, `capture`, `screenshot` and the picture of `peaks`, as in
  `tinysa-screen screenshot --theme light -o screen.png`. Over MCP it's `theme` on the same tools, so you can ask an AI app
  for a light or white picture, and in Python `theme='light'`. `window` goes by Settings › GIFs › Theme, as the app's own
  GIFs do. Without it they stay dark, in the tinySA's own colours. It's the picture's theme, and the window's stays as it
  is. Replies say the `theme` used, and the feature is `picture-theme`.
- **Themes as pictures.** Settings › Appearance shows each theme as a picture of the window's top in it, the toolbar
  over the analyzer's picture with peak labels, a row each under its own **Theme** heading, and Auto says where the Mac's
  own appearance is set (System Settings › Appearance). Settings › GIFs and the editor show their themes as pictures of
  a GIF. Each is drawn in your theme colour, ringed in it while chosen. Click one to choose it, or use the arrow keys
  and press Space or Return.
- The analyzer's picture keeps a margin at its left and right in every look, at least 20 points and the same at both
  sides. While the side list shows, the one at the right goes up to the list's words. The tinySA's settings at the left
  were drawn at the window's very edge. Your window stays the size it is. Actual, Double and Triple Size give the
  picture the size they did, in a window wider by the margins. Recordings, GIFs and screenshots have no margin.
- The first time the app opens, the picture is at exactly twice the tinySA's size. The title bar took a little of it.
- The sliders fill with the theme colour up to their knob, as the Mac's own do: the peak sounds' volumes in Settings,
  and Speed, Frames a second and Peak hold time in the GIF editor. With the Dark, Light and Auto themes the volumes and
  Peak hold time were drawn with tick marks and no colour, so they looked turned off. Each moves a whole step at a
  time, and so does each press of an arrow key or VoiceOver's increment and decrement.
- With the Dark, Light and Auto themes, what's chosen is in the theme colour everywhere. The GIF editor's Peaks and
  Custom Span's region fill the chosen choice with it, as Liquid Glass does, where it was white or grey. The row under
  the pointer or the keyboard in the window's own menus, such as Band, Traces and Settings' popups, is on the theme
  colour's darker shade with white words, as the side list's chosen rows are, where it was grey. On Yellow's shade the
  words are dark, there and in the side list and Settings, as white on it was hard to read.
- In a wide GIF editor, the picture and the choices beside it stay together in the middle of the window, in one column
  or two, with how to trim over the picture and the estimated size over the choices. The choices were at the window's
  right edge, with the picture in the middle of the room they left. The picture is the size it was.
- In the light appearance, the GIF editor's estimated size is in darker colours that read well on the light window: the
  tinySA's green and red as the light picture draws them, and a darker orange. The Mac's lighter shades were hard to
  read there. Dark is as it was.

### Fixed

- Quitting while the tinySA is drawing its screen no longer takes a second longer than at other times. The app waited
  for an answer the tinySA doesn't give in the middle of a drawing, and now lets the drawing finish first.
- Last recording's preview goes away when a window manager or another program moves the window, as it does when you drag
  it. It was carried along with the window, and at a display's edge it ran onto the next display.
- With the Dark, Light and Auto themes, Return, Enter and Space choose the highlighted row in the window's own menus, such
  as Settings' popups, Band and Traces, and so does a press by VoiceOver or another accessibility tool. The keys left the
  menu open with nothing chosen, and a press closed it with nothing chosen. A row that can't be used now says so to
  accessibility too.
- `tinysa-screen screenshot`, the picture of `peaks`, and the same over MCP are taller where their labels need room
  above the screen, as GIFs are, also while the window is hidden or minimized or shows tinySA Markers. They follow
  Settings › GIFs › Allow label overflow, or `--label-overflow` and `--no-label-overflow` (`label_overflow` over MCP).
  Without peaks or overflow, a picture is the size it was.
- A GIF keeps no empty room above its labels. It's as tall as the most room its own labels use, the same from its first
  picture to its last, where it kept as much as the window's labels had taken. The editor's preview and **Copy Frame**
  have the GIF's height, and their labels are where the GIF has them. In the most crowded recordings they could be in
  other places.

### For contributors

- CONTRIBUTING.md's release steps and the test scripts' comments say what runs where: the tests on your Mac, and only the
  build on CI and for a release's tag.
- The editor's showcase waits for the editor's peaks and estimated size before it begins
  (`TINYSA_SCREEN_SHOWCASE_EDITOR_WAIT`), and says how long they took. A debug build took seconds for them, so its
  GIF began before they were in and showed no labels.

## 1.8.0 (2026-12-20)

- **A new look.** On macOS 26 and later the window takes the system's Liquid Glass. Elsewhere, or with another theme,
  it has a quieter look of its own, frosted, in Dark, Light or Auto, and in the theme colour you choose.
- **The side list follows signals.** One row a signal, with how long it lasted, and a Wi-Fi or LTE channel as one row
  with its width. New rows are marked as they come.
- **Overload protection.** The side list warns when a signal overloads the tinySA, the Attenuation hold keeps AUTO
  attenuation from jumping, and Check for tinySA Spurs tells the tinySA's own signals from signals on air.
- **Click a peak to label it.** A plain click is enough, and a click on the label takes it away.
- **Last recording is a picture** of a calm moment of the recording, its labels in a few boxes, with a preview and a
  menu of its own.
- **Settings › Device** shows the tinySA's model, firmware, RBW, sweep time and attenuation, and sets an Input pad.
- **The peaks keep going.** Another Number of peaks, Peak hold time, RBW or waterfall size keeps what's held, and so
  does opening the tinySA's own menu.

### The window and its looks

- **Settings › Appearance › Theme** is new, with Liquid Glass (Dark), the first choice on macOS 26 and later, and
  Dark, Light or Auto in the app's own look. Changing to or from Liquid Glass restarts the app. See
  [Appearance](docs/GUIDE.md#appearance).
- In Liquid Glass the whole window is one sheet of the system's glass, and the toolbar's buttons sit in groups, each
  on a glass platter.
- The app's own look has buttons with no outlines that fill under the pointer, thin line icons, a dot in each trace's
  colour and quieter menus, and its buttons keep their words in narrower windows.
- The app's own look frosts the whole window with the Mac's sidebar material, so the desktop shows through the black
  of the picture. With Reduce transparency on, the frost is plain grey. Recordings keep the tinySA's black.
- **Theme color** sets the colour of what's on or chosen, from buttons and highlighted rows to label edges and
  checkmarks. It follows the Mac unless you pick one of eight colours.
- Settings lists its sections at the left, which ↑ and ↓ move through, opens tall enough to show each section whole,
  and explains its controls in tooltips. Peak hold is now **Peaks**.
- In the app's own look, the recording editor, the band list and Custom Span now draw the app's own line icons. A click
  on the band list's warning shows how to type a frequency.
- Edit Band List opens tall enough for every band and two empty rows below them, up to the screen's height less a
  margin above and below, and the list scrolls past that.
- Double-click a handle in Custom Span to take it to the chart's edge, as in the recording editor.
- As the window narrows, the title shortens to tinySA Screen with its version under it before the four Trace buttons
  become one Traces button, which gives the buttons more room and keeps the traces in sight longer, and it stays while
  Decay, Waterfall, Band and Replay become icons. Last recording's preview shows the file's path larger, in a brighter
  blue, on up to two lines.
- The Traces button's menu marks each trace that's shown with a dot in your theme colour, so you can see which are on
  without opening each.
- The window resizes as any Mac window, the picture centred inside, and showing or hiding the side list keeps the
  window's frame. Zoom and Actual Size fit the picture.
- ⌘C copies what's selected, the side list's highlighted rows or else a screenshot, and ⌥⌘C the recording. The Edit
  and File menus name what each copies, and the picture says what was copied.
- The pointer shows what a click on the picture will do, a crosshair where it labels and the hand elsewhere.
- A drag in the side list's empty space moves the window.
- The pen draws over the peak labels.
- The toolbar's right-click menu (Icon and Text, Icon Only, Text Only) is gone.
- **About tinySA Screen** is a new window, with artwork, the tagline, and links to GitHub, the guide and this version's
  release notes, each with its own tooltip.

### Peaks and labels

- Click a peak to give it a custom label, and click the label or its peak to take it away. **Settings › Peaks ›
  Custom labels need ⌘-click** keeps plain clicks for the tinySA, as in 1.7. **Peaks › Custom Labels…** shows how.
- **Settings › Peaks › Line at peak minimum** draws the held line 1 dB below the level a signal must reach to be a
  peak, so every peak rises out of it and what's at the line gets no label. It's off unless you turn it on.
- Changing Number of peaks or Peak hold time keeps what's held. More peaks add the next highest, fewer drop those
  past the count, and a hold time counts from when each level was last reached.
- **Number of peaks** is 15 in Settings and in the GIF editor, where it was 5 and 10. Updating sets both to 15 once,
  whatever they were, and a number you choose after is kept. If you're using tinySA Markers when you update, the
  window's number stays as it is. With 15, tinySA Markers uses all 8 of the tinySA's markers.
- An RBW change, a MEASURE mode or a new waterfall size keeps the held peaks too. A new span starts the hold over at
  once.
- With the tinySA's menu open, the peaks carry on as they were, drawn up to the menu's edge.
- **Labels are placed anew.** They come closer to their peaks more often, with straight and angled arrows as the room
  allows, and a label right on its peak sits the same small gap above it every time.
- Peak labels stay as near their peaks as there's room for, however many there are. Only where a label's whole form has
  no room anywhere on the graph or above it does it show smaller, as its frequency and level on one line, then its
  frequency ("909 MHz"), then its figures ("909"), and every label shows. It's whole again as soon as there's room,
  further from its peak with an arrow if it must be. A signal's tips that began within a second, reading the same
  megahertz or within one RBW of each other, get one label, on the highest, as they get one row in the side list.
- Labels of peaks near the top go above the picture, in the window's empty space there. When a crowd needs more room at
  the top, even in a window the picture fills, the picture slides down, then shrinks to make room, only as much as the
  labels need and only when a label goes into it, before a label goes far below its peak or crowds below the peaks, onto
  the trace, far from it or smaller. Its third step, where it means shrinking the picture, only spares a label drawn
  smaller. It grows back in one move once the room has gone unused for a minute. The tinySA's own settings, its
  reference level among them, never change for labels. With Settings › Peaks › Allow label overflow off, labels stay on
  the screen as before. Settings › GIFs has a switch of the same name for GIFs, which `record` and `capture` follow
  unless given `--label-overflow` or `--no-label-overflow`. A GIF or a screenshot has the same room above the picture,
  as much as the labels used, and a GIF its third row only where it spares a label drawn smaller.
- The window keeps up in crowded scenes. Labels are laid out apart from the drawing, most in a few thousandths of a
  second and nearly all within a tenth. On a busy Mac a new label can come a moment late, but lateness never draws it
  smaller or leaves it out, and a label drawn smaller grows back as soon as there's room. They no longer line up in a
  row away from their peaks and come straight back, or move onto the analyzer's own words and off again, and they stay
  put while nothing on the screen changes. A label leaving makes way at once for a new one with no room beside it.
- Held peaks keep their labels when a strong signal crosses the levels at the graph's right edge, where every label used
  to leave and come back a sweep later, and when a long hold fills the band, where they used to go and stay gone.
- Labels no longer depend on a launch: the same pictures give the same labels in the same places every time the app
  runs.
- A label that leaves no longer vanishes. It stays where it was and fades out, in the window, in Replay and in
  recordings' GIFs, so you can see what left, and new labels keep clear of it. Its peak stays whole in the held line
  until the label has gone, then goes at once, and the line joins it to the peak beside it with no dip to the noise
  between. A label that comes back while it fades returns to full. With the peaks shown as Box or Numbers, a peak's
  number tag that leaves fades out the same way.
- A label that just appeared is washed in your theme colour and fades to black, as a new row of the side list does, so a
  glance at a screen full of labels tells which one is new. Labels that appear together each wash, and so does a
  signal's label that comes back. Recordings' GIFs and Replay wash new labels too, for 4 seconds at the speed it
  happened, down to 2 seconds at 20×.
- **Peak sounds** play a sound for each label that comes on the graph and one for labels that leave, so you hear and see
  each change together. A new label shows dim until its sound, then lights up. New labels' sounds play in order, none
  skipped, and when several wait they catch up in quick runs, with no silent gaps. Labels that leave together begin to
  fade at once and play one leave sound as they fade, and labels that leave while it plays wait for it, then leave
  together. A sonar ping and its return may sound together, like an echo. Other sounds take turns, a leave sound coming
  as its labels are seen to fade. A label you add or take away by hand sounds at once. Peaks › Peak Sounds (⌥S) turns
  them on and off. See [Peak hold](docs/GUIDE.md#peak-hold).
- **Settings › Peak Sounds**, a section of its own under Peaks, turns the sounds on and off and chooses the sound for a
  label's coming and for its going, the sonar's first: Sonar, Sonar Deep Water or Sonar Short Pulse to enter, and Sonar
  Return, Sonar Shallows, Sonar Undertow, Sonar Abyss or Sonar Echo to leave, then the app's own, in the public domain
  and in named groups, and your Mac's. Each plays as you move over it. Enter volume and Leave volume go from 1 to 10,
  beginning at 5 and 1. At 10 every sound but the sonar's plays at one loudness, and the sonar's pings play 15 dB under
  its returns so small speakers don't buzz. Each step down is 5 dB quieter. A volume slider plays its sound as it rests
  a second at a level, and as it's let go. Peaks › Edit Sounds… opens the section.
- A speaker button beside Peaks in the toolbar turns the peak sounds on and off.
- Labels take the theme colour, with thicker, slightly translucent edges and arrows. A colour you chose before stays.
- Labels write a frequency in its own unit to three figures ("13.6 MHz", "5.75 GHz") and keep off the tinySA's own
  words on the graph and the left panel.
- After a change of span or band, the labels are read within seconds, where before they could go unread for minutes.
  Zero span's labels, which change every sweep, are no longer read over and over.
- The Peaks menu's choices have keys: None ⌥0, Labels ⌥L, Box ⌥B, Custom Labels… ⌥C and tinySA Markers ⌥M.
- The **Band** menu checks the band the tinySA sweeps, however it was set.
- With **tinySA Markers**, the side list builds up a row for each signal the tinySA's markers land on, with the tinySA's
  own levels, numbered by the marker on it now, and keeps it, grayed, once the marker moves on. It follows each
  placement at once, over USB, in a decibel unit and while no program is at work on the tinySA. The app leaves the
  markers alone while MEASURE runs.
- With **tinySA Markers**, Peak sounds play for the markers: an enter sound as a marker lands on a signal, and one leave
  sound for the signals they leave together. Before, the speaker showed on and nothing played.

### The side list

- **Side List** (⌘B) has a button of its own at the title bar's right and shows with any Peaks choice. Peaks › List
  from before is Labels with the side list on.
- A row opens as soon as a signal is seen in two sweeps and follows it while it's seen, through short dropouts. The
  list is no longer limited to Number of peaks.
- A row says how long its signal lasted ("7:42:58 PM + 2 secs"), and the CSV files and `peaks` add when it was first
  and last seen.
- A wideband signal, such as a Wi-Fi or LTE channel, is one row with its width ("5.775 GHz  78 MHz"), one row for
  each Wi-Fi channel. A width shows whole or not at all, and the row's tooltip has it either way.
- Every new row is washed in the theme colour for four seconds, and has a bar at the row's right in it for 10 seconds.
  **2 New** at the list's edge points up or down to new rows out of view and scrolls to them. A row is new only for a
  signal the list hasn't shown, so a signal coming back, or a wide signal formed from rows already listed, doesn't flash
  in the middle of the list or count as new.
- Frequencies show in their own unit, kHz, MHz or GHz, and the list keeps one width at each text size.
- The header is one row with Pause, **Number of peaks**, **Peak hold time** and **Save**. **Pause** stops new peaks
  and nothing else.
- The text comes in Small, Medium (the default) and Large, with **View › Larger Text** (⌘+) and **Smaller Text** (⌘−).
- Click a column head to sort by it, as in Finder.
- Right-click a row for **Copy**, **Copy Frequency**, **Copy Rows**, **Copy as CSV** and **Save Rows as CSV**, and drag
  over rows to highlight a run of them. **Save** saves the highlighted rows alone when there are some.
- The CSV files begin with how the peaks were measured, from the span and RBW to the Minimum height.
- The CSV files add **Width (MHz)**, **Origin** and **Input warning** columns.
- **Clear Peaks** empties the side list too.
- The rows under the pointer or highlighted have their peaks circled on the picture, markers too.
- VoiceOver reads each row's time, frequency, width, level and whether it's labelled, seen now or ended.

### Recording

- **Last recording** is a picture of a calm moment of the recording, its labels spread out in a few separate boxes,
  beside Replay and Record. It comes once, as the GIF is read, and nothing in the window waits for it or its glow. It
  glows as a new recording is saved, and shows **Saving…** while the GIF is written, or a spinner in a narrower toolbar.
- Rest the pointer on Last recording for a preview with the file's path. A click on its picture opens the GIF, as the
  path does. Option-click or right-click Last recording, or the preview's picture or path, for **Open in** the app that
  opens GIFs, **Show in Finder**, **Copy File Name**, **Copy Full Path** and **Copy Animated GIF**.
- Last recording opens the recording once, however often it's pressed.
- The editor has **Copy Frame** (⌘C), the picture at the playhead, and **Copy GIF** (⌥⌘C).
- The editor's choices beside the picture stay in one column wherever they fit the window's height, and go into two
  only where one would have to scroll. The editor opens with every choice in sight, in two columns on a screen too
  short for one, such as 1440 × 900.
- The recording editor's preview keeps its labels from frame to frame as the saved GIF does, and a paused frame shows
  the labels the GIF will have. A saved GIF gets the best labels however long that takes, and saving never holds up the
  window.
- A GIF made while the peaks were paused, or with a Peak hold time, labels what the window labelled.
- A GIF made with the command line or MCP dissolves a label as it leaves, and washes a new one, as the app's GIFs do, in
  the 24-hour clock if Settings has it.
- Labels in GIFs, captures and screenshots write the tinySA's level unit, such as "100 dBµV".

### The tinySA's set-up and Settings › Device

- **Settings › Device** describes the tinySA connected, with its model, firmware and connection, and the RBW, sweep
  time and attenuation it uses now.
- Its **Input pad** sets the tinySA's External gain for an attenuator on its input, so every level shows at the
  antenna. Reset leaves it as it is.
- **Settings › Recommended Setup › Sweep Points: 450** is new. The check at launch and Reset put 450 back.
- The check at launch no longer asks to hide or show Max Decay's trace. The window does it as it finds the tinySA, as it
  does when Peak hold time changes.
- Reset unlocks a locked display (DISPLAY › LOCK DISPLAY), and Escape closes the tinySA's menu while it's locked.
- The window says when the tinySA waits on its trigger, with **Set Trigger to Auto**.
- While MULTI BAND is on, Peak hold stands aside and the window says why, with **Turn MULTI BAND Off**.
- The reference level hold stands aside while MEASURE runs or Trace 1 shows SUBTRACT, ignores levels the input
  couldn't show, and puts AUTO back when a level it set didn't show in time.

### Overload protection

- **Settings › Recommended Setup › Attenuation hold** keeps AUTO attenuation calm. It raises the attenuation at once
  near compression and lowers it only after the hold's time. See [Attenuation hold](docs/GUIDE.md#attenuation-hold).
- **Attenuation: Auto** now puts an attenuation of 0 dB set by hand on AUTO, and the check at launch does it without
  asking. One set by hand above 0 dB is left as it is.
- The side list shows a level near the tinySA's compression point in orange, and one over it in red.
- A signal over the tinySA's input limit brings a message once, with a button that sets 20 dB of attenuation or more,
  unless the Attenuation hold is setting it. See [The tinySA's input](docs/GUIDE.md#the-tinysas-input).
- **Peaks › Check for tinySA Spurs** raises the attenuation for a few sweeps to tell the tinySA's own signals from
  signals on air, and greys out their rows. See [The tinySA's own signals](docs/GUIDE.md#the-tinysas-own-signals).

### The command line and MCP

- `status` says the RBW, sweep time and External gain (`rbw`, `sweepTime`, `externalGain`), whether the tinySA waits
  on its trigger (`armed`), and `inputWarning` and `peaksPaused`.
- `peaks` replies add `firstSeen`, `lastSeen`, `durationSeconds` and `sweeps` (feature `peaks-seen`), and
  `inputWarning`.
- After a program's `menu`, `mode`, `text`, `load` or `recall`, the app reads the tinySA's settings again, so
  `status` has the new span, markers and paused state.
- Programs' screenshots and GIFs show the peaks as the window does, as Labels or a Box, and none over the tinySA's
  markers.
- A program's session opens as soon as the tinySA's console answers, so an MCP client's first call no longer waits
  minutes on a busy Mac.
- A screen a program opens on the tinySA, such as the signal generator's form, shows in the window within seconds.
- The command line says why there are no peaks with levels in Vrms, Vpp, W or RAW, and points a stuck `menu` to
  `tinysa-screen escape`.
- With FREQUENCY › SHIFT FREQ on, `status`, `sweep` and MCP's `get_span` say the frequencies are shifted and what the
  screen shows (`shift`), and the check at launch lists it.
- A capture draws no peaks of its own over the tinySA's own markers, as a screenshot doesn't.
- `status` and `capture` say when Trace 1 isn't live, as in MIN HOLD, an average, SUBTRACT or FREEZE, and where to set
  it back on the tinySA (`traceOne`). A capture then makes no peaks from another trace's levels.
- The docs say when a clean start's recording begins and how a program reads every counted sweep
  ([Starting clean](docs/COMMAND-LINE.md#starting-clean)).

### On a busy Mac

Nothing is lost when the Mac is busy or slow. It may come later.

- Quitting waits until the recording, the GIFs being made and programs' recordings are saved, however long that takes,
  and the window says so, with **Quit Now**. Up to 1.7 the quit went on after 15 seconds and the GIF was lost without a
  word. A quit that doesn't wait leaves no files of an unsaved GIF behind.
- At a quit, programs' recordings get their peaks' frequencies and levels, and every program's closing commands are
  sent, Quit Now or not.
- Control-C on the command line's own session, or in its console, saves its recordings with their labels read and puts
  the analyzer back, however long that takes, and says so. A second Control-C quits at once. Up to 1.7 the labels got
  3 seconds, and the peaks came without frequencies or levels.
- The Python module's `ask()`, and a session's `open()` and `close()`, wait as long as the work takes. Up to 1.7 they gave
  up after 120 seconds. `open()` and `close()` take a `timeout` if you want one, and `close()` never stops a helper
  that's still saving.
- When the Mac falls behind reading the tinySA, every sweep still gets its own picture for the peaks and recordings,
  where two sweeps read in one go shared one. Pictures wait to be stored for minutes rather than being skipped after
  40, and if the Mac is ever that far behind, the window says so.
- After a setting changes, the sweeps drawn before the tinySA's whole screen comes back are read for peaks once the
  scale shows it didn't change, and pictures that may still show the old trace are never read as levels.
- The window never stays on an old picture while new ones keep coming.
- A click's release waits for the tinySA's drawing however long a busy Mac takes to read it, so the click isn't lost,
  and a slow drawing is no longer taken for one without end.
- A program's recording waits for every sweep's levels still on their way, so its peaks come from the exact levels.
- A program reading every sweep with `trace` gets each sweep, also when the Mac fell behind the tinySA's drawing and
  its read was held back. That sweep's levels come from its own picture, marked `"source": "screen"`, and `unread`
  counts them. Up to 1.7 such a sweep was only counted as missed. The Python module's `Sweep` has `source`.
- `peaks`, programs' recordings and MCP wait for a reading of the screen's labels however long it takes, so their
  peaks come with frequencies and levels. Up to 1.7 they gave up after 90 seconds, which the first reading after a
  macOS update can take on a busy Mac.
- The Ref level hold and the Attenuation hold no longer let go of a level that shows late on a busy Mac. The Ref level
  hold counts its wait from when the tinySA answered, not from pictures still coming from before, and the Attenuation
  hold asks the tinySA for its attenuation and lets go only if that says another level.
- A value typed for the tinySA's keypad stays when an earlier click shows late on the keypad's line.
- A program that feeds the window its pictures keeps making them while the app is busy, and when it leaves out a click
  that came too late to type on the tinySA, the window says so.
- **Custom Span** and **Save Current Span** wait for the span on the screen to be read, and the window says it's
  reading. Up to 1.7 they gave up after 2 seconds, and Save Current Span saved nothing.
- Replay shows every frame, however long the window is held up.
- A clean start's recording waits for the cleared picture, so the GIF never begins with the traces from before.
- MCP's `status` waits for the app's answer, and says the app didn't answer rather than that it isn't open.
- `--show`, sessions and MCP wait for the window as long as the app is opening, and say it's still opening.
- Control-C on a `record` with its own span stops and saves it when the app was slow to say what it supports.
- The `analyzer.back` event waits for the span to be read rather than leaving it out.
- While the recording editor works out the GIF's peaks for new choices, its preview says so, and **Copy Frame** waits
  for them rather than copying the peaks from before.

### Fixes

- A span the tinySA can't sweep is refused with the reason, and the span stays as it was: with ENABLE ULTRA off, a span
  above 900 MHz turned into zero span at 900 MHz without a word. This goes for the Band menu, `sweep` and MCP's
  `set_span`.
- The peaks no longer start over when the tinySA's trigger arms or goes back to AUTO, or Trace 1 is set to TABLE→TRACE.
  The extra line in its panel moved the unit's word up, and the app took it for another unit.
- tinySA Screen takes much less of the Mac's CPU while signals come and go. The side list draws again only what changed,
  the labels are laid out only when their peaks change, the picture comes in the display's colours, and nothing is drawn
  while the window can't be seen, the peak hold, sounds and recordings carrying on. While another program uses the
  tinySA, checking when it lets go no longer takes a steady 9% of a core. A side list row is built again only when what
  it shows changes, not with every sweep that sees its signal. As rows come, the list no longer goes through all of them
  to count the new ones out of sight or to place their tooltips. The seconds Instant replay memory keeps take about 40%
  less memory, and less time to pack. The side list's work on each sweep no longer grows with the rows the session
  has kept: a sweep looks at the open and labelled rows alone, and one that changes only rows' values draws again just
  the rows in sight, so a long session at idle takes a fraction of the CPU it did. A program that reads the tinySA's
  levels on every sweep no longer costs over 1% of a core for the app to find each reply.
- A drag by the title bar from one screen to another keeps the window under the pointer on macOS 27.
- The window opens on the screen it was on after that screen's menu bar or Dock changed.
- A label leaving stays in the picture when the window changes size, never over the toolbar.
- A label beside its peak no longer flashes an arrow for a moment while the labels are laid out again.
- The reference level hold works again with the tinySA's level in dBµV or dBmV. Since 1.7.1 it did nothing there.
- The title bar's symbols are sharp on a screen without Retina.
- The tinySA's yellow readouts are no longer taken for signals or for the live trace.
- Keys typed for the tinySA's keypad while the clicks that open it are still on their way wait for it, and go in
  order. Up to 1.7 they were lost.
- ⌫ with characters of the tinySA's own on a keypad's line taps its erase key once for each and once more to cancel.
  Up to 1.7 it could tap once too often, on the graph after the keypad closed.
- A span set on the tinySA's own keypad starts the peak hold over as the keypad closes. With the tinySA's menu still
  open, the labels could show the frequencies of the span before for over a minute.
- Two side list rows no longer show one signal at once.
- A hopping reader's neighbouring channels are no longer read as one wide signal.
- The tinySA's own signal at 0 Hz and its skirt make no peak, row or wide signal.
- After tinySA Markers, the held line no longer starts flat at the graph's old bottom.
- A trace that moves after a few still sweeps no longer brings the frozen Trace 1 message over and over.
- Pressing Peaks, Traces or Band with VoiceOver opens the menu at once.
- While the Mac is slow to say whether another program has the tinySA's port, the window says it's checking.
- A side list scrolled to its bottom stays there as the window changes size, and its rows line up under their column
  names.
- If macOS refuses to move the window from a drag, the app's log says so.

## 1.7.1 (2026-12-09)

- A drag in the empty space around the picture, above and below it or beside it when the window's shape differs from
  the picture's, moves the window, with any tool and from the click that brings the window forward too. It did
  nothing, though nothing of the tinySA's is there. A click there still does nothing, and the window's edges still
  resize it.
- A ⌘-click on a small peak beside a big one labels the small one. The click took the highest point of the held line
  within 20 of the tinySA's pixels, which near a big peak was a point on its steep side, so it labelled the big peak or,
  with that one labelled, played the error sound. It now takes the line's point nearest the click, and follows the line
  up to that point's own top.
- ⌘-click a label you added by hand, on its box or its peak, to take it away. It's gone from the list, and from
  screenshots, GIFs and what programs read from then on, and a GIF's own hold doesn't bring it back. A ⌘-click on a
  label Peak hold picked still plays the error sound.

## 1.7.0 (2026-12-08)

### In the window

- Type a value on the Mac's keyboard while the tinySA's number keypad is open, and press Return: `915M` on FREQUENCY ›
  CENTER, `-30` on REF LEVEL. The value shows on the keypad's line as you type, in the tinySA's own digits, and Return
  sets it and closes the keypad, as the keypad's own unit key does. The units are the keypad's (on a frequency keypad m
  is MHz), and a key the keypad doesn't have beeps. ⌫ erases what you typed, and with nothing typed it's the keypad's
  erase key. Enter on the number pad works as Return. It needs a tinySA Ultra on USB with firmware v1.4-109 or later
  ([Typing a value](docs/GUIDE.md#typing-a-value-on-the-tinysas-keypad)).
- Finish a typed value with a click on the keypad's unit key in the window, as on the tinySA: type 52 and click M for
  52 MHz. Once you've typed, the keypad's other keys in the window work on your value too, and keys you clicked before
  typing count: click 5, type 2 and press Return for 52. A double click on a unit key sets the value once, and a value
  changed on the tinySA itself while you type takes the place of yours.
- Peaks near the noise floor no longer get labels next to strong signals. A peak still needs 6 dB over the floor, and
  now also a third of the way up to the strong peaks, the average of the highest three quarters of the 20 highest. In
  an RFID GIF whose reader peaked at +8 dBm over a floor at −73 dBm, the labels from −62 dBm down went, and the
  reader's skirts from −59 dBm up stayed. On a quiet band nothing changes, and a few very high peaks don't hide a
  signal well over the floor. Settings › Peak hold sets both, **Minimum height** (6 dB) and **Relative height** (33%),
  for the window, GIFs, `peaks`, `trace --peaks` and MCP ([Peak hold](docs/GUIDE.md#peak-hold)).
- With Peaks › tinySA Markers, a strong peak's marker no longer runs into the markers' readouts at the top of the
  tinySA's graph, where neither could be read. The tinySA writes the readouts two to a row, one row for one or two
  markers and four for eight, with nothing behind them, and they can't be hidden. tinySA Screen now raises the
  reference level by whole divisions, as far as the highest marker needs to keep its peak under the readouts' text,
  and lowers it again, or puts AUTO back on, about 3 seconds after the markers need a division less; Clear Peaks puts
  AUTO back on at once. With eight markers and the small waterfall, the readouts take the graph's top 60 pixels, 25 dB
  at 10 dB a division, so a reader's marker at −10 dBm under AUTO's +10 dBm takes the level to +20 dBm. Fewer
  markers, set by Settings › Peak hold › Number of peaks, leave more room. It waits while a program holds the tinySA or works with it, so a program's scale doesn't
  change under it ([Peak hold](docs/GUIDE.md#peak-hold)).

- Deleting the tinySA's markers at the tinySA (MARKER › MODIFY MARKERS › DELETE) brings Peaks back to what it was
  before tinySA Markers, Peak hold or None, and the window says so. Markers turned on at the tinySA switch Peaks to
  tinySA Markers and turn Peak hold off, and nothing switched it back, so once they were deleted neither showed, even
  after a relaunch. Over USB, it takes two pictures of the whole graph with no marker on it, and the tinySA's own list
  with none on (`marker`), so a marker the picture can't tell keeps Peaks as it is. tinySA Markers chosen in the Peaks
  menu go back the same way, also when Trace 2, which holds their peaks, is turned off, as their markers don't show
  then ([Peak hold](docs/GUIDE.md#peak-hold)).
- A marker turned on at the tinySA after tinySA Markers shows again. Turning tinySA Markers off left each marker on
  trace 3, which goes off with them, and the tinySA keeps a marker's trace when its MARKER menu turns it on again, so
  the marker was drawn nowhere. They're now put back on trace 1 as they go off.
- The tinySA's Trace 2 is hidden while peaks are kept for under a minute (Peak hold or tinySA Markers, with a Peak hold
  time of 10 or 30 seconds). Its Max Decay holds a peak about 20 seconds and then fades, so beside a 30-second hold the
  green started fading just before the label went, which looked like a fault. It stays in Max Decay for programs
  (`data 1`), and a hold of 1 minute or more, Until Cleared or Peaks › None shows it again. The window hides or shows it
  as you change these, and Reset, the check at launch and programs' set-ups go by the same rule
  ([The tinySA's setup](docs/GUIDE.md#the-tinysas-setup)).
- With Peaks › tinySA Markers, each peak now stays its whole Peak hold time, wherever it lands. tinySA Screen started
  the markers' held trace over every Peak hold time, so a burst lasted anywhere from a moment to the whole time,
  depending on when it came, and every other trace started over with it, Max Decay too. Now the tinySA keeps catching
  every burst, and tinySA Screen lowers each point of the held trace once the live trace hasn't come back to it for the
  Peak hold time, as a label goes. Nothing else starts over, and no sweep is cut. The markers go on the peaks the held
  trace shows, by Peak hold's rule, one to a signal, never on a flank, kept through a change of Peak hold time, marker 1 on the highest and the others in the List's order as they come, at the frequency the
  tinySA's own tracking would give. Markers with no peak to mark are turned off, so no readout shows a marker left at
  the span's start, and the readouts take less room. Each marker stays on its signal while it's held, so the readouts
  stay put. While a program has a session open, and once tinySA Screen quits, the markers follow the peaks themselves
  as before. A Trace 2 frozen at the tinySA (TRACE › FREEZE) is left as it is. With levels in dBmV, dBµV or dBV the
  held trace is let go as in dBm; in V, Vpp, W or RAW it stays in Max Hold and the markers follow the peaks themselves,
  as they do while tinySA Screen can't read the graph's labels ([Peak hold](docs/GUIDE.md#peak-hold)).
- The peaks' frequencies are right toward the right edge of the graph. tinySA Screen spread the span over one column
  fewer than the tinySA draws it over, so a peak near the right edge read up to one point high, 58 kHz on a 26 MHz
  span.
- Peak hold no longer holds the noise 10 dB high for a hold time just after tinySA Screen sets the reference level.
  As the live screen came back after the change, the window's copy of the screen showed the new labels over the trace
  at the old levels until the next whole picture of it. Peak hold and the reference level hold pass those pictures
  over now, in recordings' peaks too. Recordings, GIFs and the window still get every picture.
- **Max Decay** in the title bar (⌘D), left of Waterfall, shows or hides the tinySA's Max Decay trace in one click:
  Trace 2, or Trace 3 with Peaks › tinySA Markers. It's pressed in while the trace shows, and a change made at the
  tinySA or by a program shows in it. It sends `trace N view on` or `off` alone, which starts nothing over, and leaves a
  trace in another mode as it is. Your choice wins over hiding it for a Peak hold time under a minute, through Reset,
  the check at launch and programs' set-ups, until you choose other Peaks or, while peaks are kept, Peak hold time
  crosses 1 minute. View › Max Decay does the same ([The tinySA's setup](docs/GUIDE.md#the-tinysas-setup)). As the
  window narrows it says **Decay**, right after Clear Peaks says Clear, and later shows its picture alone.
- **Waterfall** in the title bar has its name beside its picture, as Max Decay has, and shows the picture alone, right
  after Max Decay's, when room runs out.
- The title bar's buttons that can't be used show their words and pictures faint but readable in dark mode. They came
  out nearly the colour of the title bar, and Waterfall on, while a program held the tinySA, darker than its own fill.
- **Clear Peaks** is also the last item in the Peaks menu, enabled whenever the title bar's button is.
- Shortcuts with one modifier where it makes sense: Peak Hold ⌘P (was ⌥⌘P), Clear Peaks ⌘⌫ (was ⌥⌘⌫), Waterfall ⌥W
  (was ⌥⌘W, as ⌘W closes the window), and Pen ⌘I, for ink (was ⌘D), so Max Decay has ⌘D. Clear Peaks, Max Decay and
  Waterfall act from the main window, as Replay does. In a text field ⌘⌫ still deletes back to the line's start and ⌥W
  still types ∑, and in Edit Band List ⌘⌫ removes the selection. Stop & Save (⌥⌘R), Stop & Copy (⌥⌘C) and Reset tinySA
  Setup (⌃⌘R) keep theirs.
- A click that brings tinySA Screen forward, with another app in front or another of its windows, now only does that: it
  doesn't tap the tinySA, ring the pointer, start a stroke or press a note's button. Clicking anywhere to bring the app
  forward opened the tinySA's menu. The next click taps as before, so in a call, click the window once to bring it
  forward. A drag from that first click is the same drag as in the window in front: from a marker or the trigger line it
  moves them on the tinySA, on its menus, forms and keypads it slides the value, with the pen it draws, and elsewhere on
  the graph it moves the window. Held still, or a right-click, it only brings the window forward.
- Drag on the tinySA's graph to move the window, from the grid, the panel at the left, the readouts at the top, or the
  frequencies and the waterfall under the grid. A drag that starts on a marker or on the trigger line still moves it on
  the tinySA, as the tinySA's own touch screen picks them up, and a click on any of these taps as you let go, which
  does what a touch there would. On menus, keypads and the tinySA's other screens, a drag goes to the tinySA as before. With
  Send Clicks to the tinySA off, a drag anywhere on the picture moves the window ([Using the analyzer with your
  mouse](docs/GUIDE.md#using-the-analyzer-with-your-mouse)).
- ⌘-click near a peak of the held line that has no label to label it by hand. Its label is filled in the labels' colour
  with black words, stays as long as its peak is held, and comes on top of Number of peaks. It shows in Labels, Box and
  List (its number filled there), screenshots, GIFs and replays, and recordings' peaks say `byHand` for it. A ⌘-click on
  a peak already labelled, where there's no peak, or with Peaks › None or tinySA Markers plays the error sound ([Peak
  hold](docs/GUIDE.md#peak-hold)).
- **Help › Keyboard Shortcuts** lists every shortcut in one window, grouped and named as the menus name them: the main
  window's, the recording editor's, Custom Span's and Edit Band List's.
- Peaks › tinySA Markers holds their peaks on Trace 2 in Max Hold, so the markers and their readouts are green, which
  reads better than Trace 3's magenta. Max Decay moves to Trace 3 meanwhile, hidden by the same rule, and goes back to
  Trace 2 with any other choice. Trace 4 is left as it is. While the markers are on, `data 1` reads their Max Hold. A
  hold on Trace 3 from an earlier version moves to Trace 2 when tinySA Screen finds the tinySA
  ([Peak hold](docs/GUIDE.md#peak-hold)).
- With the tinySA's levels in another unit (LEVEL › UNIT), the peaks, the List, its CSV file, `peaks` and MCP say it
  ("−58 dBµV") instead of dBm, and the peaks start over as the unit changes. The Ref level hold no longer sets the
  reference level by hand from levels in another unit taken for dBm (+120 and +130 in dBµV), and puts AUTO back on
  as the unit changes. In V, Vpp, W or RAW the peaks and the hold stand aside
  ([The tinySA's setup](docs/GUIDE.md#the-tinysas-setup)).
- As tinySA Screen finds the tinySA, it reads the tinySA's setup and makes the check at launch first. Only once you've
  answered its question does the Ref level hold change the reference level, and do the app's markers move, so the
  check no longer lists a level the app set as one set by hand. A level the hold set that a busy tinySA showed seconds
  late is held again, and lowered or put back on AUTO as any held level is, instead of being left set by hand.
- With Peaks › tinySA Markers, a marker you move, by dragging it on the tinySA's screen or in the window, or with the
  tinySA's jog lever, stays where you put it. tinySA Screen places the others on the remaining peaks and no longer
  moves that one back, until Clear Peaks, another span or another Peaks choice gives it back. A drag in the window
  keeps it at once, and a marker moved at the tinySA is seen within a few seconds, from the tinySA's own list of its
  markers ([Peak hold](docs/GUIDE.md#peak-hold)).
- With Peaks › tinySA Markers and the Ref level hold on, the reference level is tinySA Screen's to set. The check at
  launch no longer asks about a level set by hand, and Reset no longer puts AUTO back on under the markers' raise. A
  level set by hand that either finds is kept while the markers need the room, and AUTO goes back on about 3 seconds
  after they need a division less ([The tinySA's setup](docs/GUIDE.md#the-tinysas-setup)).

### For programs and scripts

- Replies with levels (`peaks`, `trace --levels`) say the tinySA's level unit (`unit`, "dBµV") when it isn't dBm.

- While the window's Peaks shows tinySA Markers, `data 1` reads Trace 2 with each level kept the Peak hold time after
  the live trace last reached it. tinySA Screen doesn't lower its levels while a program's session is open, so a
  session sees them only rise ([Sessions](docs/SESSIONS.md#reading-sweeps)).
- A program's set-up no longer turns off the trace that holds the markers' peaks when Peaks › tinySA Markers is
  chosen while the set-up reads the tinySA. It goes by the Peaks menu as it is once the read is done.

- `record --clean-start` and `record-start --clean-start` start a recording with nothing from before
  ([#13](https://github.com/tolgabalci/tinysa-screen/issues/13)). It waits for a quiet spell on the live trace (2 s
  with nothing 15 dB above the noise floor, up to 60 s: `--quiet-for`, `--quiet-below`, `--quiet-wait`), clears the
  tinySA's held traces, Trace 2's Max Decay among them, and begins with the fresh sweep after, holding its peaks from
  there. The tinySA has no clear for one trace, so Traces 3 and 4 start over too. Another program's hold, or the
  person keeping the tinySA, is checked again just before the clear, and Control-C during the wait stops it with
  nothing recorded. The reply's `tracesCleared`, `quiet` and `quietWaited` say what it did. Requests take
  `cleanStart`, `quietFor`, `quietBelow` and `quietWait` ([Starting clean](docs/COMMAND-LINE.md#starting-clean)).

- `--min-height DB` and `--relative-height P` change which peaks get labels for one command (`peaks`, `trace
  --peaks`, recordings, `capture`, `screenshot`), as `minHeight` and `relativeHeight` do in a request and
  `min_height` and `relative_height` in the Python helpers' `peaks`, `follow`, `screenshot` and recordings.
  `version` lists `peak-heights`.

- The Python helpers' `StandIn` takes `text VALUE` as the firmware does: it sets an open keypad's value and closes it
  (`typed` lists the values), and with no keypad open the next keypad opened closes at once. It answers a clean start
  as the app does (`clean_starts` lists them).

### For AI agents

- `record` and `record_start` take `clean_start`, with `quiet_for`, `quiet_below_dbm` and `quiet_wait`, so a GIF starts
  without the green trace's peaks from before ([For AI agents](docs/MCP.md)). A read-only server doesn't offer it.
- `screenshot`, `peaks`, `record`, `record_start`, `capture_last` and `read_sweeps` take `min_height_db` and
  `relative_height_percent`, which change which peaks get labels for one call ([MCP](docs/MCP.md)).

### Documentation

- The command line's `send 'text 915M'` sets an open keypad's value, and what it does with no keypad open
  ([The analyzer's console](docs/COMMAND-LINE.md#the-analyzers-console)). MCP's `send` doesn't pass `text` on.

### For contributors

- The stand-in analyzer draws the tinySA's own number keypad over its live screen and takes `text` as the firmware
  does (`--number-keypad`), and goes back to a form after a keypad the form opened (`--keypad-in-form`). Its keys work
  as the firmware's, typed digits drawn on its line, and a signal touches a key as on the analyzer's own screen
  (`--device-key`).
  `scripts/live-check.py` has a thirteenth edge case, values typed and keys clicked on the keypad the window's way
  (`TINYSA_SCREEN_TYPE_ON_KEYPAD`), also with the session held up after each release
  (`TINYSA_SCREEN_LATE_RELEASE`). The showcase types keys on a keypad's picture (`TINYSA_SCREEN_SHOWCASE_TYPING`).
- The stand-in analyzer draws Trace 2 in Max Decay over its made-up band (`--trace`), held as the firmware holds it,
  and starts every trace's hold over after a `calc`, as the firmware does. `--bursts-while FILE` makes the busy band
  quiet whenever the file isn't there. `scripts/live-check.py`'s fourteenth edge case records clean starts on it and
  looks at each GIF's first frame.

## 1.6.5 (2026-12-06)

### In the window

- The tinySA's Version screen (CONFIG › VERSION) no longer makes tinySA Screen lose the tinySA. While that screen
  shows, the tinySA waits for a touch with its sweep stopped, and a command its sweep runs gets no answer for 20
  seconds. tinySA Screen took the screen for the graph and asked for the tinySA's set-up as its menu closed. It took
  the missing answer for a lost connection, and then said "The tinySA doesn't answer over USB. Switch it off and on",
  again each time it found the tinySA, until the tinySA was restarted. Now it knows a screen with no graph on it: it
  shows it, sends it nothing but your clicks, and draws no peaks over it. Click the picture to close the Version
  screen, as a touch on the tinySA does. The Band menu, Reset and the Trace menus wait until the graph is back, as
  they do while a keypad is open.
- Esc, and `escape` for programs and AI agents, close the tinySA Ultra's Version screen with one tap on its first line.
  Both said they couldn't close it. Escape still leaves alone every other screen it doesn't know, as a tap there can
  act: on firmware v1.4-345 a tap on UPDATE FIRMWARE?'s button starts the update. The Version screen is told by its
  form (lines of white words on black from one left edge, the first in a larger font), not by its words.
- tinySA Screen quits while its question about the recommended setup is open, and answers it Not Now. Since 1.6.0, while
  that question was up, ⌘Q, a quit from another app or from macOS (logging out, a Homebrew upgrade) and `kill` did
  nothing, as macOS doesn't quit an app past an open sheet. The app had to be force quit. While the quit waits for
  programs that use the tinySA, the tinySA's markers don't switch Peaks to tinySA Markers, as you didn't choose them,
  and Don't ask again isn't saved. If the quit is cancelled, the question is asked again.
- A quit also goes through while any other question of tinySA Screen's is open, and answers it Cancel, so nothing
  changes. That's Take the tinySA Back's questions, Band › Save Current Span as a Band, Peak hold's question about
  Trace 1, and in their own windows the editor's question about deleting the recording, Band List's reset and Custom
  Span's band name. Each held every quit until it was answered, as the question about the recommended setup did. The
  question about quitting while programs use the tinySA, asked as you close the window, is asked again for the quit, so
  logging out waits for your answer as it does for any quit while programs use the tinySA.
- The question about quitting while programs use the tinySA goes, and tinySA Screen quits, once they've all gone. It
  stayed up after the program it named had ended.
- Opened onto the tinySA's Version screen, or onto a keypad, tinySA Screen makes Trace 1 live and asks about the
  recommended setup once the graph is back. It asked the tinySA for its setup at once, which that screen doesn't
  answer, and after 30 seconds gave up on both until the tinySA was found again.
- A command the tinySA doesn't answer no longer counts as a lost connection while its console still works. On a
  screen that waits for a touch with the graph still on it (the end of a calibration, a picture from the SD card),
  tinySA Screen now keeps the tinySA, says the tinySA didn't answer, and goes on once it answers again, 20 seconds
  later at most. The picture stands still meanwhile.
- Peak hold stays on at the first launch. A tinySA at its defaults shows marker 1, and the Peaks menu switched to
  tinySA Markers, with Peak hold off, two pictures after the tinySA was found, before the question about the
  recommended setup could be answered. Now the markers wait for the answer. Set Up turns them off and Peak hold carries
  on, and after Not Now the Peaks menu switches to tinySA Markers as before.
- Custom Span keeps the width of a span that lies outside the tinySA's range, such as one set on the tinySA above
  6 GHz, and slides it back into the range. It used to open as a span of 1 Hz at the range's edge, and so did a span
  typed there.
- A click on the picture while Send Clicks to the tinySA is off says so, with its shortcut. Nothing happened, and
  nothing said why.
- Turning View › Send Clicks to the tinySA on or off (⌘K) says so over the picture, and so does the switch in
  Settings. Nothing in the window showed the change until a click on the picture.
- A number typed on one of the tinySA's keypads shows alone in the window, as on the tinySA. The keypad's hint, such
  as its range ("0 Hz to 12.072GHz"), stayed behind the digits. The tinySA clears the rest of the line with fills that
  run 4 rows past the bottom of its screen, which its display cuts off. tinySA Screen took them for damaged regions and
  dropped them. Measured on a tinySA Ultra+ ZS406 on v1.4-345.
- Clicks are no longer sent to the tinySA's touch calibration screen (CONFIG › TOUCH CAL). The tinySA stores a click
  sent over USB there as a calibration point, with the screen's coordinates in place of the panel's readings, and saves
  a wrong calibration after the second one. The window now says to touch the marks on the tinySA itself, and clicks go
  through again once that screen is gone.
- The GIF editor works out its **Estimated GIF size** again when **Number of peaks** changes. It kept the size measured
  for the number before, though each label adds to the file and an eleventh peak puts the box in two columns.
- Reset, the check at launch and the Band menu turn the tinySA's MULTI BAND off only on firmware where its button's
  place in the menu is known, v1.4-109 to v1.4-345. They pressed FREQUENCY › MULTI BAND by its place whatever the
  firmware, and on a version with another menu that press would have hit another button. On any other version MULTI
  BAND is left on, and the window says to turn it off on the tinySA.
- While a program feeds the pictures, Custom Span takes the tinySA's range from the model it last named over USB, so a
  ZS407's chart goes to 7.3 GHz. It used to go by the USB product name, which is the same for every tinySA Ultra, and
  stopped at 6 GHz.

### For programs and scripts

- On a tinySA Ultra's screen with no graph on it, `waitscan` is refused with `keypad`, as while a keypad is open: the
  tinySA doesn't sweep there.
- The Python library's `LiveScreen` draws a number typed on a keypad as the tinySA shows it. It counted the fills that
  clear the rest of the line as damaged regions and dropped them, so the keypad's hint stayed behind the digits.
- A screenshot, a recording, peaks or levels asked while the tinySA waits on its screen (a keypad, its Version screen)
  go on at once, the tinySA's setup left as it is. Each first waited 30 seconds for a read of the setup that such a
  screen doesn't answer.
- A `touch` that a program's request leaves down is released as the request ends, 0.4 seconds after the touch at
  least, so it's a tap. While a touch is down the tinySA doesn't sweep, and its release, sent in a request of its own,
  could be refused while another program held the tinySA. The tinySA then stopped sweeping until a release went
  through, and a program waiting for a sweep meanwhile got none. A `release` in the same request also goes 0.4 seconds
  after its touch at least, as a click in the window does. Sent back to back, the tap could go unseen, and the Version
  screen stayed. [docs/COMMAND-LINE.md](docs/COMMAND-LINE.md) and [docs/SESSIONS.md](docs/SESSIONS.md) say to send a
  touch and its release in one request.
- A command for the tinySA's sweep (`data`, `sweep`, a setting) that gets no answer no longer ends with the tinySA
  taken for gone. Its reply says `timeout`, with how long it waited. The job's other commands for the sweep aren't
  sent, each with `timeout` and why, as each would hold the tinySA's console for 20 seconds; `status`, `marker` and
  the like are still sent.
- A long recording's memory stops growing after its first ten minutes. While a program records (`record-start`,
  `record --seconds`), the frames older than ten minutes, which is as far back as the window can ask, go to a file in
  the temporary folder, and the peak hold's history with them; both are read back as the recording ends. Before,
  frames stayed in memory until 256 MB of them were counted, an hour and a half in, and took half as much again as
  was counted; and every change of the peak hold stayed for good, 16 KB at nearly every sweep while the hold has a
  period. A recording grew by 5 MB a minute at first and by more than 1 MB a minute for as long as it ran. Its GIF and
  its peaks are the same, and recordings of ten minutes or less are kept as before.
- Saving a long recording's GIF takes about 20 MB more as it's made, where a 30-minute recording's took 150 MB more.
  The GIF's bytes are let go of as they're written to its file, and the peak hold made again for it keeps only its
  last ten minutes in memory.
- A `record` still running when its program goes away, its session is interrupted or the app quits is saved with what
  it recorded, and the session's `files` name it. It was thrown away, while recordings from `record-start` were saved
  in the same cases.
- `close` works in a session. The window closes when the session ends, if a program opened it and nothing else is
  using it, and the reply says so. It used to wait 2 seconds and fail with `busy`, naming the session that asked.
  Without `--json`, `close` now says what happened to the window. It printed a recording's line, "Saved : 0.0 s, 0
  frames".
- `clear-peaks` without `--id` clears all the session's peaks inside `session -- COMMAND`, as a session's own request
  without an id does. The command line refused it there with "Name the recording with --id ID". In words it now says
  "Peaks cleared at" and the time, where it printed an empty "Saved" line.
- `record` on the span as it is says what it set up on the tinySA first: `setUp` with `--json`, and "Set up first as
  recommended" in words. It set the tinySA up, but only a `record` with `--start` and `--stop` said so.
- A recording's `notes` say when the picture stopped, why, and when it came back, for `record`, for a recording stopped
  with `record-stop`, and for the seconds `capture` saves. Only a `record` with a span of its own, or one asked for on
  the control socket, noted it, so the other GIFs held the last screen without a word.
- `trace` exits by its failure's code when it fails before its first sweep: 3 with a keypad open, say. Through the open
  app it printed the failure and exited 0, and with the window closed it exited 1 whatever the code.
- `peaks --follow` exits by its failure's code, whether its first line failed or a later one did, as any failed command
  does. Through the open app it exited 1 for any first line that failed and 0 after a later one, and with the window
  closed 1 whatever the code.
- `peaks --follow` refuses `--above`, `--start` and `--stop` as usage errors that point to `--until-above`. It took
  them and followed every peak all the same.
- `peaks -o FILE.png` labels the peaks the reply lists: with `--above`, or `--start` and `--stop`, the other peaks are
  left out of the picture too. The command line left them out of the reply only, after the app had made the picture. A
  `peaks` request takes `start` and `stop` for this, in hertz, the span left as it is.
- `send --stdin` stopped by Control-C or another signal before its hello says so in a reply with `cancelled`, its only
  line. It printed `session.closed` as its first line, with the window closed while the tinySA's setup was read, and
  with `--hold` while it waited for the hold. An event can no longer come before the hello either.
- `record --json` on the span as it is no longer has `"id":"record"`, the command line's own name for its recording.
  `peaks -o FILE.png` says in words where the PNG was saved, and its reply has the picture's `width`, `height` and
  `bytes`.
- `version` lists three new feature names: `peaks-range`, `record-kept` and `session-close`.
- A keypad opened on the tinySA while a program waits for a sweep no longer stops the tinySA's console from answering.
  The tinySA runs `waitscan` and `wait` in its console's own thread, which doesn't check for a keypad, and with one open
  no sweep comes, so the console answered nothing more, `status` included, until the keypad was closed on the tinySA.
  tinySA Screen sent the wait when no sweep came and its picture didn't show the keypad yet, as when it opened during a
  `trace`, which then said "The tinySA didn't answer." Now it first asks the tinySA with `sweep`, which the tinySA
  refuses at once while a keypad is open, and refuses the wait with `keypad`. 1.6.4 sent the wait even with the keypad
  in the picture.
- A program's `wait N` gets N seconds and 10 more for its answer. It got 10 in all, so a longer wait ended with
  `timeout`.
- A screenshot asked just after another command no longer waits about 10 seconds now and then. As the live screen
  comes back on after a command, tinySA Screen has the tinySA send a picture of its screen. A screenshot asked while
  that picture was on its way asked for one of its own, which came whole but went unseen about one time in six. The
  screenshot then waited 8 to 11 seconds and paused the sweep for a picture. Now it takes the one it asked for.
- A program's `data` from a NanoVNA is read over the live screen at the first try. NanoVNA-D lists a point a line as two
  numbers, which was taken for text from among the screen's regions, so each read was sent twice and then done with the
  live screen paused. Not tried on a NanoVNA yet.
- tinySA Screen keeps the sweep time it has learned when the Mac falls behind on the live screen. A drawing read back to
  back with the one before it and then held up took a good time away each time it went on, so a sweep could be taken to
  last several times longer: a paused tinySA was then noticed later, and a lost reply waited for longer.
- A program that closes its sending side on the control socket and then goes away is noticed within 10 s. Once it had
  been seen with its sending side closed, tinySA Screen took it to be waiting for good, so a long `record` or a wait for
  a hold ran to its end with its session and hold kept. The command line's own sessions could meet this as they ended.
- The Python `StandIn` takes the commands firmware v1.4-333's command table has, and only those. It answered
  "measure?" to `measure`, and the same to `restart`, `channel` and 21 others the tinySA takes, and it took `avg` and
  `dfu`, which the tinySA answers with "avg?" and "dfu?".
- The Python `StandIn` with `keypad` set refuses `vbat`, as firmware v1.4-333 does, and answers the commands the
  firmware's shell answers under a keypad (`marker`, `frequencies`, `ext_gain`, `trigger`…). It answered `vbat` and
  refused those.

### For AI agents

- A `record` call the client cancels saves the GIF with what it recorded, as a `record` does when the agent goes away.
- After you quit tinySA Screen, an agent's next call opens it again without taking the focus, as its first call does,
  and the call's result says so. Until now the MCP server answered `unavailable` until you opened the app yourself. To
  keep an agent from the tinySA, stop the agent or remove the server from its app.

### For contributors

- A release is a draft until the notarized app is in it. The Release workflow creates the release as a draft, and
  `scripts/release.sh` uploads the notarized zip, publishes the release, then updates the Homebrew cask. For 1.6.4 the
  workflow's build, signed ad hoc, was the download for 45 minutes.
- `scripts/check.sh` runs what CI runs, from a clean checkout of a commit: each step of the CI workflow, the artifact
  it uploads, and the release notes a tag would publish.
- `scripts/standin-analyzer.py` answers all of the firmware's shell commands as its shell does, and a test holds it
  and the Python `StandIn` to the firmware's command table.
- The stand-in analyzer opens the tinySA's Version screen on SIGHUP, as the firmware's source has it: the screen
  cleared, the sweep stopped until a touch, `capture` answered, and any other command for the sweep held 20 seconds,
  then "Command timeout". `--wait-keeps-graph` makes it a screen that waits the same way with the graph still on it.
  `scripts/live-check.py --review-case 10` checks both.
- The stand-in analyzer draws its Version screen in the firmware's form, the name in a larger font, and
  `scripts/live-check.py --review-case 10` closes it with `escape`.
- While a touch is down, the stand-in analyzer holds every command for the sweep, `capture` included, 20 seconds and
  then answers "Command timeout", as the firmware's touch_wait_release runs none of them. `scripts/live-check.py
  --review-case 12` checks that a touch a program leaves down is released.

## 1.6.4 (2026-12-05)

### In the window

- Clicks on the right side of the picture reach the tinySA again. Since 1.4.0 the peak list stayed in the window while
  hidden and took every click in a strip 150 points wide along its right edge, where the tinySA's menu buttons are:
  only their left edges, PAUSE's check box say, still worked. A hidden list is now out of the window. 1.6.3's change to
  how a click is held never reached these clicks.
- The pointer over the picture is the hand again after it comes back from the next screen. With the window's right
  edge on the edge of a screen, a pointer coming back that landed in the last point before that edge, as a mouse moving
  at an ordinary speed often does, got macOS's arrow there, and the arrow stayed over the whole picture until something
  else made the window set its pointer again, the first peaks say. The picture's pointer area reached into the window's
  resize band, where macOS shows its two-headed arrow; it now stops 4 points short of the window's edges.
- **Ref level hold**, in Settings › Recommended Setup, keeps the graph from moving up and down with every strong
  signal. On AUTO the tinySA raised the reference level a division as a burst came near the top of the graph and
  lowered it as soon as the burst was gone, so the whole graph and the waterfall's colours jumped with each one. Now
  tinySA Screen keeps the level AUTO raised it to, raises it further for a stronger signal, and turns AUTO back on once
  nothing strong has come for a while and no recording is running. By default that's as long as Instant replay memory
  keeps, so neither a replay nor a recording shows the graph drop back after a rise. Off leaves AUTO to the tinySA.
- **Multi Band: Off** is in Settings › Recommended Setup, so Reset and the check at launch turn the tinySA's MULTI
  BAND off and put back the last span tinySA Screen saw. MEASURE › HARMONIC turns MULTI BAND on and MEASURE › OFF
  leaves it on, so the tinySA kept sweeping the harmonics' bands, and neither Reset nor the Band menu could change it.
  A band chosen while it's on now turns it off first.
- Settings › Recording's **Keep in memory** is now **Instant replay memory**.
- The menus in the title bar show their keyboard shortcuts at the right, as the menu bar does, and each button's
  tooltip starts with its shortcuts. Where a button has several, each is on its own line with what it does.
- **Stop & Copy Recording** (⌥⌘C) stops a recording and copies its GIF without the editor, as Stop & Save (⌥⌘R)
  saves it.
- New shortcuts for the buttons that had none: **Waterfall** (⌥⌘W), **Reset tinySA Setup** (⌃⌘R) and **Open Last
  Recording** (⌘O), in the View and File menus too.

### For programs and scripts

- `status` says when tinySA Screen holds the reference level, and when AUTO goes back on (`referenceHeld`,
  `referenceAutoAt`). The setup counts the hold as AUTO, and a session that sets the reference level itself has it to
  itself until it ends.

## 1.6.3 (2026-12-03)

### In the window

- Clicks in the window reach the tinySA on every Mac again. Since 1.4.0 each click is held down for at least 0.4 s so
  the tinySA sees it, and while it was held tinySA Screen stopped reading the live screen. On a Mac whose USB keeps
  little of what the tinySA sends meanwhile, the tinySA's drawing waited, and the release came before it looked for
  the touch, so clicks went missing, all but while it was paused. Now the live screen is read the whole time a click is
  held, and the release waits until the drawing under way is done.

## 1.6.2 (2026-12-02)

### In the window

- **Attenuation: Manual** is in Settings › Recommended Setup, so Reset, the check at launch and programs' set-up turn
  the tinySA's AUTO attenuation off, at 0 dB. On AUTO a strong signal makes the tinySA add attenuation, which lifts its
  noise and the whole trace until the signal goes. Trace 2 and the waterfall jumped with it, and the peak hold caught
  the raised noise as peaks.

### For AI agents

- `read_sweeps` gives each sweep its own peaks, found in that sweep's levels. They were the peaks held since the call
  began, so a strong burst stayed in every later sweep.
- `peaks` with `image` returns a picture labelled with exactly the peaks it returned. It was a screenshot labelled with
  the window's held peaks, older ones and ones the call left out too.
- The words with `peaks` say the numbers came from the measured levels when they did. They said "read from the screen"
  either way.
- With `above_dbm`, or the command line's `--above`, an empty list says no peak reached that level. It said the trace
  stayed within 6 dB of its noise.
- `record`, `record_start` and `clear_peaks` say that a recording starts with the peaks the window holds, and that
  `clear_peaks` just before starts it with none. The server's instructions say how old each tool's peaks can be.
- `screenshot` says its labels are a running recording's or the window's held peaks, so they can be older than the
  call.
- The descriptions of `peaks` and `screenshot`, and the server's instructions, say the analyzer's own green trace, in
  Max Decay, can show signals from before the call.
- `status` says the app's build as well as its version, in its reply and its words, so an agent can tell which build
  answers.
- `--read-only` no longer says the analyzer won't change. Its tools still apply the Recommended Setup first unless
  `reset` is false.
- The server answers `resources/templates/list` with an empty list. Codex asks for it, and logged an error without it.
- Arguments that take a whole number refuse a fraction: `sweeps: 1.5` read one sweep, and `count: 1.5` was taken.

### Documentation

- The README's MCP section has steps for Claude Code, Claude Desktop, Codex and the ChatGPT desktop app, each in a
  block that opens when clicked, and more things to ask. Codex and the ChatGPT app share one list of servers, and in
  the ChatGPT app its tools work in Codex and Work chats. Claude Code and Codex can also add it themselves when asked.

### For programs and scripts

- A set-up's `setUp` can list "Attenuation: Manual". tinySA Screen sends `attenuate 1`, then `attenuate 0`, since the
  tinySA's `attenuate 0` leaves AUTO on while AUTO is at 0 dB. After another program's `attenuate auto`, an agent's or
  script's session turns AUTO off at its next set-up, though a session doesn't read the analyzer mid-work. After a
  program's `attenuate` with a level, the setup is read again.
- A session's `peaks` request takes `above`, and `output` and `scale` for a picture of its own peaks.

### For contributors

- `scripts/mcp-check.py` checks this release's MCP fixes against the stand-in analyzer.

## 1.6.1 (2026-12-01)

### In the window

- Peak hold starts on, showing labels. It was off until you clicked **Peaks**.
- The recording editor starts with Speed at 10×, Number of peaks at 10 and Peak hold time at Entire recording. They
  were 1×, Settings' number of peaks and the window's Peak hold time. Once you save or copy a GIF, the next one still
  starts with the choices you made.

### Documentation

- The README is shorter, with a picture for each part. A new section on the MCP server says what registering it means
  and how to register it in Claude Code and Claude Desktop. Every menu, key and setting is in the new guide,
  [docs/GUIDE.md](docs/GUIDE.md).

### For contributors

- The debug showcase also pictures Edit Band List (`TINYSA_SCREEN_SHOWCASE_BANDS`) and drags the editor's start back
  before it plays (`TINYSA_SCREEN_SHOWCASE_DRAG_TO`), without a window on the screen.

## 1.6.0 (2026-12-01)

### In the window

- With Peaks as a box or as a list beside the screen, each peak's number sits right above its peak, centred, where
  there's room (it sat at the peak's right), and follows the labels' rules where peaks crowd: higher with an arrow, or
  aside. A peak at the graph's top has its number beside it. Screenshots and GIFs show them the same way.
- The list beside the screen orders its peaks by time (the clock at its top: the oldest at the top, the newest at the
  bottom and followed as they come) or by level (**dBm**: the strongest at the top). Choosing one scrolls to where it
  starts, and the choice is kept. **Save** writes the list in the order shown. A window near the screen's right edge
  moves left for the list as it comes, so the list is never off the screen.
- A GIF that plays faster than it happened says so: "20×" under the screen, left of the date (clear of the bar and of
  END OF RECORDING), or, with nothing under the screen, in the graph's top right corner. **Show speed** in the
  editor (**Speed** in Settings) turns it off; it's on unless you do.
- A GIF played faster with every frame (Frames a second at Full, `--fps full`) shows each picture that came, the last
  one too when the recording stops just after it.
- Programs can work through tinySA Screen instead of taking the analyzer over, with the window open or closed. The
  window names the program and what it's doing in the title bar; while it holds the analyzer, the controls that would
  disturb it (clicks on the picture, Escape, the Band menu, Custom Span's Set, the analyzer's own markers) are locked,
  each saying why. You still come first: **View › Keep the tinySA to Myself** makes programs wait until you let go,
  naming who waits, and **View › Take the tinySA Back…** asks a program to let go, and a minute later can end its hold.
- With a program feeding the pictures, the Band menu, Custom Span's Set and `tinysa-screen sweep` work: tinySA Screen
  borrows the analyzer from the program for the few seconds a span takes, as any program can, and the program carries
  on at the new span. 1.5.0 refused them.
- Peaks › tinySA Markers works with a program feeding the pictures too, and the tinySA's markers and Peak hold never
  show together. The program is told the window's choice and keeps every marker off while Peak hold shows, and Peak
  hold waits the second or two the program takes. Markers turned on at the tinySA switch the Peaks menu to tinySA
  Markers, so it shows which is on. A program that neither follows the choice nor lends the analyzer keeps its own
  markers. Once it has failed to lend, the choice is grayed out until it lends the analyzer for a span (asked again a
  minute later), and Peak hold pauses while its markers show, with a note saying why.
- Markers turned on at the tinySA while Peak hold shows (or by a click on the picture) are noticed even within seconds
  of choosing Peak hold, and Peak hold pauses from the first picture that shows them. In 1.5.0 the two showed together
  for two pictures, and markers that stayed were never noticed.
- Another choice in the Peaks menu while a program has borrowed the analyzer turns the tinySA's markers off once
  tinySA Screen has it back. 1.5.0 left them on, and its menu went back to tinySA Markers.
- Settings › Recording: **Keep in memory** and **Stop recording after** offer 10 minutes, and both are 5 minutes now
  (they were 1 minute and 2): on a new Mac, and once on every Mac as 1.6.0 first opens, whatever they were set to.
- Custom Span:
  - Only a click on the start frequency under the analyzer's graph opens it. The rest of that line is the analyzer's
    again, as on the tinySA itself: the word STOP switches the line to center and span and back, and a click on the
    stop frequency picks it. 1.5.0 opened Custom Span there too.
  - Hold ⌘ or ⌥ (or Control) while dragging a handle to place it without snapping to a band's edge. A handle no
    longer jumps by half its width as it's grabbed, and one dragged far off the window no longer crashes the app.
  - Width buttons make the span 1 MHz to 2 GHz wide around its center, in one click; the span's own width is
    outlined in yellow.
  - The start, stop, center and width boxes follow the handles as they're dragged, all four of them: the one last
    typed in kept its old value, and so, at times, did the start. A click on the window's background ends the typing
    in a box.
  - Drag a box left or right to change it (⇧ faster, ⌥ finer), or click it to type: Return uses what's typed and
    stays in the box, Escape puts it back, and Return with no box being typed in sets the span.
  - A number typed alone is GHz under 10 and MHz from 10 (`2.4` is 2.4 GHz, `915` is 915 MHz); kHz only when written.
    The band list's boxes take numbers the same way.
  - The scroll wheel zooms the chart, as a pinch does, and the picker says what the bar along the top and its white
    box are, and how to zoom and move along. The zoom buttons name the stretch they show (3–6 GHz on a ZS406).
  - Set is **Set Span on tinySA**, and says when it borrows the analyzer; Cancel becomes **Close** once a band is saved.
  - ← and → move a line along the chart (⇧ faster, ⌥ finer), and I and O set the start and stop at it, as in the GIF
    editor.
  - The chart's chip for LoRa, RFID and the other ISM bands says **LoRa, RFID, ISM**, as the Band menu names those bands
    (it said ISM and RFID), and its 915 MHz band lists LoRa first too.
- The GIF editor's top says how to trim in the words video editors use: drag the yellow handles, or move the playhead
  with ← and → and press I or O to set the In or Out point. The line under it, in gray, says how far before Record the
  recording goes, and stays the same as you trim (it said how much further back the start could go, which changed with
  every drag).
- The GIF editor shows the estimated GIF size at its top right, above its choices, in large type with "Estimated GIF
  size" beside it, so it stays in view however far the choices are scrolled. Resolution, Speed and Frames a second come
  first, as they weigh most on the size. It's worked out again only for a choice that changes the size noticeably (the
  trim, Resolution, Speed, Frames a second, the peaks shown or not, the strip under the screen there or not), not for
  the peak hold time, New peak capture, Loop, the pause at the end, or a label more or less in a strip that stays.
- In a wide editor window the choices take two columns, and those that fit share a line (the two resolutions, for one),
  so there's less to scroll. In a tall one they go under the picture, in three columns or two, spread evenly and
  centered under it (closer together as the window narrows), so the picture can take the window's width. The groups of
  choices have more room between them.
- With Loop off, Pause at the end is turned off, in the editor and in Settings: a GIF played once stops on its last
  frame for good, END OF RECORDING under it, and Plays in counts no pause. The editor's picture stops there too.
- The editor keeps its choices for the next GIF once you save or copy one: Resolution, Speed, Frames a second, the
  peaks, their number and hold time, the labels and how it plays; the next editor starts with them, all but the trim,
  and Stop & Save uses them. Cancel keeps none of the changes made (they were kept as they were made, Speed and Frames
  a second not at all).
- Resolution's sizes are **Large** and **Actual** (they were Sharp and Small), in the editor and in Settings, and **Hold
  each level** is **Peak hold time** in both. In the editor, **On the screen** is **Peaks**, its None, Labels and Box on
  a line of their own, and **Under the screen** is **Labels**, with Date and Time on one line.
- The window's peak hold can keep each level from 10 seconds to 24 hours (10 and 30 seconds; 1, 2, 3, 5, 10, 15 and 30
  minutes; 1, 2, 4, 8, 12 and 24 hours), or until cleared, in Settings › Peak hold time and View › Hold Peaks For; it
  offered 10 seconds to 5 minutes. A long period's hold keeps its levels in stretches of seconds rather than a second at
  a time (a day's in stretches of 2.4 minutes), so it takes a few megabytes, not a gigabyte, and lets a level go at most
  one stretch before its period is over. So does a program's recording with a long `--peak-hold`.
- After Save (or Copy) in the editor, the toolbar says "Saving…" (or "Copying…") where its **Last recording** link is,
  until the GIF is written: the link opened the GIF before it meanwhile.
- The editor's **Peak hold time** offers 1 to 5 minutes, a minute apart, or **Entire recording** (it offered 10 seconds
  to until cleared, as Settings did for the window). Until you choose one, it starts at the window's period when you
  stopped, 1 minute where that was shorter and Entire recording where it was longer. Neither
  it nor Frames a second has a note under it any more: what Frames a second's said is in its tooltip.
- Choosing Peak hold again after tinySA Markers no longer holds the markers' readouts as levels:
  the hold took the lower lines of eight markers' readouts (four lines over the graph's top) for the trace while the
  markers were going, and kept them at about the second grid line. The window's hold, and its GIFs, pass over every
  picture with the analyzer's markers on it.
- **tinySA Markers** follow Settings: as many as it labels, up to the analyzer's eight (a note says so past
  eight), changed at once when Settings changes. They hold their peaks: on the analyzer's trace 3 set to Max Hold, which
  tinySA Screen starts over every Peak hold time (Until Cleared: when Clear Peaks is pressed, which shows for them too),
  and puts back off with them. They followed the live trace, holding nothing. With trace 3 already on at the analyzer,
  they follow the live trace as before, and a note says why; with a program feeding the pictures too (starting the held
  trace over would borrow the analyzer every Peak hold time).
- Up to 20 peaks labeled (it was 9), in Settings, the editor and the command line; past ten, the box lists them in two
  columns.
- Settings › Peak hold › **24-hour time**: "17:05:32" in the labels, the box, the list, screenshots and
  GIFs, whatever the Mac's clock.
- The GIF editor's Peaks has **Number of peaks**, Settings' number until you save a GIF with another.
- A **Waterfall** button in the title bar turns the analyzer's waterfall on and off, pressing its own DISPLAY ›
  WATERFALL for you; its tooltip says where that is on the tinySA. It shows whether the waterfall is on from the
  picture. It isn't pressed while the tinySA is paused, when its WATERFALL button is SINGLE SWEEP.
- **Replay** in the title bar (⌫) plays the minutes tinySA Screen keeps right in the window: "5 minutes replay" in large
  letters as it starts, each picture in turn at up to 20 times its speed (slower only when the Mac can't keep up, none
  left out), with the peaks as they were shown then (labels, a box, or the list's numbers), then on through the
  pictures that came meanwhile to the live screen. Esc, ⌫ or a click stops it. How fast it plays and how far behind it
  is show at the bottom, where "Live" comes as it ends, clear of the peaks' labels; its title is drawn over them.
- **Trace 1** to **Trace 4** in the title bar (and View › Traces) show and set each of the analyzer's traces: off,
  live, or as its TRACE › CALC has them (Max Hold, Max Decay, Min Hold, the averages, Quasi-Peak), read from the
  analyzer as a menu opens. Trace 2's menu marks Max Decay as recommended.
- Peak hold reads Trace 1, so Trace 1 is made live whenever the tinySA is found. Changed at the tinySA, Peak hold goes
  off with a note and **Make Trace 1 Live**, and comes back when Trace 1 is live again. Choosing Peak hold while it
  isn't asks to make it live.
- **Reset** in the title bar sets the tinySA up as recommended, only what differs: Trace 2 in Max Decay, Traces 3 and
  4 off, the small waterfall, no MEASURE, no markers, sweeping (not paused, TRIGGER on AUTO), the spectrum analyzer, levels
  in dBm, a span (not zero span), the reference level on AUTO. Trace 1 with SUBTRACT counts as not live, and so does
  Trace 1 frozen (TRACE › FREEZE), seen from the window's pictures. Settings ›
  Recommended Setup chooses which. The first time the tinySA is found each launch, what differs is
  listed and set up if you choose Set Up (**Don't ask again** stops the question).
- A measurement running on the tinySA (MEASURE), told from its screen's left panel, no longer switches Peaks to tinySA
  Markers. The window says so, with **Turn MEASURE Off**. With the tinySA a signal generator, the window says why its
  picture isn't updating, with **Switch to Spectrum Analyzer**.
- Band › Edit Band List: a band just added has its name selected, ready to type over, and a name typed is kept when you
  click or tab away (it was kept only with Return).
- The analyzer's TRACE menu, its buttons in the traces' colours, is seen as a menu like the others: the peak hold took
  its yellow button (the live trace's colour) for the trace, and labelled its top as peaks.
- A click on a note at the bottom of the screen, or where one was until a moment ago (its button as the note times
  out), no longer reaches the tinySA as a touch on what's under it.
- In a narrower window the title bar's buttons give way in steps instead of going into a » menu: Clear for Clear
  Peaks, T1 to T4 for the Trace buttons, then one Traces button for the four, no window title, then their pictures
  alone, one at a time and only as many as the window needs: Reset, Clear, Band, Replay, the Last recording link as
  GIF, Record, Traces and Peaks. At the narrowest the gaps between them narrow and their outlines tighten, so they all
  fit even at Actual Size with the link showing, and the window never gets narrower than they fit.
- The title bar's buttons light up under the pointer, and each shows clearly while it's pressed (Reset showed nothing).
- A title bar button that can't be used shows its picture dimmed, like its words: the Waterfall button, on while
  another program had the tinySA, was an empty square. In light mode the pictures dim behind another window too.
- Escape closes the tinySA's SD card file browser (its X), its keyboard for a name (clearing the name first, so
  nothing is renamed or saved) and the box it shows for a file it can't open. It never touches a screen it doesn't
  know: the touch calibration screen, where every touch is stored, or a form of large buttons such as LEVEL CAL, which
  it could have taken for a menu.
- Peaks that a label would show alike, at the same megahertz and decibels, get one label between them, timed from
  when the signal began: a signal's two tips, or one that went on for seconds. Each had a label, the same words twice.
- Reset starts the peak hold over. Sweeps that came while the tinySA showed other labels (zero span, say) no longer
  join the hold when the span comes back: after zero span, the held line showed zero span's levels across the band.
- Save Screenshot (⌘S) and Copy (⌘C) play the Mac's screenshot sound (unless its interface sounds are off) and flash
  the picture white for a moment.
- Settings, menus, tooltips and messages name things plainly and say what to do: Progress bar, Elapsed and total
  time, Label color, 24-hour time. Peaks › The tinySA's Own Markers is now **tinySA Markers**, and View › Control
  the tinySA by Clicking is **Send Clicks to the tinySA**.
- The title bar's pictures are drawn whole: the foot of Reset's arrow and the edges of Record's ring were cut off.
  Pointer and Pen sit side by side.
- A double-click on the title bar (or Window › Zoom) fills the screen, the picture as large as it fits, and another
  puts the window back; it had stopped at the picture's shape, and a second double-click could leave it as it was.
  Dragging an edge keeps the shape, and once the window is as tall as the screen it can still be dragged wider.
- A pen stroke whose mouse-up never arrived ends as the next stroke begins, so it fades like the others, and Replay's
  title never takes a click meant for the picture.

### For programs and scripts

- Screenshots, recordings, peaks and levels set the tinySA up as recommended first (what Settings › Recommended Setup
  checks, only what differs), unless they say `--no-reset` (MCP: `"reset": false`) or their session changed the
  analyzer's settings itself; peaks and levels always get Trace 1 live. The reply's `setUp` lists what was set. With
  the command line alone, a session reads the setup as it opens, before its hello, so setting up never cuts a sweep
  of the program's work nor holds it up.
- `tinysa-screen capture --seconds` (and the control protocol's `capture`) goes up to 600 seconds, as far back as the
  app can now keep.
- `tinysa-screen status` reports the span Reset sets. It kept the span read before (zero span's 4 Hz, say) until the
  app read the span again.
- `escape`, and a screenshot or capture, with a keypad, the SD card's file browser or a form open on the tinySA answer
  at once, right after another command too. They waited 8 s for a sweep drawing that doesn't come there, so `escape`
  took 10 to 13 s to close the browser. After each touch `escape` looks at the screen at once, and again until the
  touch has taken effect, never touching again before: a second X on the browser would land on the graph's stop
  frequency.
- After the tinySA showed its SD card's file browser or its keyboard for a name, a screenshot or a capture waited 8 s
  for a sweep's drawing to go with, until the app found the tinySA again: the browser's buttons and the keyboard's keys
  were taken for the graph's grid, its first cell at the screen's left edge, where no sweep's drawing begins.
- `tinysa-screen mcp` is an MCP server for AI agents: status, screenshots, the span, peaks, recordings, sweeps, and
  (when allowed) console commands and a hold, each through the app, the person first. A change waits 30 s at most
  while the person keeps the analyzer, then fails (`held`); a hold is let go at once when the person asks for the
  analyzer back between calls; the app isn't opened again once the person quit it. Each call goes to the Mac's log.
  [docs/MCP.md](docs/MCP.md) has its tools, options and rules.
- A program's session (`send --stdin`) says what each line is: its first is a hello (the protocol's version, the app's
  and the command line's versions, who holds the analyzer), each reply carries its request's `ref`, and each event its
  name (`hold.wanted`, `analyzer.gone` with why, `analyzer.back`, `peak.appeared`, …), a number (`seq`) and a time
  (`t`). Requests asked with a ref that don't use the analyzer's console (stopping a recording, `record`, `capture`,
  `peaks`, `status`, `version`) run beside the commands after them, so making a GIF no longer holds up the analyzer's
  next sweep; a screenshot takes its picture in order and waits for the screen's labels beside them.
  [docs/SESSIONS.md](docs/SESSIONS.md) describes the whole protocol, and Python's `Session`
  ([integrations/python](integrations/python), also inside the app) speaks it, with a stand-in for tests that need
  neither the app nor an analyzer.
- `tinysa-screen session -- COMMAND` runs a script in a session, the script's own calls part of it; in one,
  `purpose`, `on-end`, `picture`, `hold` and `mark` change it. A session's connection to the app takes its
  requests itself, as `send --stdin` does, so programs in any language can talk to the socket directly.
- Holds a session can let go of and take back. `on-end` commands are sent however the session ends, the app quitting
  too; quitting the app, or closing its window, while programs use the tinySA asks you first. Recordings left running
  are saved. A pause the session left is undone (`menu 1`, never `resume`, which would start the max holds over).
  Requests waiting for the analyzer say what for, and go on in the order they came; `session.closed` says how a session
  ended, what it saved and what it sent. A recording's id is its session's own: another program can't stop or clear it.
  `--show --close-after` closes the window again as the session ends, when it opened it.
- With the window open, a session's reads go between the analyzer's sweeps over the live screen, the analyzer sweeping
  on, so every sweep is in the window and its GIFs. On a tinySA Ultra sweeping 902–928 MHz with its waterfall on, that's
  a read about every 1.0 s, against 1.4 s pausing for each. The reads the analyzer answers between sweeps (`data`,
  `vbat`) are sent as a sweep's drawing begins, so none cuts a sweep short, and `data 2` gives that sweep's levels
  whole, its `t0` and `t1` (on the `waitscan` before it too) when that sweep began and ended. Settings go the paused
  way. A session holding the analyzer can turn the live screen off for its hold instead (`picture`, a picture every N
  sweeps).
- `tinysa-screen trace` streams each sweep's levels (JSON or CSV) with when it began and ended, and `missed` counts
  any that went by unread. With `--peaks`, each sweep also has the peaks held from its levels. A recording while every
  sweep's `data 2` is read lists its peaks from those exact levels (`"from": "data"`), and so does `peaks`:
  frequencies to a sweep point, levels to 0.01 dB. A stream that fails before its first sweep ends with
  `sweeps.ended` all the same, saying why (`code`). A session's program that doesn't take its sweeps in time loses
  the oldest only past ten minutes' worth, and is told (`sweeps.dropped`).
- `send`'s replies to `data`, `frequencies` and `scan` list their numbers (`values`), and a screenshot's reply has
  the span it shows.
- `send` has `--keep-going`, a setting read back gives its `value` (a value the analyzer can't take is `refused`), and
  commands sent together go to the analyzer as one job. Requests that don't use the console (stopping a recording,
  `peaks`, `status`) run beside it.
- `--count` (and a request's `count`, the MCP tools' `count`) takes up to 20 peaks; it took 9.
- A command for the analyzer's shell over the live screen (`status`, `version`, a setting read back) goes while a sweep
  is measured, never just as a drawing begins, when the analyzer would drop its reply.
- Captures go as a sweep's drawing begins, so they run between two sweeps: the one that brings the live screen back
  after a hold with it off (with the first drawing that's a sweep's own, the live screen on first) and a
  screenshot's (with the next drawing). Before, such a capture broke off the sweep under way, its first points going
  into a max hold no read returned. With the live screen off for a holder, a picture comes after each of its sweeps, as
  the sweep ends; one each so many seconds only when asked (`every`), since that breaks off the sweep under way.
- The first read after a hold with the live screen off reads the first sweep after the `menu 1` that resumed the
  analyzer. Before, when the live screen came back after the analyzer's redraw as it resumed, that sweep's drawing was
  taken for one that might not be a sweep's, and the read went with the next: one sweep after the hold, its max hold
  among it, went unread at most GIF starts. A read asked while that sweep is still being drawn (the program slow, the
  Mac busy) gets it when there's time left to send it with the drawing (feature `first-sweep-read`).
- A recording's and `peaks`' peaks come from the reads only when each sweep they show was read, counted sweep by
  sweep. Otherwise they're the screen's, and `unread` says how many weren't read (feature `data-peaks-exact`). A
  sweep's times are when its regions came, not when a busy Mac parsed them, and a sweep's drawing the Mac paused
  reading in the middle is still one drawing, not two sweeps.
- Reading the analyzer keeps up on a busy Mac, with the window out of sight. While the app holds the analyzer it tells
  the Mac not to slow it down: with its window behind others, the display asleep or the screen locked, macOS held the
  app's threads at a low priority from 30 s after it started, and with other work keeping the Mac busy the reading
  fell behind (feature `no-app-nap`). The reading itself is lighter: a command's echo (which the analyzer's shell
  drops while it draws) is looked for only where a region's name isn't whole, and the work on each picture (packing it
  for GIFs and the last minute kept, the window's peak hold) is done beside the reading, in order. Held up all the
  same, it reads all that's waiting before it parses it, and takes each sweep's drawing from where the analyzer begins
  one, so sweeps that come back to back are counted one by one, and `unread` stays exact. A recording's and
  `capture`'s replies count pictures let go when the Mac is far behind (`framesLetGo`, feature `frames-let-go`). A
  read's reply that isn't numbers alone (text from among the screen's regions) is read again, never given as levels.
- A recording's and `peaks`' `unread` and `from` hold in more cases: a drawing whose reading the Mac held up just after
  a parse is still one sweep (its rest read from the USB driver's backlog), not two; a read whose reply was lost or
  wasn't levels, sent again with the next drawing, leaves its sweep unread rather than read; a faster measuring (a wider
  RBW set at the analyzer, no program saying so) is learned, so reads' `t0` and sweeps' ends follow it; and a keypad or
  menu over the graph as the live screen starts no longer hides where each sweep's drawing begins. Far behind the stream
  (what the Mac's USB driver kept, seen or not: a drawing that may have begun while the Mac held the reading up counts
  as far behind), a read goes with a drawing only with a quarter of a drawing still to come, else with the next one, a
  sweep later: never with a drawing already over, cutting the next sweep or taking its levels. A read whose reply comes
  after a later sweep's drawing is that sweep's. A recording started while a sweep is drawn (an agent's `record` beside
  a program's reads) has that sweep's levels too, as its GIF shows that sweep; a read that comes after a recording's
  wait for reads on their way leaves its sweep unread; and a recording of hours counts every sweep it shows. A sweep
  counts as read once its levels reached the recording (feature `unread-exact`).
- GIFs from the command line and other programs have everything the strip can say unless told otherwise (`--no-date`,
  `--no-time`, and new `--no-elapsed`, `--no-progress`, `--no-speed-label`, or `--no-strip` for none of it), and tinySA
  Screen's peaks held over the screen as the window holds them (`--no-peaks` turns them off). A line under the screen
  says your words (`--caption TEXT`), or the session's purpose as it changes (`--caption-purpose`). `--scale 1|2` sets
  the size (`--actual` is 1 and `--large` 2, as the editor names them; `--small` and `--sharp` still work). A program's
  recording builds its peaks up for the whole recording (`--peak-hold S` makes them fade), and its reply lists every
  peak it held, with when it came, its highest level and when, and why one stopped being held. `record --seconds` has no
  upper limit, and past 256 MB of frames in memory a long recording keeps the rest in a temporary file. Playing faster:
  `--speed`, `--fps` (`full`: every frame), `--min-playing`.
- Control-C stops a recording and saves it, one with a span of its own too, the span put back (`record --until-stopped`
  records until then). Through the open app a second Control-C quits at once, the app still saving the GIF; with the
  window closed a second saves it at once without waiting for the screen's labels, and a third quits. A program's
  recording of hours writes its GIF as it's made, and keeps its peak hold's state only when it changes: seldom on a
  quiet band held until cleared, but most sweeps with a fading hold (`--peak-hold`) or a busy band. Its end holds no
  more of it unpacked than a frame at a time (a 30-minute recording at 20× took 630 MB more as it ended). A recording
  running as the screen's size changes (another analyzer) ends there with what it has, saying why.
- A recording's peaks say how they were judged: why one stopped being held (`"cleared"`, `"no longer a peak"`), the
  clears, each peak's own `key` across events and the final list, and its segment. Replies with peaks say how the
  screen's labels read (`labels`), and while they're unread give no peaks from the screen at all, rather than an empty
  list (peaks from the analyzer's own levels need no labels). `peaks --follow --events` gives a line as a peak appears,
  rises or leaves.
- For scripts: `peaks --above L` (is the band quiet?) and `--until-above L` (wait for a signal); `wait --picture`;
  `-o -` for the standard output, and the Save-to folder when there's no `--output`; `--dry-run`; `console`, the
  analyzer's console in a terminal; `completions zsh`; `help COMMAND` for each command, and `help json` for the session
  protocol. A command's `--name` is the program that ran it unless given (a script's own name, not its interpreter's).
- A failure always has a code (`usage`, `unavailable`, `busy`, `held`, `keypad`, `refused`, `timeout`, `unanswered`,
  `failed`, `unsupported`, `cancelled`), with `retry` when trying again can work and `field` when the request was wrong.
  Requests are read strictly, a misspelt field named. The command line's errors start with the code, and it exits 3 for
  "try again later". A waiting program hears a space every 10 s, so it gives up only on silence.
- `status` says who has the analyzer and who's waiting for it, what the person at the window is doing, and the span as
  last known. `version` lists features by names that stay the same from version to version, the Python module's folder,
  and the command line's own version (`cli`). When the open app is another copy than the command line (an update
  installed while it ran), any command says so, once.
- For programs working alongside the app ([docs/INTEGRATION.md](docs/INTEGRATION.md)): a feeding program lends the
  analyzer to tinySA Screen as to any program, and can follow the window's choice of the analyzer's markers (`markers`
  in the feed folder, `"markers"` in its state.json). The Python helpers have `Feeder.lend_requested()`,
  `Feeder(markers=True)`, `markers_wanted()`, `markers_stamp()` and `markers_done()` (a feeder holding the analyzer
  again after a lend says "on" until `markers_done()`), and `example_feeder.py` lends and follows the choice, before
  its first picture after a lend too and again each time the window writes it.

### For contributors

- `scripts/live-check.py` checks reads over the live screen with no analyzer and no window, on a stand-in for the tinySA
  Ultra's firmware (`scripts/standin-analyzer.py`), and `scripts/mcp-check.py` checks the MCP server the same way,
  through a debug build's own session behind the control socket. Tests never put a window on the screen. The live
  check's edge cases (`--review-case N`) include a USB driver handing on its backlog slowly (`--hide-backlog`) and a
  read held up before it goes (`TINYSA_SCREEN_LATE_SEND`, debug builds).
- The editor demo (debug builds) can set the editor to given sizes and screenshot its window
  (`TINYSA_SCREEN_EDITOR_POSES`). It opens a window: never in a test.
- The README's pictures come from the debug showcase (`TINYSA_SCREEN_SHOWCASE`, `_EDITOR` and `_SPAN`), which plays
  real recordings through the app's own window and editor and draws them, Custom Span too, without a window on the
  screen.
- The debug showcase checks the title bar at every width from 1,600 points to the narrowest and back, with and without
  the Last recording link (`TINYSA_SCREEN_SHOWCASE_TOOLBAR`). It reports any button or gap the toolbar leaves out, and
  each step's reckoned width against the real layout, and it pictures each step, without a window on the screen.
- The tests' screens include the tinySA's SD card file browser (with a file, empty, in DEL and REN modes), its
  keyboard for a name, and the box it shows for a file it can't open, captured from a tinySA Ultra+ on v1.4-333.
- Tests never open an analyzer on the Mac they run on: in a test, the instruments on USB are none unless a stand-in's
  port is named. The integration tests' fake feeder runs as long as its test, and the tests that leaned on a quick Mac
  (following peaks, the replay's speed, the keypad picture) allow for a slow one.

## 1.5.0 (2026-11-28)

- Peak labels sit right above their peaks, centred, the way a chart labels them. When a new peak comes up close to one
  that's labeled, its label goes higher, still centred, with an arrow straight down from the middle of its bottom edge.
  A label moves aside (a little at first, then with an arrow, then beside its peak, and below it last) only when
  there's no room above. Arrows always start at the middle of a label's edge, never at a corner, and no arrow crosses
  another or runs behind a label; in a thick crowd the labels line up in the order of their peaks. Labels keep off the
  held line where they can.
- Labels stay put from one sweep to the next, in the window and in GIFs: one moves only to make room for a new peak,
  or to go back right above its own when there's room again.
- The GIF editor has **Hold each level**, a slider with Settings' periods (10 seconds to until cleared), and a GIF
  holds its peaks for one period all through: the window's when you stopped, unless you choose another. A period
  changed while recording no longer shows in the GIF as the hold starting over partway; Clear Peaks still does, and
  so does the hold turned off.
- With New peak capture off, a GIF's hold carries on from the recording's, its peaks from before the GIF lasting as
  long as the GIF's period keeps them.
- Band › Custom Span: any span, picked on a chart of the bands in the analyzer's range, from AM radio to Wi-Fi,
  colored by what they're for, with what uses each one. Its yellow handles snap to the edges of bands; a band
  clicked is taken whole; the span can be typed as a start and stop, or a center and width, in any unit. Set sweeps
  it, and Save as Band adds it to the Band menu without closing the picker. The chart covers what the analyzer reaches,
  by its model. A band too narrow for its whole name shows a shorter one ("915 MHz ISM", "850 MHz uplink").
- Band › Edit Band List: the Band menu's bands to rename, retype, pick on the chart, reorder, add, remove or reset,
  with lines between groups. Bands saved in earlier versions come first.
- Peaks › The tinySA's Own Markers: the analyzer's markers on its highest peaks, in place of tinySA Screen's. Any
  other choice turns them off again, so the two never show together, and markers turned on at the analyzer itself
  turn the app's peaks off. Markers the app turns off are left not tracking, so one turned on again later stays where
  it's put.
- A click on the start or stop frequency under the analyzer's graph opens Custom Span instead of the analyzer's
  number keypad (⌥-click for the keypad). The word STOP still switches the line to center and span.
- The peak hold isn't drawn over the analyzer's keypad, whatever opened it, and only left of an open menu: in the
  window, in screenshots and in GIFs.
- An arrow from a peak label leaves the side it can leave most squarely, never at a slant of more than 50°: the bottom
  or top for a peak below or above, the left or right side for one beside the label.
- A label beside its peak without an arrow is never right over another peak, which it would read as the label of, and
  no label covers a smaller peak's top.
- `tinysa-screen status` says when a stopped recording is open in the editor and not saved yet (`editing` in its
  JSON). Quitting the app saves such a recording as the editor shows it. Recordings still running, the window's Record
  among them, were already counted ("Recording now").

## 1.4.0 (2026-11-28)

- Record starts before it's pressed, and Stop opens an editor. The app keeps the last minute of the screen in memory
  (Settings › Recording: 15 seconds to 5 minutes, or nothing), and a recording's GIF starts 5 seconds before Record was
  pressed (Settings: from when it's pressed, as far back as what's kept goes); the button shows the GIF's length so
  far. Stop opens the editor: the whole recording on a filmstrip, with the GIF between two yellow handles to trim it or
  to take in more of the seconds kept from before Record (dimmed, Record marked above them). The picture shows the
  frame at the playhead as the GIF will, date and time included, and follows a handle while it's dragged (⌥ for finer
  steps); Play loops the GIF. The keys are QuickTime Player's: Space, ← and → a frame (⇧ a second), ⌥← and ⌥→ to the
  GIF's start and end, I and O to set them at the playhead, and ⌘Z. Then Save (Return) or Copy (⌘C), with the date,
  time and size chosen and the file's size shown; Cancel asks before it deletes the recording.
- The editor is a window of its own, as large as the screen comfortably takes: on a 1440 × 900 screen its picture is
  1.5 times the analyzer's screen, on a larger one twice, its pixels shown whole, beside a column with the date, time
  and size, and the filmstrip runs the window's width. It can be resized, and the next opens at the size it was left
  at. The app's window stays where it is, still showing the analyzer, and Record can start again while an editor is
  open (each recording gets its own).
- Save to, in the editor: the folder the GIF is saved in, the Desktop at first. Type over it (a folder that isn't there
  yet is made when the GIF is saved), choose one with Choose…, or drop one on it; Save says when it can't save there.
  The folder a GIF is saved in is kept for the next, and for Stop & Save and screenshots (⌘S) too, so Settings no
  longer has Save to.
- With ⌥ held, Stop is Stop & Save (⌥⌘R): the GIF is saved as it is, without the editor. Quitting saves a recording
  running, or the GIF in each editor, as it is.
- GIFs keep real time in any player. They move on in tenths of a second on the clock, each moment the screen as it was
  then, so the time under the screen ticks exactly a second apart and, at their own speed, no image is shorter than a
  twentieth of a second. Before, images came at the frames' own times, some a few hundredths of a second long, which
  players can treat differently.
- Under the screen, at the left, the time into the GIF of its length ("0:10 / 2:30"), ticking with the clock at the
  right, in a progress bar that fills as the GIF plays (blue over grey, a step a second). Through a second no picture
  came from the analyzer, the times tick on in pink, white again with the next picture.
- The date under the screen starts with the day of the week, in capitals: "FRI, Nov 27, 2026", so a GIF watched later
  says what day it was. "END OF RECORDING" keeps clear of the date and time; on the original tinySA's narrower screen,
  where it ran into them, they step aside for the pause at the end.
- A pause at the end, 3 seconds unless set otherwise (0 to 10), holding the last frame with "END OF RECORDING" in red
  under the screen when it's longer than a second; and looping can be turned off, to play once. Both in the editor and
  in Settings, with the new count and bar, all on at first. With the date, the time, the count and the bar all off,
  the GIF has no strip.
- Speed in the editor, 1× to 20×: a minute at 10× plays in 6 seconds, and the editor plays it so. Faster, Frames a
  second is Full, every frame of the recording, unless brought down to 10 or fewer (1 at the least), trading
  smoothness for a smaller file, each frame the screen as it was then.
- The editor's column is the GIF's choices: what's under the screen, playing, Resolution (was Size), speed, frames,
  and the estimated GIF size in large type, green under 2 MB, orange to 10 MB, red past. At the bottom: Copy (green) at
  the left; Save to, its field taking the window's width, Choose…, Save and Cancel at the right.
- Capture (⇧⌘R) is gone: Record does what it did, and from further back if wanted. The command line's `capture` stays.
- A recording runs two minutes at most after Record, as before, or up to five (Settings › Recording), so a GIF can be up
  to ten minutes long; at the limit it stops and opens the editor. The command line's `record` takes up to 300 seconds.
- A quick click on the analyzer's screen, and the window's Escape, are noticed now: the analyzer sees a touch only
  when it next looks, up to a few tenths of a second with its screen shown live, and lost one released before then. On
  firmware v1.4-333, taps typed back to back, as Escape typed them, were noticed 0 times in 6. Each touch is now held at
  least 0.4 s before its release, over USB and through a feeding program alike (22 of 24 noticed), still short of a
  long press (0.5 s), and the next touch goes down 0.1 s after a release at least, so two quick clicks stay two clicks.
  The Python helpers' `Feeder.pass_taps` keeps the clicks as far apart as the app dates them.
- After Record makes a GIF, a "Last recording" link appears right of it, and opens that GIF to watch: in the app the
  Mac opens GIFs with, or in the browser when that app would show it still (Preview, the Mac's own choice for GIFs, and
  image editors such as Pixelmator, Photoshop or GIMP) or none does. It pulses for a few seconds when a GIF is saved,
  to show where to find it (with Reduce Motion on, it lights up without pulsing).
- The title bar's buttons are larger (16-point words and symbols), bright in the window in front and dimmer behind,
  as other apps' are (they stayed grey in front), with room between them (they touched). The app keeps the look it
  has on macOS 26 and later, now on purpose: macOS 27 gives an app built for it Liquid Glass with no way out, so the
  build says macOS 13's SDK (it did by accident before) and stops if it doesn't. Band is a button like the others,
  its menu below it.
- Clear Peaks, beside Peaks while the hold is on (⌥⌘⌫), starts the hold over.
- The peak hold is in screenshots while it's on (at twice the screen's size, so its words can be read; Settings can
  leave it out), and in GIFs where it was on while recording, at each moment as it was then: the editor's Peaks
  chooses labels (the first choice), a box, or none. The recorder keeps the hold's changes with the frames.
- New peak capture at the start, in the editor and on unless unchecked: the GIF's peak hold starts over at the GIF's
  start, as if Clear Peaks had been pressed then, and holds what comes in as it plays, so someone watching sees the
  peaks of those seconds and none from before them; Clear Peaks pressed while recording still clears it where it was.
  Moving the start captures them again from there. Unchecked, the GIF shows the hold as the window did, peaks from
  before its start included.
- Each peak has the time its level came in, and the Peaks button, a menu now like Band (or Settings › Peak hold ›
  Show peaks as), chooses how they show, or none:
  - Labels beside the peaks (11:09:21 / 911 MHz / −58 dBm, each line centred in its label), the first choice. Where
    peaks crowd together, a newer peak's label goes close by, over the graph if need be: touching its peak with no arrow
    where that's clearly its own, else far enough for an arrow that shows, angled or upright rather than level, passing
    behind no other label. Labels are edged, and arrows drawn, in a colour of their own: orange unless Settings › Peak
    hold › Labels and arrows says otherwise.
  - A box over the graph, as before: the hold's period ("Peak hold, last 1:00"; "since" is gone), then the peaks in
    the order they came in, a line each: number, time to the second, frequency, level.
  - A list beside the screen, the window wider for it: every peak since the app started, a row each, never taken
    out, the newest at the bottom (it follows them unless the pointer is over it); a peak no longer held greyed; the
    pointer over a row rings its peak on the screen; Save writes the list as a CSV file. GIFs and screenshots show
    the box then.
- The analyzer's menu was read as the trace: its buttons down the screen's right side held as peaks at the top of the
  graph (+10 dBm), and opening it could start the hold over. Nothing is read from under a menu now, nor while a
  keypad is open, which started the hold over too.
- The peak hold keeps its peaks when the analyzer's levels change. With the tinySA's automatic reference level on,
  strong signals raised the reference level and their end lowered it again, and each change started the hold over: every
  peak gone at once, a while after the signals had stopped. Held levels now move to where they are on the new scale,
  keeping their numbers and times (one above the new top stays at the top), as they do when the decibels a division or
  the waterfall's size change; another span still starts the hold over. The hold also writes what changes it wholesale
  to the Mac's log (subsystem io.github.tolgabalci.tinysa-screen).
- In the editor, a double click on an end of the GIF takes it to the recording's very start or very end.

## 1.3.3 (2026-11-27)

- The peak hold no longer takes the analyzer's marker readout ("1: 166.4MHz -55.4dBm", written in the trace's yellow
  at the top of the graph) for the trace: with a marker on, it showed bogus peaks at the top of the graph's left side,
  all at the top level. Now it holds only the trace, which can still reach up into the readout's rows.
- Nor does it take a marker's symbol, the numbered flag the analyzer draws in the same yellow just above the marker's
  point, for the trace. With the marker on a peak, the hold held that peak a flag's height too high (about 4 dB at
  10 dB a division, more with the waterfall on), and a marker away from a peak made a peak of its own. The trace now
  counts from its highest pixel above or below the flag.
- The peak hold's frequencies and levels show on macOS 27 too, for spans where they didn't: its text recognition
  reads some of the levels at the graph's right upside down ("09-" for "−60"), a zero as "Ö", or a point as a comma,
  and those readings are now taken for what they are.
- `tinysa-screen peaks` gives frequencies and levels after a macOS update too. The first time tinySA Screen reads the
  screen's labels on a new macOS version, the Mac's text recognition prepares itself for it, which takes most of a
  minute (42 s on an M2, minutes on a busy Mac). `peaks` gave up on the labels 10 s after its seconds and quit before
  that was done, so every short run started it over and answered without frequencies or levels. Now it waits for a
  reading under way, up to 90 s after its seconds (its notes say when that took longer), and reads the labels once
  more from the latest picture when the last reading failed.

## 1.3.2 (2026-10-27)

- The window's title has the app's version, "tinySA Screen v1.3.2", which the app reads from its own Info.plist (the
  build writes the repository's VERSION there), and the subtitle under it is the app's tagline, "The big screen your
  tinySA deserves". While another program records the screen, the subtitle says which. The analyzer and its firmware,
  or the program feeding the pictures, which the subtitle showed before, are in `tinysa-screen status` and in each
  GIF's comment.

## 1.3.1 (2026-10-27)

- While the analyzer's keypad is open, the window no longer says "No new picture from …" over a feeder's pictures. The
  analyzer doesn't sweep while its keypad is open and draws nothing until a key is pressed, so no new picture comes,
  but the last one is still what it shows; the note also covered part of the line under the keys. The time spent on
  the keypad no longer counts toward the feeder's usual pace either, which made a real pause after it take longer to
  show.

## 1.3.0 (2026-10-27)

- Escape takes the tinySA back to its main screen, with its own touches: a number being typed is cancelled with the
  keypad's erase key (nothing changes), and a menu is closed with a tap on the graph beside it, one touch at a time,
  each once the screen shows what the last one did (View › Back to the tinySA's Main Screen). With the pointer or the
  pen on, Escape ends it, as before.
- While the analyzer's keypad is open it doesn't sweep, and a command waiting for a sweep held its console until the
  keypad closed on the analyzer itself. tinySA Screen now reads what the analyzer's screen shows and sends none then:
  a band waits, and on firmware without the live screen the picture comes every half second. docs/INTEGRATION.md tells
  feeders the same (Clicks as taps).

## 1.2.0 (2026-10-27)

- Clicks reach the tinySA while a program feeds the pictures too, when it says it passes them on: tinySA Screen writes
  each click to `taps` in the feed folder, and the program types it on the analyzer as a tap (docs/INTEGRATION.md,
  Clicks as taps). Before, clicks did nothing while a feeder had the analyzer. A small ring shows where a click went
  until the feeder's next picture shows the analyzer's answer, and a click that can't reach the analyzer says why for a
  moment. The Python helpers pass taps on (`Feeder(name, taps=True)`, `pass_taps`, and `LiveScreen.picture`'s
  `between`), and so does example_feeder.py.
- A right-click (a two-finger click, or Control-click) is a long press on the analyzer's screen: its touch stays down
  at least 0.6 s, and the analyzer takes half a second as a long press (on its keypad the erase key clears the whole
  entry; a value in a form menu slides while held). Holding the button down does the same.

## 1.1.2 (2026-10-19)

- GIFs show rightly where a site shrinks them image by image. Posted to groups.io, a GIF's frames piled up on each
  other: it fits each image of a GIF to its width, so an image narrower than the GIF came out larger than the rest and
  out of place, and the old screen showing through its transparent pixels stayed. Each image is now the rows that
  changed, across the whole width, every pixel in its own colour, which makes GIFs a fifth to a half larger.

## 1.1.1 (2026-10-19)

- Peak hold: View › Hold Peaks For sets how long it keeps each level (10 or 30 seconds, a minute, 5 minutes, or until
  cleared); a minute by default now, as a monitoring hold keeps the last minute. Its line is cyan by default (it was
  magenta, one of the analyzer's own trace colours, as green, red and yellow are), and Settings › Peak hold › Color
  chooses another. Its peaks keep their numbers while they're held, as an analyzer's markers stay on their peaks (a
  peak moved a few columns is the same one, a new peak takes the lowest number free), and the box lists them by number;
  before, they were renumbered by height after every sweep.
- Peak hold, fixed: a band chosen (or other levels) starts the hold over from the first sweep on it, and the old
  span's levels never show over the new one meanwhile (they could, until its labels were read, and its first seconds
  were then lost); a menu over the labels for a while still keeps what was held. Its readouts came back slowly or not
  at all on busy bands: the dots of a waterfall at its strongest touched the labels' fingerprint (2.4 GHz Wi-Fi, say),
  labels that couldn't be read once weren't tried again, and a level read without its minus sign ("30" for "−30"),
  or with it taken for a letter where a trace crosses it ("H20", as macOS 15 reads it), spoiled the fit; and a change
  of the reference level went unseen.
- Where files go: Settings › Saving › Save to chooses the folder GIFs and screenshots are saved in (the Desktop until
  then), with Show in Finder; the menu and buttons name it. A folder that's moved or renamed is followed; while it
  can't be found or written to, a file goes to the Desktop and the window says so.
- A feeding program's pictures are looked for ten times a second instead of four: they show sooner, and pictures put
  a tenth of a second apart or more are each a frame in a GIF (one replaced sooner than that may not be seen).
- Feeding a picture of every sweep: the Python helpers' `LiveScreen` keeps a copy of the analyzer's screen from its
  live screen while it sweeps on its own, with commands typed only between sweeps, and `example_feeder.py` uses it (a
  picture every 0.8 s on a tinySA Ultra, where a capture after each sweep made one every 1.1 s or more). It leaves
  the analyzer sweeping when it ends, without `resume`, which starts the analyzer's max holds over: `sweep_on` uses
  the top menu's PAUSE instead. `Feeder.picture` takes the time the screen was drawn, which the app and its GIFs use.
  The helpers have tests, run by CI.
- [INTEGRATION.md](docs/INTEGRATION.md) says how a feeder gets a picture of every sweep, and keeps the analyzer's
  traces.

## 1.1.0 (2026-10-17)

- Animated GIFs of the screen. Record (⌘R, in the title bar) records until it is stopped, at most two minutes, and saves
  to the Desktop. Capture (⇧⌘R) saves the last minute, or the last part of it: the app keeps the latest seconds in
  memory all the time (5 seconds to 2 minutes, or none, in Settings), and a sheet with a slider, a picture of the
  first frame and the file's size chooses how many. Save to the Desktop, or Copy to paste into a chat or an email.
- GIFs show the screen exactly, one frame per sweep at the real time between sweeps, with the date and time ticking in
  a strip under the screen (each can be turned off), at twice the screen's size or its own. The app's own encoder
  keeps them small: only the rectangle that changed, unchanged pixels transparent or not whichever compresses better,
  the screen's own colours.
- Bands: a Band menu (title bar and menu bar) sets the analyzer's span to FM radio, airband, marine VHF, 2 m and 70 cm,
  433, 868 and 915 MHz, 2.4 and 5 GHz Wi-Fi, cellular, ADS-B or GPS in one click; Back to the span before; Save
  Current Span as a Band. Start and stop are set in the order that never makes the analyzer pass through a zero span
  (which would reset its sweep time). A tinySA Ultra on USB.
- Presenting: a red pointer (⌘L) that a call shows even when it doesn't show the cursor, a click making a ring; a pen
  (⌘D) whose strokes fade by themselves after a few seconds and stay on what they mark when the window changes size;
  Esc ends either. Window › Float on Top keeps the window above other apps'.
- Peak hold (⌥⌘P): the highest level of the live trace held as a magenta line over the picture, its highest peaks
  numbered with their frequency and level in a box that finds an empty spot. Read from the screen after each sweep
  (the labels with the Mac's text recognition), so the analyzer's settings are left alone and fed pictures work too;
  on a test sweep it read 902.23 MHz, −23 dBm where the analyzer's marker said 902.231 MHz, −23.2 dBm. Clear Peak Hold
  (⌥⌘⌫); Settings: hold for 10 s to 5 min or until cleared, up to 9 peaks.
- Settings (⌘,): the seconds Capture keeps, the date, time and size of GIFs, saved bands, clicks as taps, how long pen
  strokes stay, the peak hold.
- NanoVNA (experimental): a NanoVNA-H or -H4 shows live with DiSlord's NanoVNA-D firmware (the same console and live
  screen as the tinySA's, regions ending with a new line), or a picture every half second with older firmware; clicks,
  screenshots, GIFs and the presenter's tools work. Built from NanoVNA-D's source, not yet tried on a NanoVNA.
- No window tab items in the menus: the app has one window; closing it quits the app. Edit has Undo, Cut, Paste and
  Select All for text fields.
- A GIF never shows a picture that stopped coming as if it were live: Record starts only from a live picture, a
  recording or capture ends where the picture stopped, and a fed picture left on the disk by an earlier run isn't
  recorded. Screenshots are named after when their picture came. Quitting while recording saves the GIF first.
- Fixed from 1.0.0: a touch held while the app polls an analyzer without the live screen no longer stalls it, and the
  live screen is paused cleanly (up to the prompt) before a whole capture.
- A command line for scripts and AI agents: `tinysa-screen record`, `capture`, `screenshot`, `sweep` and `status`, with
  results as text or JSON; `record --start --stop` records a given band and puts the analyzer's span back; `peaks`
  lists the highest peaks over some seconds, read from the screen. With the app open the app does the work, through a control socket other programs can use too, and
  its window says who is recording; without it, the command line works alone, sharing the analyzer the same way. A
  recording starts only from a live picture.
- Python: `ask()` asks the open app for recordings, captures, screenshots and its status; `example_record.py`.
- Signed with a Developer ID and notarized by Apple: the download opens like any app. Homebrew:
  `brew install --cask tolgabalci/tap/tinysa-screen`, which also puts `tinysa-screen` on the `PATH`.

## 1.0.0 (2026-10-16)

The first release.

- The tinySA's screen, live in a Mac window: the firmware's live screen (`refresh on`), painted region by region as the
  analyzer draws it, after one capture of the whole screen (`capture rle`, or the raw screen on older firmware). On
  firmware without the live screen, a capture after every sweep.
- Clicks on the picture are taps on the analyzer's screen (`touch`, `release`); View › Control the tinySA by Clicking
  turns that off.
- Screenshots to the Desktop (⌘S) or the clipboard (⌘C); the window at one, two or three points per pixel (⌘1–⌘3) or
  full screen, its pixels sharp.
- Finds the tinySA by its USB name; says when there is none, another program has it, or it doesn't answer.
- Working with other programs: borrowing (`~/.tinysa-busy`) and feeding (`~/Library/Caches/tinySA Screen/`), with
  Python helpers and examples.
- Turns the analyzer's live screen off when it quits (also on `kill`), lends the analyzer or loses it, and turns off one
  left on by a crash when it connects. Releases a tap in progress before letting go of the analyzer, and on connecting.
- Keeps the picture right: a whole capture after regions were skipped, and a check of a stream gone quiet (the analyzer
  turns its live screen off when the Mac sleeps) that turns it on again without cutting a sweep short.
- A click on the picture taps the analyzer even while another window (a call's) is the active one.
- Keeps updating while the window is behind others (no App Nap), as when it's shared in a call.
- Universal: Apple silicon and Intel, macOS 13 Ventura or later.
