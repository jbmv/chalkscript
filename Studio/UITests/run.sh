#!/bin/sh
# Runs the Studio's UI tests, the checks that take the screen. While they run, the test copy of the
# app is brought to the front and takes the pointer and the keyboard, so they need a free, unlocked
# Mac. They are never run by `swift test` or by Studio/build.sh; the checks that take nothing from
# the screen are in `swift test` (docs/studio/studio-app.md, "Testing").
#
#   Studio/UITests/run.sh                         every test
#   Studio/UITests/run.sh StudioUITests/testX     one test (several may be given)
#   Studio/UITests/run.sh VoiceOver               the VoiceOver walk alone (voiceover.sh)
#   Studio/UITests/run.sh --build-only            builds them, which takes nothing from the screen
#
# The VoiceOver walk turns VoiceOver on, so it runs only in a virtual machine: there every test
# includes it, and on a Mac of its own it is left out, and refused when it is named.
#
# It refuses to start when the Mac's keyboard or pointer has been used in the last minute, or the
# screen is locked, unless `STUDIO_UITEST_FORCE` is set, and prints how long the tests held the
# screen.
#
# The copy under test is built under its own bundle identifier (`STUDIO_UITEST_IDENTIFIER`,
# default org.chalkscript.studio.uitest), so it keeps its own settings and answers only the debug
# requests posted to it, and it opens a project folder made for the run in a temporary folder, with
# a socket of its own there; nothing of the copy a person uses is read or changed. The lines are
# not spoken. With `STUDIO_UITEST_KEEP` set the temporary folder is kept, and its path printed: its
# `out` folder holds the pictures the tests take and what they measured (`measure.txt`), beside the
# log and the result bundle.
set -eu
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null || { echo "run.sh: xcodegen is needed (brew install xcodegen)" >&2; exit 69; }
identifier="${STUDIO_UITEST_IDENTIFIER:-org.chalkscript.studio.uitest}"
build_only=""
if [ "${1:-}" = "--build-only" ]; then build_only=1; shift; fi

if [ -z "$build_only" ] && [ -z "${STUDIO_UITEST_FORCE:-}" ]; then
    # The time since the last key press or pointer movement, in nanoseconds; it needs no permission.
    idle=$(ioreg -c IOHIDSystem | awk '/HIDIdleTime/ { print int($NF / 1000000000); exit }')
    if [ "${idle:-0}" -lt 60 ]; then
        echo "run.sh: this Mac was used ${idle:-0} s ago; the tests take the pointer and the keyboard, so they wait for a minute without use (STUDIO_UITEST_FORCE=1 runs them anyway)" >&2
        exit 75
    fi
    if ioreg -n Root -d1 | grep -q '"CGSSessionScreenIsLocked"=Yes'; then
        echo "run.sh: the screen is locked, and the tests need it unlocked (STUDIO_UITEST_FORCE=1 runs them anyway)" >&2
        exit 75
    fi
fi

run="$(mktemp -d /tmp/chalkscript-uitest.XXXXXX)"
mkdir -p "$run/clock" "$run/subtraction" "$run/tape" "$run/out"
cp ../Tests/ChalkScriptStudioCoreTests/Fixtures/clock-oclock-half-past.explainer "$run/clock/"
cp ../docs/format/examples/subtraction.explainer "$run/subtraction/"
cp ../Tests/ChalkScriptTests/Document/Fixtures/compare-tape.explainer "$run/tape/"

only=""
xctests=""
voiceover=""
for t in "$@"; do
    if [ "$t" = VoiceOver ]; then voiceover=1; else only="$only -only-testing:ChalkScriptStudioUITests/$t"; xctests=1; fi
done
# Every test is every XCUITest test and, in a virtual machine, the VoiceOver walk (voiceover.sh),
# which turns VoiceOver on and so is never run on a Mac of its own.
if [ $# -eq 0 ]; then
    xctests=1
    [ "$(sysctl -n kern.hv_vmm_present 2>/dev/null)" != 1 ] || voiceover=1
fi

xcodegen generate --quiet
xcode() {
    xcodebuild -project ChalkScriptStudio.xcodeproj -scheme ChalkScriptStudioUITests -configuration Debug \
        -destination 'platform=macOS' -derivedDataPath build.noindex/UITestData \
        STUDIO_BUNDLE_IDENTIFIER="$identifier" "$@"
}
# The build takes nothing from the screen; only the tests do.
xcode -quiet build-for-testing > "$run/build.txt" 2>&1 || { cat "$run/build.txt" >&2; rm -rf "$run"; echo "run.sh: the build failed" >&2; exit 65; }
if [ -n "$build_only" ]; then
    rm -rf "$run"
    echo "run.sh: built; no test was run"
    exit 0
fi

# The copy's own settings, such as its window's frame, start afresh at each run.
defaults delete "$identifier" > /dev/null 2>&1 || true
start=$(date +%s)
status=0
if [ -n "$xctests" ]; then
    # TEST_RUNNER_ variables reach the test runner without the prefix.
    # shellcheck disable=SC2086
    TEST_RUNNER_STUDIO_UITEST_RUN="$run" \
        xcode -resultBundlePath "$run/result.xcresult" $only test-without-building > "$run/log.txt" 2>&1 || status=$?
    grep -E "^Test Case .*(passed|failed)|error:" "$run/log.txt" || true
    grep "STUDIO-MEASURE" "$run/log.txt" > "$run/out/measure.txt" || true
    xcrun xcresulttool export attachments --path "$run/result.xcresult" --output-path "$run/out" > /dev/null 2>&1 || true
fi
if [ -n "$voiceover" ]; then
    UITests/voiceover.sh "$run" > "$run/voiceover-log.txt" 2>&1 || status=$?
    grep -E "^(FAIL|voiceover.sh:)" "$run/voiceover-log.txt" || true
fi
end=$(date +%s)
echo "run.sh: exit $status; the tests held the screen for $((end - start)) s"
if [ -n "${STUDIO_UITEST_KEEP:-}" ]; then echo "run.sh: kept $run"; else rm -rf "$run"; fi
exit $status
