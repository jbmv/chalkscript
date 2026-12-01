#!/bin/zsh
# The VoiceOver walk: with VoiceOver on, it sets the clock's short hand to the hour in do it with
# me, twice, by the keys a person presses, and reads what VoiceOver says at each stop from
# VoiceOver's AppleScript dictionary. It turns VoiceOver on, so it runs only in a virtual machine
# (scripts/ui-tests-in-vm.sh), where nothing is heard, and refuses to run anywhere else.
#
#   Studio/UITests/voiceover.sh RUN    RUN is run.sh's folder, with the clock's project folder in it
#
# The first walk moves VoiceOver's cursor to the hand (VO-Right), interacts with it
# (VO-Shift-Down), moves it with VO-Right and VO-Left and checks it with VO-Space. The second
# reaches the hand with Tab and moves and checks it with the arrow keys and Return. Each ends when
# the step after the hand's has begun. Three more check the hand at a wrong hour, past the hour
# asked and short of it, and read the line the miss or the hint puts under the caption, and at the
# right hour, whose answer is the line that follows it, the long hand's, which VoiceOver is
# waited for to say. Every walk that sets the hand right waits for it. The Studio's lines are not
# spoken, so that only VoiceOver can say them (EXP-14). What VoiceOver said after each key is
# written to RUN/out/voiceover.txt.
#
# VoiceOver is first allowed to be controlled by AppleScript, as VoiceOver Utility's General pane
# allows it: a user default and a file in /private/var/db/Accessibility, which needs sudo without
# a password, as the guest's account has. The first time a script controls VoiceOver, macOS asks
# whether it may; the walk answers Allow through the accessibility API.
set -u
run="${1:?usage: voiceover.sh RUN}"
if [ "$(sysctl -n kern.hv_vmm_present 2>/dev/null)" != 1 ]; then
    echo "voiceover.sh: this turns VoiceOver on, so it runs only in a virtual machine (scripts/ui-tests-in-vm.sh)" >&2
    exit 75
fi
cd "$(dirname "$0")/.."
app="build.noindex/UITestData/Build/Products/Debug/ChalkScript Studio.app"
[ -d "$app" ] || { echo "voiceover.sh: $app is not built; run.sh builds it" >&2; exit 65; }
mkdir -p "$run/out"
log="$run/out/voiceover.txt"
: > "$log"
hands="$run/voiceover-hands"
swiftc -O -parse-as-library -D VOICEOVER_HANDS UITests/voiceover-hands.swift -o "$hands" > "$run/voiceover-build.txt" 2>&1 \
    || { cat "$run/voiceover-build.txt" >&2; echo "voiceover.sh: the helper did not build" >&2; exit 65; }

defaults write com.apple.VoiceOver4/default SCREnableAppleScript -bool YES
defaults write com.apple.VoiceOverTraining doNotShowSplashScreen -bool YES
sudo -n sh -c 'printf a > /private/var/db/Accessibility/.VoiceOverAppleScriptEnabled' \
    || { echo "voiceover.sh: sudo without a password is needed to let VoiceOver be scripted" >&2; exit 69; }

failures=0
say() { echo "$*" | tee -a "$log"; }
fail() { say "FAIL: $*"; failures=$((failures + 1)); }

