#!/usr/bin/env bash
#
# lanting-pack-video — the installer `lanting pack` runs, as root
#
# Installs into /opt/lanting, once for all agents on the host:
#   ffmpeg-<version>  ffmpeg and ffprobe (an LGPL build of FFmpeg-Builds), their
#                     licence texts, and a font for the labels of frames
#   watch-<version>   the /watch scripts of bradautomates/claude-video, yt-dlp,
#                     and lanting-watch (lanting_watch.py), which runs them
#   ffmpeg, watch     links to the versions in use, which agents see
# and the link /usr/local/bin/lanting-watch.
#
# Both are made aside and tried on a short clip, and only then are the links
# switched, so an install that fails (no network, a full disk) leaves the
# version before working. An agent that is running keeps the directories it
# started with until it is restarted: the version before is kept for it, and
# removed by the next install that brings another.
#
# Every download is pinned to one version and checked against its SHA-256.

set -euo pipefail

# ffmpeg's release/9.0 branch at n9.0.2-39-g7adfbe40dc. FFmpeg-Builds keeps
# the last build of each month for two years (its daily builds for 14 days):
# pin only a month's last one, and a newer one before October 2028.
FFMPEG_BUILD="ffmpeg-n9.0.2-39-g7adfbe40dc"
FFMPEG_BRANCH=9.0
FFMPEG_URL=https://github.com/FFmpeg-Builds/FFmpeg-Builds/releases/download/autobuild-2026-10-31-12-59
FFMPEG_SHA256_LINUX64=6046d6731b26f58887e953561551d254a6eec9fbca4100dfeab56e19af8328d5
FFMPEG_SHA256_LINUXARM64=3d1f66827a73ce5a446312bc4924234dc1515726d3743e2df35c0177e1f82128

# Release 0.3.2 of claude-video, commit 03ceb42f7fa2: the file its author
# uploaded, which GitHub does not make anew as it does the source archives.
WATCH_VERSION=0.3.2
WATCH_COMMIT=03ceb42f7fa2
WATCH_URL="https://github.com/bradautomates/claude-video/releases/download/v$WATCH_VERSION/watch.skill"
WATCH_SHA256=8779f43b67d4de78739967c9b0f0bfa680b691b816a08b6dcc1fa174be7bec79

# Pure-Python wheels from PyPI, which never replaces a file.
YTDLP_VERSION=2026.12.12
YTDLP_URL=https://files.pythonhosted.org/packages/c8/b0/648ddb4e9c0a03af66f85e363f8034def1ca281c48e73118238e00676299/yt_dlp-2026.12.12-py3-none-any.whl
YTDLP_SHA256=76b13e5485f34841bf10807be1103bb9d8e0551c0aef9aedbfd0e8eb69d9d974
EJS_URL=https://files.pythonhosted.org/packages/96/5b/283da7401a1450e3da44781dc95c6877ffb66769094e4cccf2a3f5443a66/yt_dlp_ejs-0.9.0-py3-none-any.whl
EJS_SHA256=26645e3c6ef8cf9fe1ecd99fbbc56c4e2571ee00d0e405bf042b8ceeed55659b

PACK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMMAND=/usr/local/bin/lanting-watch
# The host's python3, which agents see too.
PYTHON=/usr/bin/python3
# MB of room for the downloads of each and a version beside the one in use.
# The README says what a first install needs: both, one after the other.
FFMPEG_MB=700
WATCH_MB=100
WORK=""

# shellcheck source=versions.sh
. "$PACK_DIR/versions.sh"

log() { printf '[video] %s\n' "$*"; }
err() { printf '[video] %s\n' "$*" >&2; }
cleanup() { if [ -n "$WORK" ]; then rm -rf "${WORK:?}"; fi; }

