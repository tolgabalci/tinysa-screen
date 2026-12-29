#!/bin/bash
# The on-demand suite, which `swift test` skips: the scenario tests (ScenarioRig), the real-analyzer corpus, and slow
# tests moved out of the ordinary run (the side list's every text size, long replays, the freeze watch, the feeders'
# real waits). check.sh runs it with --changed, so an area's tests run whenever its files change. CI never runs it: it
# only builds the app.
#
#   scripts/scenarios.sh [--all]        every area
#   scripts/scenarios.sh peaks menu     those areas
#   scripts/scenarios.sh --changed      the areas the files changed since main touch (committed or not)
#   scripts/scenarios.sh --long …       longer random runs: 20 seeds of 200 steps, the menu pictured
#   scripts/scenarios.sh --optimized …  with an optimized build of the tests (.build/optimized, some minutes to make):
#                                       for the areas that go through whole recordings (gif-room in 12 minutes, not 12 hours)
#   scripts/scenarios.sh --list         the areas and the files that select them
#
# TINYSA_SCREEN_BANDS=<folder>[:<folder>…] holds a real tinySA's recordings of span after span for the bands area
# (BandsTests says what's in it); without it the area is skipped. TINYSA_SCREEN_SIGNALS=<folder> replays the GIFs in it for the
# wideband rows (signals), a report in the file SIGNALS_OUT names. TINYSA_SCREEN_CORPUS=<folder> adds the
# corpus entries kept on this Mac. Like swift test, it never opens a USB port
# and never puts a window on the screen.
# TINYSA_SCREEN_LABELS=<folder> replays the GIFs in it for the peaks' labels (labels), the layout's faults at 10, 15
# and 20 peaks counted into the file SIGNALS_OUT names, with the pictures where the held line is under the live
# trace the picture drew (LABELS_COUNTS for other counts, LABELS_ZERO=1 to fail on any).
# TINYSA_SCREEN_CHURN=<folder> plays the raw captures in it through the window's own labels (label-churn): no label
# moves with nothing new, nor goes and comes back from a spot still clean. The same captures are made into GIFs
# (gif-room): as tall as the room their labels use, and the editor's preview the same picture. They're replayed too
# (replay-labels): every label where the window had it, and no arrow longer than it was.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

