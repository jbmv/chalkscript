#!/bin/sh
# Runs the Studio's UI tests inside a macOS virtual machine, so that they take the guest's pointer,
# keyboard and screen and leave this Mac's alone. The guest is run by Tart (https://tart.run) with
# no window. Apple's licence for macOS allows two macOS guests on each Mac, for software
# development and testing among other purposes.
#
#   scripts/ui-tests-in-vm.sh setup             make the guest from the Xcode image, once
#   scripts/ui-tests-in-vm.sh run [TEST...]     test the committed tree at UITEST_VM_REF
#   scripts/ui-tests-in-vm.sh stop              stop the guest
#   scripts/ui-tests-in-vm.sh remove            delete the guest (the pulled image stays cached)
#   scripts/ui-tests-in-vm.sh image-languages   read the image's own languages, for UITEST_VM_LANGUAGES=image
#
# TEST is passed to Studio/UITests/run.sh, as StudioUITests/testX. The environment chooses where
# things go:
#   TART_HOME        Tart's images and guests (Tart's default is ~/.tart)
#   UITEST_VM        the guest's name, default chalkscript-uitest
#   UITEST_VM_IMAGE  the image `setup` clones, default the Xcode image for macOS 27 with Xcode 27.2
#   UITEST_VM_WORK   the folder shared with the guest: the tree under test and each run's results,
#                    default ~/.cache/chalkscript-uitest-vm
#   UITEST_VM_REF    the commit to test, default HEAD; uncommitted changes are not sent
#   UITEST_VM_KEEP_RUNNING  when set, `run` leaves the guest running for the next run
#   UITEST_VM_LANGUAGES     the languages the guest has for a run: `host` (default) gives it this
#                    Mac's languages and region; `image` gives it the image's own thirty or so,
#                    read once by `image-languages`
#   UITEST_VM_WAIT   seconds a command waits for another to finish with the guest, default 0
#
# One command uses the guest at a time. The lock is a link in the work folder that names the
# process holding it, so that a lock whose process is gone is taken over. A command that finds
# the guest in use says who holds it and exits with 75, or waits for UITEST_VM_WAIT seconds first.
# When TART_HOME or UITEST_VM_WORK is on a volume that is not attached, the command says so and
# exits with 69 before it touches anything.
#
# A run copies the tree into the guest's own disk, so that builds after the first are incremental,
# and copies the run's folder (log, result bundle, pictures, measure.txt) back to
# $UITEST_VM_WORK/results/<time>.
set -eu

vm="${UITEST_VM:-chalkscript-uitest}"
image="${UITEST_VM_IMAGE:-ghcr.io/cirruslabs/macos-golden-gate-xcode:27.2}"
work="${UITEST_VM_WORK:-$HOME/.cache/chalkscript-uitest-vm}"
ref="${UITEST_VM_REF:-HEAD}"
repo="$(cd "$(dirname "$0")/.." && pwd)"
# The images' account's password; the guest is reached only from this Mac's private network.
password=admin
share="/Volumes/My Shared Files/work"