check_host() {
    local tool glibc
    if [ "$(id -u)" -ne 0 ]; then
        err "run it as root: sudo lanting pack install video"
        exit 1
    fi
    for tool in curl tar sha256sum getconf "$PYTHON"; do
        if ! command -v "$tool" > /dev/null; then
            err "$tool is missing: install it first (Debian and Ubuntu: apt-get install curl tar python3)"
            exit 1
        fi
    done
    if ! "$PYTHON" -I -S -c 'import sys; sys.exit(sys.version_info < (3, 11))'; then
        err "yt-dlp needs Python 3.11 or later; $PYTHON is $("$PYTHON" -V 2>&1)"
        exit 1
    fi
    if ! "$PYTHON" -I -S -c 'import compileall, lzma, zipfile' 2> /dev/null; then
        err "$PYTHON lacks parts of its standard library: install the full package (Debian and Ubuntu: apt-get install python3)"
        exit 1
    fi
    glibc="$(getconf GNU_LIBC_VERSION 2> /dev/null | cut -d' ' -f2)" || true
    if [ -z "$glibc" ] || [ "$(printf '2.28\n%s\n' "$glibc" | sort -V | head -n 1)" != 2.28 ]; then
        err "ffmpeg needs glibc 2.28 or later; this host has ${glibc:-none}"
        exit 1
    fi
    case "$(uname -m)" in
        x86_64) ffmpeg_target=linux64 ffmpeg_sha256="$FFMPEG_SHA256_LINUX64" ;;
        aarch64 | arm64) ffmpeg_target=linuxarm64 ffmpeg_sha256="$FFMPEG_SHA256_LINUXARM64" ;;
        *) err "no ffmpeg for $(uname -m): x86_64 and aarch64 only"; exit 1 ;;
    esac
    # Agents would run whatever is there instead of lanting-watch.
    if [ -e "$COMMAND" ] || [ -L "$COMMAND" ]; then
        if [ "$(readlink "$COMMAND")" != /opt/lanting/watch/bin/lanting-watch ]; then
            err "$COMMAND is not this pack's: move it away first"
            exit 1
        fi
    fi
    mkdir -p /opt/lanting
}

check_space() {
    local available
    available="$(df -Pm /opt/lanting | awk 'NR == 2 {print $4}')"
    if [ "$available" -lt "$1" ]; then
        err "$available MB free in /opt/lanting; the install needs $1 MB"
        exit 1
    fi
}

# Downloads $1 to $2, which must have the SHA-256 $3.
fetch() {
    curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 --connect-timeout 20 "$1" -o "$2"
    if ! echo "$3  $2" | sha256sum -c --status; then
        err "$1 is not the file this pack was made with (SHA-256 $3)"
        return 1
    fi
}

sha256_of() {
    sha256sum "$1" | cut -d' ' -f1
}

# The name of the directory of the build that the text $2 describes.
name_of() {
    printf '%s-%s' "$1" "$(printf '%s' "$2" | sha256sum | cut -c 1-12)"
}

# Whether the ffmpeg in $1 makes a clip on this host: $WORK/clip.mp4.
ffmpeg_works() {
    "$1/bin/ffprobe" -version > "$WORK/log" 2>&1 \
        && "$1/bin/ffmpeg" -hide_banner -nostdin -y -f lavfi -i testsrc=duration=2:size=320x180:rate=5 \
            -f lavfi -i sine=duration=2 -c:v libopenh264 -c:a aac "$WORK/clip.mp4" > "$WORK/log" 2>&1
}

# Whether the lanting-watch in $1 takes $WORK/clip.mp4 apart.
watch_works() {
    local try
    try="$(mktemp -d "$WORK/try.XXXXXX")"
    "$1/bin/yt-dlp" --version > "$WORK/log" 2>&1 \
        && (cd "$try" && "$1/bin/lanting-watch" "$WORK/clip.mp4" --max-frames 4 > "$WORK/log" 2>&1) \
        && grep -q 'part-000.mp3' "$WORK/log" && grep -q 'sheet-01.jpg' "$WORK/log"
}

# The version of $1 that is the build $2: the one in use, or the one named $3.
installed() {
    local directory
    for directory in "$(readlink "/opt/lanting/$1")" "$3"; do
        if [ -n "$directory" ] && [ "$(cat "/opt/lanting/$directory/BUILD" 2> /dev/null)" = "$2" ]; then
            echo "$directory"
            return
        fi
    done
}