# Asks VoiceOver; a script's first request is answered by macOS's question, which is allowed.
vo() {
    local i out
    for i in 1 2 3; do
        "$hands" allow > /dev/null 2>&1 &
        out=$(timeout 20 osascript -e "tell application \"VoiceOver\"
            $1
        end tell" 2>&1) && { echo "$out"; return 0; }
        "$hands" allow > /dev/null 2>&1
        sleep 1
    done
    echo "(VoiceOver did not answer: $out)"
    return 1
}
under() { vo 'return text under cursor of vo cursor'; }
phrase() { vo 'return content of last phrase'; }
# Records what VoiceOver's cursor is on and what it last said, after the action named.
stop() { sleep 0.8; say "$1 | $(under) | $(phrase)"; }

# The line that follows the hand set at the right hour is the long hand's, for the hour step has none
# of its own: it plays after the hand's motion and a beat, so VoiceOver's last phrase is read each
# second, for up to 20 seconds, until it says it. Records what it said last, after the action named.
the_line_after_the_right_hour="This is the long hand"
wait_for_the_line_after() {
    local i
    for i in {1..20}; do
        [[ "$(phrase)" == *"$the_line_after_the_right_hour"* ]] && break
        sleep 1
    done
    stop "$1"
    [[ "$(phrase)" == *"$the_line_after_the_right_hour"* ]] || fail "$1: VoiceOver did not say the line after the right hour"
}

# Keys, as a person presses them. VO is Control-Option.
key() { "$hands" key "$@"; }
vo_right() { key 124 ctrl opt; }
vo_left() { key 123 ctrl opt; }
vo_in() { key 125 ctrl opt shift; }
vo_out() { key 126 ctrl opt shift; }
vo_space() { key 49 ctrl opt; }

# Moves VoiceOver's cursor right, VO-Right at a time, until it is on an item whose text holds
# $1, for at most 80 items.
to() {
    local i
    for i in {1..80}; do
        [[ "$(under)" == *"$1"* ]] && { stop "reached \"$1\""; return 0; }
        vo_right
        sleep 0.3
    done
    fail "VoiceOver's cursor did not reach \"$1\""
    return 1
}

# Opens the Studio's test copy on the clock in do it with me and plays the hour step from its
# dot, with VoiceOver's cursor, and leaves the cursor on the dot.
open_the_hour_step() {
    pkill -x "ChalkScript Studio" 2> /dev/null
    sleep 1
    defaults delete org.chalkscript.studio.uitest > /dev/null 2>&1
    open -n "$app" --args -StudioProjectFolder "$run/clock" -StudioSocketPath "$run/voiceover.sock" \
        -StudioSpeakLines NO -ApplePersistenceIgnoreState YES -StudioPart doWithMe
    sleep 6
    vo 'tell vo cursor to move to first item' > /dev/null
    to "Step 4 of 7" || return 1
    vo_space
    sleep 4
}

# The hour the line asks for, read by VoiceOver from the item after the hand.
hour_asked() {
    local line
    vo_right; sleep 0.8; line=$(under)
    vo_left; sleep 0.8
    say "the line: $line" >&2
    echo "$line" | sed -n 's/.*to the \([0-9]*\)\..*/\1/p'
}

words=(twelve one two three four five six seven eight nine ten eleven)

# The hand's step has ended: its dot is no longer the selected one, as it stays after a miss.
# The watched steps after it play on meanwhile.
expect_the_step_ended() {
    sleep 2
    vo 'tell vo cursor to move to first item' > /dev/null
    to "Step 4 of 7" || return
    [[ "$(under)" != *selected* ]] || fail "the hand's step did not end"
}

if ! pgrep -x VoiceOver > /dev/null; then
    launchctl kickstart "gui/$(id -u)/com.apple.VoiceOver"
fi
sleep 3
say "VoiceOver: $(phrase)"

say "== VoiceOver's cursor"
if open_the_hour_step && to "the short hand"; then
    [[ "$(under)" == "pointing to the twelve the short hand slider" ]] || fail "the hand was not spoken as a slider pointing to the twelve"
    hour=$(hour_asked)
    vo_in; stop "VO-Shift-Down"
    for i in $(seq 1 $((hour + 1))); do vo_right; stop "VO-Right"; done
    vo_left; stop "VO-Left"
    [[ "$(phrase)" == "pointing to the ${words[$((hour % 12 + 1))]}" ]] || fail "VO-Left did not bring the hand back to the $hour"
    vo_out; stop "VO-Shift-Up"
    vo_space; stop "VO-Space"
    wait_for_the_line_after "The line after VO-Space"
    expect_the_step_ended
fi

say "== Tab"
if open_the_hour_step; then
    reached=""
    for i in {1..8}; do
        key 48; stop "Tab"
        [[ "$(under)" == *"the short hand slider"* ]] && { reached=1; break; }
    done
    if [ -n "$reached" ]; then
        hour=$(hour_asked)
        for i in $(seq 1 "$hour"); do key 126; stop "Up Arrow"; done
        [[ "$(phrase)" == "pointing to the ${words[$((hour % 12 + 1))]}" ]] || fail "the Up Arrow did not bring the hand to the $hour"
        key 36; stop "Return"
        wait_for_the_line_after "The line after Return"
        expect_the_step_ended
    else
        fail "Tab did not reach the hand"
    fi
fi

# Sets the hand with VO-Right or VO-Left to the number of places from the twelve that $1 gives
# (VO-Left goes the other way), checks it with VO-Space and reads what VoiceOver says then, for
# the hand a wrong hour: past the hour asked, where the line says where the hand points, or short
# of it, where the line is a hint. Fails unless the phrase holds $2.
check_the_hand_at() {
    local label=$1 places=$2 expected=$3 i
    say "== $label"
    open_the_hour_step && to "the short hand" || return
    vo_in; stop "VO-Shift-Down"
    if (( places >= 0 )); then
        for i in $(seq 1 "$places"); do vo_right; stop "VO-Right"; done
    else
        for i in $(seq 1 $(( -places ))); do vo_left; stop "VO-Left"; done
    fi
    vo_space
    sleep 2
    stop "VO-Space"
    [[ "$(phrase)" == *"$expected"* ]] || fail "$label: VoiceOver did not say \"$expected\""
}

# The hand set to the hour asked is let go there, and VoiceOver says the line that follows.
check_the_hand_at_the_hour() {
    say "== The right hour"
    open_the_hour_step && to "the short hand" || return
    vo_in; stop "VO-Shift-Down"
    local i
    for i in $(seq 1 "$1"); do vo_right; stop "VO-Right"; done
    vo_space
    wait_for_the_line_after "The line after VO-Space"
}

# The hour asked is read from the line, and the hand is then set to a wrong one. Past the hour the
# line says where the hand points; short of it the line is a hint.
say "== The hour asked"
hour=""
if open_the_hour_step && to "the short hand"; then hour=$(hour_asked); fi
if [ -n "$hour" ]; then
    if (( hour <= 9 )); then
        check_the_hand_at "A miss, past the hour asked" $((hour + 2)) "Turn it to the"
    elif (( hour == 10 )); then
        check_the_hand_at "A miss, past the hour asked" -1 "Turn it to the"
    else
        say "A miss, past the hour asked: skipped, for the hour asked is the $hour"
    fi
    # A hand let go two places or more short of the hour is a hint, not a miss.
    if (( hour >= 3 )); then
        check_the_hand_at "A hint, short of the hour asked" $((hour - 2)) "Keep going"
    else
        say "A hint, short of the hour asked: skipped, for the hour asked is the $hour"
    fi
    check_the_hand_at_the_hour "$hour"
else
    fail "the hour asked was not read"
fi

vo 'quit' > /dev/null
pkill -x "ChalkScript Studio" 2> /dev/null
if [ "$failures" -eq 0 ]; then say "voiceover.sh: passed"; else say "voiceover.sh: $failures failed"; fi
[ "$failures" -eq 0 ]
