#!/usr/bin/env bash
# Makes charts.mp4: a page a frame, a headless Chrome screenshot of each, ffmpeg.
# Needs cl-repo, Chrome (CHROME=path) and ffmpeg. About two minutes.
set -euo pipefail
cd "$(dirname "$0")"
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
frames="$(mktemp -d)"
trap 'rm -rf "$frames"' EXIT
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-canvas")' \
  --eval "(harness-demos-canvas:write-frames \"$frames/\")" > "$frames/load.log" 2>&1 \
  || { tail -30 "$frames/load.log"; exit 1; }
for page in "$frames"/frame-*.html; do
  "$chrome" --headless --hide-scrollbars --use-mock-keychain --window-size=1040,1740 \
    --screenshot="${page%.html}.png" "file://$page" 2> /dev/null
done
ffmpeg -loglevel error -y -framerate 10 -i "$frames/frame-%03d.png" \
  -vf scale=624:-2 -c:v libx264 -crf 26 -pix_fmt yuv420p -movflags +faststart charts.mp4
ls -l charts.mp4