# Makes ffmpeg in $1, from the archive $2.
make_ffmpeg() {
    local top="${2%.tar.xz}"
    log "downloading ffmpeg ${FFMPEG_BUILD#ffmpeg-}"
    fetch "$FFMPEG_URL/$2" "$WORK/ffmpeg.tar.xz" "$ffmpeg_sha256"
    mkdir "$1"
    # Python has xz, which a minimal host does not.
    "$PYTHON" -I -S -c 'import lzma, shutil, sys; shutil.copyfileobj(lzma.open(sys.argv[1]), sys.stdout.buffer)' \
        "$WORK/ffmpeg.tar.xz" \
        | tar -x -C "$1" --strip-components=1 --no-same-owner \
            "$top/bin/ffmpeg" "$top/bin/ffprobe" "$top/LICENSE.txt"
    rm "$WORK/ffmpeg.tar.xz"
    # The LGPL v3 the build is under refers to the GPL v3.
    install -m 0644 "$PACK_DIR/licenses/GPL-3.0.txt" "$1/COPYING.GPLv3"
    install -D -m 0644 -t "$1/fonts" "$PACK_DIR/fonts/DejaVuSansMono-Bold.ttf" "$PACK_DIR/fonts/LICENSE-DejaVu.txt"
}

# Makes lanting-watch, the /watch scripts and yt-dlp in $1.
make_watch() {
    local command option
    log "downloading claude-video $WATCH_VERSION and yt-dlp $YTDLP_VERSION"
    fetch "$WATCH_URL" "$WORK/watch.zip" "$WATCH_SHA256"
    fetch "$YTDLP_URL" "$WORK/yt-dlp.zip" "$YTDLP_SHA256"
    fetch "$EJS_URL" "$WORK/ejs.zip" "$EJS_SHA256"
    mkdir -p "$1/upstream/skills" "$1/python" "$1/bin"
    "$PYTHON" -I -m zipfile -e "$WORK/watch.zip" "$1/upstream/skills"
    "$PYTHON" -I -m zipfile -e "$WORK/yt-dlp.zip" "$1/python"
    "$PYTHON" -I -m zipfile -e "$WORK/ejs.zip" "$1/python"
    install -m 0644 "$PACK_DIR/licenses/LICENSE-claude-video.txt" "$1/upstream/LICENSE"
    install -m 0644 "$PACK_DIR/lanting_watch.py" "$1/lanting_watch.py"
    for command in lanting-watch yt-dlp; do
        option=""
        if [ "$command" = yt-dlp ]; then option=" --yt-dlp"; fi
        # -I and -S: nothing of the environment, the agent's files or the
        # host's own Python packages is imported.
        cat > "$1/bin/$command" <<SH
#!/bin/sh
here="\$(dirname "\$(readlink -f "\$0")")"
exec $PYTHON -I -S "\$here/../lanting_watch.py"$option "\$@"
SH
        chmod 0755 "$1/bin/$command"
    done
    # Agents cannot write here, so Python could not keep what it compiles.
    "$PYTHON" -I -m compileall -q "$1" > /dev/null
}

# Points the link $2 at $1 in one rename.
point() {
    ln -s "$1" "$WORK/link"
    mv -T "$WORK/link" "$2"
}

# Puts what was made in $WORK/$1, if anything was, at /opt/lanting/$2.
place() {
    if [ -d "$WORK/$1" ]; then
        # One that is there does not work.
        if [ -e "/opt/lanting/$2" ]; then
            mv -T "/opt/lanting/$2" "$WORK/$1.broken"
        fi
        mv -T "$WORK/$1" "/opt/lanting/$2"
    fi
}

# Points the link $1 at the version $2. The version it pointed at is kept,
# and named in .$1.previous for the next run; older ones are removed.
switch() {
    local link="/opt/lanting/$1" record="/opt/lanting/.$1.previous" current="" directory
    if [ -L "$link" ]; then
        current="$(readlink "$link")"
    elif [ -e "$link" ]; then
        # The first setup.sh installed right there.
        if [ -e "$link-previous" ]; then
            mv -T "$link-previous" "$WORK/$1.older"
        fi
        mv -T "$link" "$link-previous"
        current="$1-previous"
    fi
    if [ "$current" != "$2" ]; then
        if [ -n "$current" ]; then
            echo "$current" > "$WORK/record"
            mv -T "$WORK/record" "$record"
        fi
        point "$2" "$link"
    fi
    while read -r directory; do
        case "${directory##*/}" in
            "$2" | "$(cat "$record" 2> /dev/null)") ;;
            *) rm -rf "${directory:?}" ;;
        esac
    done < <(versions "$1")
}