# area;tests (swift test --filter patterns);files that select it (extended regular expressions on paths)
AREAS=(
  "peaks;TinySAKitTests.ScenarioTests;TinySAKitTests.PeakHoldTests/testLabelsAfterASpanSetAndInZeroSpan;TinySAKitTests.PeakHoldTests/testANewSpansSweepsAreKeptApartUntilItsLabelsAreRead;TinySAKitTests.PeakHoldTests/testWhatCameUnderOtherLabelsIsLetGoUnlessAMenuCoveredThem;TinySAKitTests.PeakHoldTests/testAnAnswerWaitsForTheReadUnderWay;Sources/TinySAKit/(PeakHold|PeakLog|PeakRule|PeakLabels|LabelSolver|LabelRoom|PeakMoments|PeakTally|LevelPeaks|LevelHold|RollingHold|Graph|ReferenceHold|LevelUnit)\.swift"
  "menu;TinySAKitTests.ScenarioTests/testTheMenu;TinySAKitTests.ScenarioTests/testAPeakUnderTheMenu;TinySAKitTests.ScenarioTests/testAKeypad;TinySAKitTests.CorpusTests;Sources/TinySAKit/(ScreenState|Graph|NumberKeypad|KeypadInput|PeakHold)\.swift"
  "sidelist;TinySAScreenTests.SideListTests/testTheSideListThroughASession;TinySAKitTests.ScenarioTests/testRandomSequences;Sources/TinySAScreen/(PeakListView|SideListLook)\.swift;Sources/TinySAKit/PeakLog\.swift"
  "recording;TinySAKitTests.ScenarioTests/testARecordingMatchesTheWindow;TinySAKitTests.ScenarioTests/testRandomSequences;TinySAKitTests.PeakMomentsTests/testAReplayItsPeaksAndItsGIFAreTheSameFromTheFile;TinySAKitTests.PeakMomentsTests/testAProgramsLongRecordingIsKeptOutOfMemory;TinySAKitTests.PeakMomentsTests/testAGIFLetsGoOfALevelWhenTheWindowDidFromTheFile;TinySAKitTests.PeakMomentsTests/testAGIFFromAWindowHeldUntilCleared;TinySAKitTests.LabelWashTests/testAGIFWashesANewLabelByItsPlaying;TinySAScreenTests.ProgramGIFTests/testALabelPushedOutAtTheLimitFadesInAProgramsGIF;TinySAKitTests.PeakMomentsTests/testWhatTheWindowCanAskForStaysInMemory;TinySAKitTests.PeakMomentsTests/testAStateReadBackFromItsBytesIsTheSame;TinySAKitTests.PeakMomentsTests/testMomentsFittedToAClipKeepTheirStatesInTheFile;TinySAKitTests.GIFTests/testEveryPictureShowsAtTwentyTimes;TinySAKitTests.GIFTests/testWritingABigGIFHoldsNoneOfItsBytes;Sources/TinySAKit/(FrameRecorder|PeakMoments|LabelWash)\.swift;Sources/TinySAKit/GIF/;Tests/TinySAScreenTests/ProgramGIFTests\.swift"
  "corpus;TinySAKitTests.CorpusTests;TinySAKitTests.ScreenStreamTests/testAnEchoInPiecesAnywhereInARecordedDrawing;Sources/TinySAKit/(ScreenStream|Framebuffer|Capture|ScreenState|OldTraceWatch)\.swift;Tests/TinySAKitTests/(CorpusPlayer|CorpusTests)\.swift;Tests/TinySAKitTests/Fixtures/corpus/"
  "freeze;TinySAKitTests.FreezeWatchTests;Sources/TinySAKit/(FreezeWatch|QuietSpell)\.swift"
  "feeder;TinySAKitTests.IntegrationTests/testAFeederThatLentBeforeIsntTakenForOneThatDoesnt;TinySAKitTests.IntegrationTests/testAFeederThatDoesntLendIsNotAskedAgain;TinySAKitTests.IntegrationTests/testAKeypadPictureNeverGoesStale;Sources/TinySAKit/(Integration|Feeding|Session|SessionInput|ScreenState)\.swift"
  "sidelist-pictures;TinySAScreenTests.SideListTests/test.*Pictured;Sources/TinySAScreen/(PeakListView|SideListLook|Look|ThemeColor)\.swift"
  "setup;TinySAKitTests.AnalyzerSetupTests/testThePanelsReadingsOnTheBandCaptures;TinySAKitTests.AnalyzerSetupTests/testThePanelsReadingsFromPictures;Sources/TinySAKit/AnalyzerSetup\.swift"
  "leaving-replay;TinySAScreenTests.LeavingLinesReplayTests;Sources/TinySAScreen/(PeakOverlay|PeakSounds)\.swift;Sources/TinySAKit/(PeakSoundQueue|LabelWash)\.swift;Tests/TinySAScreenTests/LeavingLinesReplayTests\.swift"
  "label-churn;TinySAScreenTests.LabelChurnReplayTests;Sources/TinySAKit/(PeakLabels|LabelSolver|LabelRoom)\.swift;Sources/TinySAScreen/(PeakOverlay|LabelFlight)\.swift;Tests/TinySAScreenTests/LabelChurnReplayTests\.swift"
  "replay-labels;TinySAScreenTests.ReplayLabelsTests;Sources/TinySAKit/(PeakLabels|LabelRoom|Replay|FrameRecorder)\.swift;Sources/TinySAScreen/(PeakOverlay|ScreenView)\.swift;Tests/TinySAScreenTests/ReplayLabelsTests\.swift"
  "gif-room;TinySAScreenTests.GIFRoomReplayTests;TinySAKitTests.PeakPictureTests/testAProgramsPictureHasTheRoomItsLabelsUse;TinySAKitTests.PeakPictureTests/testAGIFIsAsTallAsTheRoomItsLabelsUse;TinySAKitTests.PeakPictureTests/testAGIFTakesTheThirdRowOnlyForALabelDrawnSmaller;Sources/TinySAKit/(GIF/GIF|GIF/PeakPicture|LabelRoom)\.swift;Tests/TinySAScreenTests/GIFRoomReplayTests\.swift"
  "label-states;TinySAScreenTests.LabelStatesPictureTests;TinySAScreenTests.LabelsComeLateTests;Sources/TinySAScreen/(PeakOverlay|ScreenView|LabelFlight|LabelLook|WindowPicture)\.swift;Sources/TinySAKit/(LabelColours|LightPicture|ScreenParts)\.swift;Tests/TinySAScreenTests/(LabelStatesPictureTests|LabelsComeLateTests)\.swift"
  "themes;TinySAScreenTests.ThemeArtworkTests/testEveryPictureIsDrawn;TinySAScreenTests.ThemeArtworkTests/testTheTitleBarPicturesAreTheToolbars;Sources/TinySAScreen/(ThemeArtwork|ThemePicker|Showcase|AppDelegate|ToolbarPlan|ToolbarLook|LineIcon|GlassSegments|WindowTitle|Look|ThemeColor)\.swift;scripts/(theme-art|glass-debug)\.sh;Sources/TinySAKit/(HoldText|GIF/GIF|GIF/PeakPicture|GIF/Caption)\.swift;Resources/ThemeArt/;Tests/TinySAScreenTests/ThemeArtworkTests\.swift"
  "settings;TinySAScreenTests.SettingsThemeColorTests;TinySAScreenTests.EditorFolderMessageTests;Sources/TinySAScreen/(SettingsView|ThemeColor|Look|RecordingEditor)\.swift;Tests/TinySAScreenTests/(SettingsThemeColorTests|EditorFolderMessageTests)\.swift"
  "bands;TinySAKitTests.BandsTests;Tests/TinySAKitTests/BandsTests\.swift"
  "input;TinySAKitTests.InputStandInTests;Sources/TinySAKit/(InputLevel|InputWatch|SpurCheck|AttenuationHold)\.swift;scripts/standin-analyzer\.py;Tests/TinySAKitTests/InputStandInTests\.swift"
  "markers;TinySAKitTests.MarkerListStandInTests;TinySAScreenTests.MovedMarkerStandInTests;TinySAScreenTests.ActiveMarkerStandInTests;Sources/TinySAKit/(ActiveMarker|MarkerPlacement|MeasureWatch|ListedMarkers)\.swift;Sources/TinySAScreen/HeldMarkers\.swift;scripts/standin-analyzer\.py;Tests/TinySAKitTests/MarkerListStandInTests\.swift;Tests/TinySAScreenTests/(MovedMarker|ActiveMarker)StandInTests\.swift"
  "signals;TinySAKitTests.SignalsReplayTests;Sources/TinySAKit/(Plateaus|SideListSignals)\.swift;Tests/TinySAKitTests/(SignalsReplay|SignalsReplayTests|PlateausTests)\.swift"
  "labels;TinySAKitTests.LabelReplayTests;TinySAKitTests.PeakPictureTests/testACrowdGoesInTiersNearItsPeaksBeforeAFarRow;TinySAKitTests.PeakPictureTests/testANewPeakCaptureIsQuick;TinySAKitTests.PeakPictureTests/testCrowdsHaveNoCrossings;Sources/TinySAKit/(PeakLabels|LabelSolver|LabelRoom)\.swift;Sources/TinySAKit/GIF/PeakPicture\.swift;Tests/TinySAKitTests/LabelReplayTests\.swift"
  "rig;TinySAKitTests.ScenarioTests;TinySAScreenTests.SideListTests/testTheSideListThroughASession;Tests/TinySAKitTests/Scenario;Tests/TinySAScreenTests/SideListScenarioTests\.swift"
)

