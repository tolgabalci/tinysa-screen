#!/bin/bash
# Runs every test and what CI runs, on a clean checkout of one commit: the tests (swift test, the on-demand suite's
# areas and the Python helpers' tests), then each `run:` step of .github/workflows/ci.yml as of that commit, in order,
# then looks for the artifact CI uploads and for the release notes a tag would publish from CHANGELOG.md. CI only
# builds, so the tests run here. Uncommitted changes aren't checked. Exits 0 only when everything passed.
#
#   scripts/check.sh [COMMIT]    a branch, tag or hash of this repository (default: HEAD)
#   CHECK_DIR=<folder> scripts/check.sh    where the throwaway checkout goes (default: the temporary folder)
#   CHECK_SCENARIOS=all scripts/check.sh   the whole on-demand suite (scripts/scenarios.sh), as CI runs it; by default
#                                          only the areas the commit's changes since main touch
#
# The checkout is a git worktree, removed afterwards. A failed step's log stays beside it, and the last lines say
# where. It takes as long as a clean build and all the tests do.
#
# Where the main working tree has a .pending folder (git ignores it), each run is added to a log of failures there,
# check-failures.tsv: a line for the run, and one for each test that failed, so tests that never catch anything can be
# found later (scripts/check-failures.py). Without the folder there's no log, and none is made. CHECK_FAILURE_LOG
# names another file, in a folder that exists, or "off" for none.
#
# What it can't check: CI runs on GitHub's macos-15 runner, with an older Swift and a macOS whose text recognition
# reads the screen's labels a little differently. Only GitHub's own run, on a pull request or a push to main, covers
# that.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2
ROOT=$(git rev-parse --show-toplevel) || { echo "Not in a git repository" >&2; exit 2; }
cd "$ROOT" || exit 2
COMMIT=$(git rev-parse --verify --quiet "${1:-HEAD}^{commit}") || { echo "No such commit: ${1:-HEAD}" >&2; exit 2; }
WORKFLOW=.github/workflows/ci.yml
STEPS=()
while IFS= read -r step; do STEPS+=("$step"); done < <(git show "$COMMIT:$WORKFLOW" | sed -n -E 's/^[[:space:]]*(- )?run:[[:space:]]*//p')
ARTIFACTS=()
while IFS= read -r path; do ARTIFACTS+=("$path"); done < <(git show "$COMMIT:$WORKFLOW" | sed -n -E 's/^[[:space:]]*path:[[:space:]]*//p')
[ ${#STEPS[@]} -gt 0 ] || { echo "No steps found in $WORKFLOW" >&2; exit 2; }
# The tests come first, CI's own steps after them, each once.
TESTS=("swift test" "scripts/scenarios.sh --all" "python3 -m unittest discover -s integrations/python -v")
ALL=("${STEPS[0]}" "${TESTS[@]}")
for step in "${STEPS[@]:1}"; do
  case " ${TESTS[*]} " in *" $step "*) ;; *) ALL+=("$step") ;; esac
done
STEPS=("${ALL[@]}")
for step in "${STEPS[@]}"; do
  case "$step" in
    '|'* | '>'*) echo "$WORKFLOW has a step of several lines, which this script doesn't read: update it" >&2; exit 2 ;;
  esac
done

PLACE=${CHECK_DIR:-${TMPDIR:-/tmp}}
WORK="${PLACE%/}/tinysa-screen-check-${COMMIT:0:7}"
LOGS="$WORK-logs"
git worktree remove --force "$WORK" 2>/dev/null
rm -rf "$WORK" "$LOGS"
mkdir -p "$LOGS" || exit 2
git worktree add --detach --quiet "$WORK" "$COMMIT" || exit 2
trap 'cd "$ROOT" && git worktree remove --force "$WORK" 2>/dev/null' EXIT

