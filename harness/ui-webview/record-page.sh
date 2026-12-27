#!/usr/bin/env bash
# Makes page.mp4: harness-demos-ui-webview/page writes a picture at each step,
# taken by a headless Chrome or Edge; ffmpeg joins them. No window opens.
# Needs cl-repo, Chrome or Edge and ffmpeg. About a minute. SBCL names the
# program when it is not on PATH.
set -euo pipefail
cd "$(dirname "$0")"
frames="$(mktemp -d ./frames.XXXXXX)"
trap 'rm -rf "$frames"' EXIT
cl_repo=cl-repo
command -v cl-repo > /dev/null || cl_repo=cl-repo.cmd
FRAMES="$frames" "$cl_repo" run -- "${SBCL:-sbcl}" --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-webview/page)' \
  --load record-page.lisp > "$frames/log" 2>&1 \
  || { tail -30 "$frames/log"; exit 1; }
ffmpeg -loglevel error -y -f concat -i "$frames/frames.txt" -vf fps=25 \
  -c:v libx264 -crf 26 -pix_fmt yuv420p -movflags +faststart page.mp4
ls -l page.mp4
