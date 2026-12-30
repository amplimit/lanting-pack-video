#!/usr/bin/env bash
#
# lanting-pack-video — what `lanting pack remove video` runs, as root
#
# Removes what setup.sh installs, also what it took over from an earlier
# setup.sh. `lanting pack` itself deletes only the links /opt/lanting/ffmpeg
# and /opt/lanting/watch, and only when they were not there before the pack.

set -euo pipefail

COMMAND=/usr/local/bin/lanting-watch

# shellcheck source=versions.sh
. "$(dirname "${BASH_SOURCE[0]}")/versions.sh"

if [ "$(readlink "$COMMAND")" = /opt/lanting/watch/bin/lanting-watch ]; then
    rm -f "$COMMAND"
fi
for name in ffmpeg watch; do
    mapfile -t directories < <(versions "$name")
    for directory in "${directories[@]}"; do
        if [ "/opt/lanting/$name" -ef "$directory" ]; then
            rm -f "/opt/lanting/$name"
        fi
        rm -rf "${directory:?}"
    done
    rm -f "/opt/lanting/.$name.previous"
done
# What an install that was killed left.
rm -rf /opt/lanting/.video.??????
