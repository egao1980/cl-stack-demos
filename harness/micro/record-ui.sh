#!/bin/sh
# Run from this demo or set MICRO_HOME to a synced checkout.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
sh "$here/ui.sh"
frames=$(mktemp -d)
trap 'rm -f "$frames"/frame-*.png; rmdir "$frames"' EXIT
swift "$here/recording/ui-frames.swift" "$here/ui-output.txt" "$frames"
ffmpeg -loglevel error -y -framerate 1/2 -i "$frames/frame-%d.png" \
  -vf fps=24,format=yuv420p -c:v libx264 -movflags +faststart "$here/recording/ui.mp4"
