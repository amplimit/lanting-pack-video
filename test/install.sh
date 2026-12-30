#!/usr/bin/env bash
#
# Installs the pack's archive with `lanting pack`, takes a video apart, from a
# file and from a URL, updates it, has updates fail, and removes it; then takes
# over an install made by the setup.sh before 0.1.0, in the directory given
# second. Run on a machine to throw away, as a user with sudo:
#
#   CI=true bash test/install.sh lanting-pack-video-0.1.0.tar.gz earlier

set -euo pipefail

[ "${CI:-}" = true ] || { echo "only on a machine to throw away, with CI=true" >&2; exit 2; }
archive="$(readlink -f "$1")"
earlier="$(readlink -f "$2")"
record=/etc/lanting/packs/video.toml
ffmpeg=/opt/lanting/ffmpeg/bin/ffmpeg
work="$(mktemp -d)"
server=""
cleanup() {
    if [ -n "$server" ]; then kill "$server"; fi
    rm -rf "${work:?}"
}
trap cleanup EXIT

ok() { printf 'ok   %s\n' "$*"; }
die() { printf 'FAIL %s\n' "$*" >&2; exit 1; }

# The archive as version $1, after the command $2 is run in its files.
repack() {
    rm -rf "${work:?}/files"
    mkdir "$work/files"
    tar -xzf "$archive" -C "$work/files" --strip-components=1
    sed -i "s/^version = .*/version = \"$1\"/" "$work/files/pack.toml"
    (cd "$work/files" && eval "$2")
    tar -czf "$work/video-$1.tar.gz" -C "$work/files" .
    printf '%s' "$work/video-$1.tar.gz"
}

# Takes the video $1 apart: frames, a contact sheet and the sound.
watch() {
    (
        cd "$work"
        rm -rf video
        lanting-watch "$1" --max-frames 8 > report.md
        grep -q 'Resolution:\*\* 640x360 (h264)' report.md
        for file in frames/frame_0001.jpg sheet-01.jpg audio/part-000.mp3; do
            [ -s "$(echo video/watch-*/"$file")" ]
        done
    ) || { cat "$work/report.md" >&2; die "$2"; }
    ok "$2"
}

# What is in /opt/lanting, and where its links point.
layout() {
    sudo find /opt/lanting -mindepth 1 -maxdepth 1 -printf '%f %l\n' | sort
}

remove() {
    local path
    # Another's, and what an install that was killed leaves.
    sudo mkdir -p /opt/lanting/ffmpeg-tools /opt/lanting/watch-other /opt/lanting/.video.a1B2c3
    sudo lanting pack remove video --yes
    for path in /usr/local/bin/lanting-watch /var/lib/lanting/packs/video "$record"; do
        if [ -e "$path" ] || [ -L "$path" ]; then die "$path was left"; fi
    done
    [ "$(layout | tr -d ' ' | paste -sd' ')" = "ffmpeg-tools watch-other" ] || { layout >&2; die "$1"; }
    sudo rmdir /opt/lanting/ffmpeg-tools /opt/lanting/watch-other
    ok "$1"
}

sudo lanting pack install "$archive" --unsigned-ok --yes
grep -q '^installed_by' "$record" || die "no record"
"$ffmpeg" -hide_banner -loglevel error -nostdin -f lavfi -i testsrc2=duration=8:size=640x360:rate=10 \
    -f lavfi -i sine=duration=8 -c:v libopenh264 -c:a aac "$work/clip.mp4"
watch clip.mp4 "installed: takes a file apart"
python3 -m http.server --bind 127.0.0.1 --directory "$work" 8765 > /dev/null 2>&1 &
server=$!
sleep 2
watch http://127.0.0.1:8765/clip.mp4 "downloads a URL and takes it apart"

before="$(readlink /opt/lanting/watch)"
ffmpeg_before="$(readlink /opt/lanting/ffmpeg)"
sudo lanting pack install "$(repack 900.0.0 'echo "# another" >> lanting_watch.py')" --unsigned-ok --yes
[ "$(readlink /opt/lanting/watch)" != "$before" ] || die "lanting-watch was not replaced"
[ -d "/opt/lanting/$before" ] || die "the version before, which agents may be running, was removed"
[ "$(readlink /opt/lanting/ffmpeg)" = "$ffmpeg_before" ] || die "ffmpeg was replaced though it is the same"
watch clip.mp4 "updated"

# ffmpeg is made first: one that is new must not be switched to when what
# follows fails.
installed="$(layout)"
refused() {
    if sudo lanting pack install "$1" --unsigned-ok --yes; then
        die "installed: $2"
    fi
    [ "$(layout)" = "$installed" ] || { layout >&2; die "$2 changed what is installed"; }
    watch clip.mp4 "an update that fails leaves the version before working: $2"
}
refused "$(repack 900.0.1 'echo >> fonts/LICENSE-DejaVu.txt; echo >> licenses/GPL-3.0.txt; sed -i s/^EJS_SHA256=./EJS_SHA256=0/ setup.sh')" \
    "a download with another SHA-256"
refused "$(repack 900.0.2 'sed -i "1a raise SystemExit(1)" lanting_watch.py')" \
    "a lanting-watch that does not run"

sudo lanting pack install "$(repack 900.0.3 'echo "# yet another" >> lanting_watch.py')" --unsigned-ok --yes
[ ! -e "/opt/lanting/$before" ] || die "the version two updates back was left"
remove "removed, with nothing else in /opt/lanting"

sudo "$earlier/setup.sh"
before="$(readlink /opt/lanting/watch)"
ffmpeg_before="$(stat -L -c '%n %i' /opt/lanting/ffmpeg)"
sudo lanting pack install "$archive" --unsigned-ok --yes
[ "$(stat -L -c '%n %i' /opt/lanting/ffmpeg)" = "$ffmpeg_before" ] || die "ffmpeg was downloaded again"
[ -d "/opt/lanting/$before" ] || die "the version before, which agents may be running, was removed"
watch clip.mp4 "took over an install of setup.sh"
remove "removed what it took over"
