#!/usr/bin/env bash
# Makes page.mp4, or with the argument "editing", "charts" or "drawings" that one's video:
# harness-demos-ui-webview/page writes a picture at each step, taken by a headless
# Chrome or Edge; ffmpeg joins them. No window opens.
# Needs cl-repo, Chrome or Edge and ffmpeg. About a minute. SBCL names the
# program when it is not on PATH.
set -euo pipefail
cd "$(dirname "$0")"
demo="${1:-page}"
case "$demo" in
  page) size=960:720 ;;
  editing) size=960:600 ;; # its page gets narrower: the rest is grey
  charts) size=1200:720 ;;
  drawings) size=760:640 ;;
  *) echo "usage: $0 [page|editing|charts|drawings]" >&2; exit 2 ;;
esac
frames="$(mktemp -d ./frames.XXXXXX)"
trap 'rm -rf "$frames"' EXIT
cl_repo=cl-repo
command -v cl-repo > /dev/null || cl_repo=cl-repo.cmd
DEMO="$demo" FRAMES="$frames" "$cl_repo" run -- "${SBCL:-sbcl}" --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-webview/page)' \
  --load record-page.lisp > "$frames/log" 2>&1 \
  || { tail -30 "$frames/log"; exit 1; }
ffmpeg -loglevel error -y -f concat -i "$frames/frames.txt" -vf "pad=$size:0:0:gray,fps=25" \
  -c:v libx264 -crf 26 -pix_fmt yuv420p -movflags +faststart "$demo.mp4"
ls -l "$demo.mp4"