tests_of() { echo "$1" | tr ';' '\n' | sed -n '2,$p' | grep -E '^TinySA'; }
files_of() { echo "$1" | tr ';' '\n' | sed -n '2,$p' | grep -vE '^TinySA'; }

wanted=()
long=0
changed=0
build=()
for arg in "$@"; do
  case "$arg" in
    --long) long=1 ;;
    # With the debug build's own hooks, which the tests use.
    --optimized) build=(-c release -Xswiftc -enable-testing -Xswiftc -DDEBUG --scratch-path .build/optimized) ;;
    --all) ;;
    --changed) changed=1 ;;
    --list)
      for a in "${AREAS[@]}"; do
        echo "${a%%;*}: $(tests_of "$a" | paste -sd ' ' -)"
        files_of "$a" | sed 's/^/    /'
      done
      exit 0 ;;
    -h | --help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "Unknown option $arg" >&2; exit 2 ;;
    *) wanted+=("$arg") ;;
  esac
done

if [ $changed = 1 ]; then
  base=$(git merge-base HEAD main 2>/dev/null || git merge-base HEAD origin/main) || { echo "No main to compare with" >&2; exit 2; }
  files=$( { git diff --name-only "$base"; git ls-files --others --exclude-standard; } | sort -u)
  for a in "${AREAS[@]}"; do
    pattern=$(files_of "$a" | paste -sd '|' -)
    if echo "$files" | grep -qE "$pattern"; then wanted+=("${a%%;*}"); fi
  done
  if [ ${#wanted[@]} -eq 0 ]; then echo "Nothing changed since main touches the scenarios' areas."; exit 0; fi
fi

filters=()
for a in "${AREAS[@]}"; do
  name=${a%%;*}
  if [ ${#wanted[@]} -eq 0 ] || printf '%s\n' "${wanted[@]}" | grep -qx "$name"; then
    while IFS= read -r t; do filters+=("$t"); done < <(tests_of "$a")
  fi
done
for w in "${wanted[@]+"${wanted[@]}"}"; do
  printf '%s\n' "${AREAS[@]}" | cut -d';' -f1 | grep -qx "$w" || { echo "No area $w (scripts/scenarios.sh --list)" >&2; exit 2; }
done
filter=$(printf '%s\n' "${filters[@]}" | sort -u | paste -sd '|' -)
echo "Areas: ${wanted[*]:-all}"
export TINYSA_SCREEN_SCENARIOS=1
if [ $long = 1 ]; then
  export SCENARIO_SEEDS=${SCENARIO_SEEDS:-$(seq -s, 1 20)} SCENARIO_STEPS=${SCENARIO_STEPS:-200} SCENARIO_PICTURES=1
fi
start=$SECONDS
swift test "${build[@]+"${build[@]}"}" --filter "$filter" 2>&1 | grep -E "error:|Executed .* tests?, with|XCTExpectFailure|Corpus entries|after [0-9]+ steps" | grep -v "Executed 0 tests"
status=${PIPESTATUS[0]}
echo "$([ "$status" = 0 ] && echo "Passed" || echo "Failed") in $((SECONDS - start)) s"
exit "$status"