# A folder on an external volume that is not attached would be made on the startup disk's /Volumes
# by mkdir -p, or by Tart for its home, so the volume is looked for first.
for folder in "${TART_HOME:-$HOME/.tart}" "$work"; do
    case "$folder" in
    /Volumes/*)
        volume=${folder#/Volumes/}; volume=${volume%%/*}
        mount | grep -q " on /Volumes/$volume (" \
            || { echo "ui-tests-in-vm.sh: the volume $volume is not attached, and $folder is on it" >&2; exit 69; }
        ;;
    esac
done

command -v tart > /dev/null || { echo "ui-tests-in-vm.sh: tart is needed (brew install openai/tools/tart)" >&2; exit 69; }

guest() { tart exec "$vm" "$@"; }

running() { tart get "$vm" --format json 2> /dev/null | grep -q '"Running" *: *true'; }

start() {
    if ! running; then
        mkdir -p "$work"
        # No window, sound or clipboard, so nothing of the guest reaches this Mac's screen or
        # speakers.
        nohup tart run "$vm" --no-graphics --no-audio --no-clipboard --dir="work:$work" \
            > "$work/tart-run.log" 2>&1 &
    fi
    i=0
    until guest true > /dev/null 2>&1; do
        i=$((i + 1))
        [ "$i" -lt 120 ] || { echo "ui-tests-in-vm.sh: the guest did not answer in 240 s" >&2; exit 70; }
        sleep 2
    done
    guest test -d "$share" || { echo "ui-tests-in-vm.sh: $vm is running without the shared folder; stop it and run again" >&2; exit 70; }
}

stop() { running && tart stop "$vm" || true; }

# One command at a time uses the guest. The lock is a symbolic link, which is made or refused in
# one step, whose target says who holds it. A holder is gone when its process is, or when a
# process of that number started at another time.
lock="$work/lock"
started() { ps -o lstart= -p "$1" 2> /dev/null | sed 's/^ *//; s/ *$//'; }
mine="pid=$$;lstart=$(started $$);user=$(id -un);command=${1:-} in $repo"
holder() { readlink "$lock" 2> /dev/null | sed -n "s/.*$1=\([^;]*\).*/\1/p"; }
release() { [ "$(readlink "$lock" 2> /dev/null)" != "$mine" ] || rm -f "$lock"; }
acquire() {
    mkdir -p "$work"
    waited=0
    until ln -s "$mine" "$lock" 2> /dev/null; do
        pid=$(holder pid)
        if [ -z "$pid" ] || [ "$(started "$pid")" != "$(holder lstart)" ]; then
            # Its process is gone, whether it was killed or not.
            [ -L "$lock" ] || continue
            rm -f "$lock"
            continue
        fi
        about="$(holder command) (process $pid, user $(holder user), since $(holder lstart))"
        if [ "$waited" -ge "${UITEST_VM_WAIT:-0}" ]; then
            echo "ui-tests-in-vm.sh: the guest $vm is in use by: $about" >&2
            exit 75
        fi
        [ "$waited" -gt 0 ] || echo "ui-tests-in-vm.sh: waiting for the guest $vm, in use by: $about" >&2
        sleep 5
        waited=$((waited + 5))
    done
    trap release EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
}

# Gives the guest the languages and region `$1` names: `host`, which are this Mac's, or `image`,
# which `image-languages` read. The images list some thirty preferred languages, among them Thai
# and Vietnamese, which make every line of text taller (18.5 points for 16), so the guest takes
# this Mac's by default, as the text the tests were written for. A guest stopped straight after
# `defaults write` can lose the change, so the file itself is read back.
set_languages() {
    case "$1" in
    host)
        languages=$(defaults read -g AppleLanguages | tr -d ' \n()"' | tr ',' ' ')
        locale=$(defaults read -g AppleLocale)
        ;;
    image)
        [ -f "$work/image-languages" ] || { echo "ui-tests-in-vm.sh: the image's languages are not known; run image-languages first" >&2; exit 64; }
        languages=$(sed -n 1p "$work/image-languages")
        locale=$(sed -n 2p "$work/image-languages")
        ;;
    *) echo "ui-tests-in-vm.sh: UITEST_VM_LANGUAGES is host or image, not $1" >&2; exit 64 ;;
    esac
    set -- $languages
    guest /bin/zsh -lc "defaults write -g AppleLanguages -array $languages && defaults write -g AppleLocale $locale"
    guest /bin/zsh -lc "for i in {1..30}; do f=~/Library/Preferences/.GlobalPreferences.plist; [[ \$(plutil -extract AppleLanguages.0 raw \$f) == '$1' && \$(plutil -extract AppleLanguages raw \$f) == $# ]] && exit 0; sleep 1; done; exit 1" \
        || { echo "ui-tests-in-vm.sh: the guest's languages were not saved" >&2; exit 70; }
}

