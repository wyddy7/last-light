#!/bin/bash
# Runs a Godot project inside a browser tab: addons/pane/run.sh [game args]   (macOS; tested on Godot 4.7.2)
# PORT (8099) the page: http://127.0.0.1:$PORT · GODOT the binary · PANE_SIZE (1280x720)
# The game gets no window: Godot's embedded display is the one its editor uses for the Game tab, and it needs somebody
# to talk to, so a socket that swallows everything stands in for the editor. Ends with the game or with Ctrl-C.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PORT=${PORT:-8099} EAR=$((${PORT:-8099} + 2))
GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
nc -lk 127.0.0.1 "$EAR" >/dev/null 2>&1 & NC=$!
trap 'kill $NC $GAME 2>/dev/null' EXIT
trap 'exit 0' TERM INT
sleep 0.2
"$GODOT" --path "${PROJECT:-$HERE/../..}" --embedded --remote-debug "tcp://127.0.0.1:$EAR" --ignore-error-breaks \
  --resolution "${PANE_SIZE:-1280x720}" -- "--pane=$PORT" "$@" & GAME=$!
wait $GAME