echo "Checking $(git log -1 --format='%h %s' "$COMMIT")"
COMMON=$(git rev-parse --path-format=absolute --git-common-dir)
FAILURE_LOG=${CHECK_FAILURE_LOG:-$(dirname "$COMMON")/.pending/check-failures.tsv}
# A line of the failure log: when, the commit, the step's number, and what's said.
record() {
  [ "$FAILURE_LOG" = off ] && return
  # Only where its folder is already there: a checkout with no .pending gets none made, and no log.
  [ -d "$(dirname "$FAILURE_LOG")" ] || return 0
  { printf '%s\t%s\t%s\t%s\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "${COMMIT:0:9}" "$1" "$2" "$3" >>"$FAILURE_LOG"; } 2>/dev/null
  return 0
}
echo "on macOS $(sw_vers -productVersion) (GitHub runs macOS 15), from a clean checkout in $WORK"
failed=0
n=0
for step in "${STEPS[@]}"; do
  n=$((n + 1))
  # The on-demand suite CI runs whole: here only the areas the commit's changes since main touch (CHECK_SCENARIOS=all
  # for all of it, as before a release).
  if [ "$step" = "scripts/scenarios.sh --all" ] && [ "${CHECK_SCENARIOS:-changed}" != all ]; then
    step="scripts/scenarios.sh --changed"
  fi
  start=$SECONDS
  if (cd "$WORK" && bash -c "$step") >"$LOGS/$n.log" 2>&1; then
    result="✓"
  else
    result="✗"
    failed=1
  fi
  summary=$(for pattern in "Swift version" "EXECUTED" "^Ran [0-9]+ tests? in" "^(OK|FAILED)" "^Built " "^Areas: " "^(Passed|Failed) in [0-9]+ s|^Nothing changed"; do
    if [ "$pattern" = EXECUTED ]; then
      # swift test runs a bundle for each test target, each with its own count: add them up.
      grep -A1 -E "Test Suite '.*\.xctest' (passed|failed)" "$LOGS/$n.log" | awk '/Executed/ {
        match($0, /Executed [0-9]+/); e += substr($0, RSTART + 9, RLENGTH - 9)
        if (match($0, /[0-9]+ tests? skipped/)) s += substr($0, RSTART, RLENGTH) + 0
        if (match($0, /[0-9]+ failures?/)) f += substr($0, RSTART, RLENGTH) + 0
        if (match($0, /[0-9]+ unexpected/)) u += substr($0, RSTART, RLENGTH) + 0
        b++ }
        END { if (b) printf "Executed %d tests in %d bundles, %d skipped, %d failures (%d unexpected)\n", e, b, s, f, u }'
    else
      grep -E "$pattern" "$LOGS/$n.log" | tail -1
    fi
  done | sed -E 's/^[[:space:]]+//' | paste -sd ' ' -)
  echo "$result $step ($((SECONDS - start)) s)${summary:+: $summary}"
  record "$n" "step" "$result $step ($((SECONDS - start)) s)${summary:+: $summary}"
  # Each test that failed: XCTest's "-[Target.Class test]", unittest's "test (module.Class)".
  { grep -oE "Test Case '-\[[^]]+\]' failed" "$LOGS/$n.log" | sed -E "s/Test Case '-\[([^]]+)\]' failed/\1/"
    grep -oE '^(FAIL|ERROR): [^ ]+ \([^)]+\)' "$LOGS/$n.log" | sed -E 's/^(FAIL|ERROR): ([^ ]+) \(([^)]+)\)/\3 \2/'
  } | sort -u | while IFS= read -r test; do record "$n" "failed" "$test"; done
  if [ "$result" = "✗" ]; then
    echo "  What failed (all of it in $LOGS/$n.log):"
    errors=$(grep -E "error:|failed \(|^(FAIL|ERROR):|Error:" "$LOGS/$n.log" | head -15)
    if [ -n "$errors" ]; then echo "$errors"; else tail -25 "$LOGS/$n.log"; fi | sed -e "s#$WORK/##" -e 's/^/    /' | cut -c1-240
  fi
done
for path in "${ARTIFACTS[@]}"; do
  if compgen -G "$WORK/$path" >/dev/null; then
    echo "✓ the artifact CI uploads: $(cd "$WORK" && ls -d $path | paste -sd ' ' -)"
  else
    echo "✗ no $path, the artifact CI uploads"
    failed=1
  fi
done

VERSION=$(cat "$WORK/VERSION")
notes=$(awk -v v="## $VERSION" 'index($0, v) == 1 {on=1; next} /^## / {on=0} on' "$WORK/CHANGELOG.md" | grep -c '[^[:space:]]')
git ls-remote --exit-code --tags origin "refs/tags/v$VERSION" >/dev/null 2>&1
case $? in
  0) released="v$VERSION is already released" ;;
  2) released="v$VERSION isn't released yet" ;;
  *) released="couldn't ask the remote whether v$VERSION is out" ;;
esac
if [ "$notes" -gt 0 ]; then
  echo "✓ CHANGELOG.md has the notes a release of $VERSION would publish ($notes lines; $released)"
else
  echo "✗ CHANGELOG.md has no notes for $VERSION, which a release would publish ($released)"
  failed=1
fi

if [ $failed = 0 ]; then
  rm -rf "$LOGS"
  echo "All passed."
else
  echo "Something failed: its log is in $LOGS."
fi
exit $failed
