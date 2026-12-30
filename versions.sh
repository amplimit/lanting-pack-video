# shellcheck shell=bash
#
# lanting-pack-video — sourced by setup.sh and uninstall.sh

# Prints the directories in /opt/lanting that hold a version of $1 (ffmpeg or
# watch), by the names setup.sh gives them: nothing else that starts with
# "ffmpeg-" or "watch-" is this pack's.
versions() {
    local hash='[0-9a-f]{12}' pattern
    case "$1" in
        ffmpeg) pattern="n[0-9][0-9a-z.-]*-linux(arm)?64-$hash" ;;
        watch) pattern="$hash-$hash" ;;
        *) return 1 ;;
    esac
    # The setup.sh before 0.1.0 also made <version>.2 and <name>-previous.
    find /opt/lanting -mindepth 1 -maxdepth 1 -type d -regextype posix-extended \
        -regex "/opt/lanting/$1-($pattern(\.[0-9]+)?|previous)"
}