case "${1:-}" in
setup|run|stop|remove|image-languages) acquire ;;
esac

case "${1:-}" in
setup)
    tart get "$vm" > /dev/null 2>&1 || tart clone "$image" "$vm"
    # A third of this Mac's cores and a quarter of its memory, at most 6 and 8 GB, and a screen of
    # the size most Macs present, in points at twice the pixels.
    cpus=$(( $(sysctl -n hw.ncpu) / 3 )); [ "$cpus" -le 6 ] || cpus=6; [ "$cpus" -ge 2 ] || cpus=2
    memory=$(( $(sysctl -n hw.memsize) / 4 / 1048576 )); [ "$memory" -le 8192 ] || memory=8192
    tart set "$vm" --cpu "$cpus" --memory "$memory" --display 1920x1080pt
    start
    # run.sh generates the project with XcodeGen.
    guest /bin/zsh -lc 'command -v xcodegen > /dev/null || HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen'
    # Automation Mode lets XCTest drive the guest's apps without asking for a password.
    guest /bin/zsh -lc "echo $password | sudo -S automationmodetool enable-automationmode-without-authentication"
    set_languages host
    stop
    echo "ui-tests-in-vm.sh: $vm is ready"
    ;;
run)
    shift
    mkdir -p "$work/results"
    rm -rf "$work/tree" && mkdir -p "$work/tree"
    git -C "$repo" archive "$ref" | tar -x -C "$work/tree"
    sha=$(git -C "$repo" rev-parse --short "$ref")
    start
    set_languages "${UITEST_VM_LANGUAGES:-host}"
    began=$(date +%s)
    guest /bin/zsh -lc "mkdir -p ~/chalkscript && rsync -a --checksum --delete --exclude Studio/build.noindex \"$share/tree/\" ~/chalkscript/"
    status=0
    # In the guest nobody is at the keyboard, so run.sh's wait for a minute without use is passed over.
    guest /bin/zsh -lc "cd ~/chalkscript && STUDIO_UITEST_KEEP=1 STUDIO_UITEST_FORCE=1 Studio/UITests/run.sh $*" \
        > "$work/last-run.txt" 2>&1 || status=$?
    cat "$work/last-run.txt"
    kept=$(sed -n 's/^run.sh: kept //p' "$work/last-run.txt" | tail -1)
    if [ -n "$kept" ]; then
        out="$work/results/$(date +%Y%m%d-%H%M%S)-$sha"
        # The run's folder also holds the copies' sockets, which cannot be copied.
        guest /bin/zsh -lc "find \"$kept\" -type s -delete; cp -R \"$kept\" \"$share/results/$(basename "$out")\" && rm -rf \"$kept\""
        echo "ui-tests-in-vm.sh: results in $out"
    fi
    echo "ui-tests-in-vm.sh: tested $sha in $vm; exit $status; $(( $(date +%s) - began )) s with the guest running"
    [ -n "${UITEST_VM_KEEP_RUNNING:-}" ] || stop
    exit $status
    ;;
image-languages)
    # The image's languages are read in a clone of it that is made for this and deleted.
    tart clone "$image" "$vm-image"
    (
        vm="$vm-image"
        start
        {
            guest /bin/zsh -lc "defaults read -g AppleLanguages" | tr -d ' \n()"' | tr ',' ' '
            echo
            guest /bin/zsh -lc "defaults read -g AppleLocale"
        } > "$work/image-languages"
        stop
    ) || { tart delete "$vm-image" 2> /dev/null; exit 70; }
    tart delete "$vm-image"
    echo "ui-tests-in-vm.sh: the image's languages are in $work/image-languages"
    ;;
stop) stop ;;
remove) stop; tart delete "$vm" ;;
*) sed -n '2,35p' "$0" >&2; exit 64 ;;
esac