main() {
    local ffmpeg_target="" ffmpeg_sha256="" archive ffmpeg ffmpeg_build watch watch_build
    umask 022
    check_host
    # What a run that was killed left, one of the earlier setup.sh too.
    rm -rf /opt/lanting/.video.?????? /opt/lanting/.ffmpeg.?????? /opt/lanting/.watch.??????
    rm -f /opt/lanting/.ffmpeg.link /opt/lanting/.watch.link /opt/lanting/.lanting-watch.link \
        /opt/lanting/.ffmpeg.previous.new /opt/lanting/.watch.previous.new
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    WORK="$(mktemp -d /opt/lanting/.video.XXXXXX)"

    # All a version is made from: with another file or pin it is another one.
    archive="$FFMPEG_BUILD-$ffmpeg_target-lgpl-$FFMPEG_BRANCH.tar.xz"
    ffmpeg_build="$archive $ffmpeg_sha256 font $(sha256_of "$PACK_DIR/fonts/DejaVuSansMono-Bold.ttf") gpl $(sha256_of "$PACK_DIR/licenses/GPL-3.0.txt")"
    watch_build="claude-video $WATCH_SHA256 yt-dlp $YTDLP_SHA256 yt-dlp-ejs $EJS_SHA256 wrapper $(sha256_of "$PACK_DIR/lanting_watch.py") installer $(declare -f make_watch | sha256sum | cut -d' ' -f1)"

    ffmpeg="$(installed ffmpeg "$ffmpeg_build" "$(name_of "$FFMPEG_BUILD-$ffmpeg_target" "$ffmpeg_build")")"
    if [ -n "$ffmpeg" ] && ffmpeg_works "/opt/lanting/$ffmpeg"; then
        log "ffmpeg ${FFMPEG_BUILD#ffmpeg-} is installed already"
    else
        check_space "$FFMPEG_MB"
        make_ffmpeg "$WORK/ffmpeg" "$archive"
        echo "$ffmpeg_build" > "$WORK/ffmpeg/BUILD"
        chmod -R u=rwX,go=rX "$WORK/ffmpeg"
        ffmpeg="$(name_of "$FFMPEG_BUILD-$ffmpeg_target" "$ffmpeg_build")"
        if ! ffmpeg_works "$WORK/ffmpeg"; then
            tail -n 40 "$WORK/log" >&2
            err "ffmpeg does not work on this host (its output is above)"
            exit 1
        fi
    fi

    watch="$(installed watch "$watch_build" "$(name_of "watch-$WATCH_COMMIT" "$watch_build")")"
    if [ -n "$watch" ] && watch_works "/opt/lanting/$watch"; then
        log "claude-video $WATCH_VERSION and yt-dlp $YTDLP_VERSION are installed already"
    else
        check_space "$WATCH_MB"
        make_watch "$WORK/watch"
        echo "$watch_build" > "$WORK/watch/BUILD"
        chmod -R u=rwX,go=rX "$WORK/watch"
        watch="$(name_of "watch-$WATCH_COMMIT" "$watch_build")"
        # lanting-watch looks for ffmpeg beside itself.
        [ -d "$WORK/ffmpeg" ] || ln -s "/opt/lanting/$ffmpeg" "$WORK/ffmpeg"
        if ! watch_works "$WORK/watch"; then
            tail -n 40 "$WORK/log" >&2
            err "lanting-watch does not work on this host (its output is above)"
            exit 1
        fi
        if [ -L "$WORK/ffmpeg" ]; then rm "$WORK/ffmpeg"; fi
    fi

    # Nothing in use was changed up to here; from here on nothing is
    # downloaded.
    place ffmpeg "$ffmpeg"
    place watch "$watch"
    switch ffmpeg "$ffmpeg"
    switch watch "$watch"
    point /opt/lanting/watch/bin/lanting-watch "$COMMAND"
    log "installed: lanting-watch, claude-video $WATCH_VERSION, yt-dlp $YTDLP_VERSION, ffmpeg ${FFMPEG_BUILD#ffmpeg-}"
}

main
