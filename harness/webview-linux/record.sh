#!/usr/bin/env bash
# Run the demo on a private virtual display and record it: demo-output.txt,
# screenshot.png and windows.mp4. Needs Xvfb, xauth and ffmpeg. No window opens
# on your desktop. Usage: [DEMO_DISPLAY=:96] ./record.sh [command that runs SBCL]
set -eu
cd "$(dirname "$0")"
display="${DEMO_DISPLAY:-:96}"
if [ $# -eq 0 ]; then set -- cl-repo run -- sbcl --non-interactive --no-userinit; fi

private="$(mktemp -d)"
chmod 700 "$private"
unset WAYLAND_DISPLAY DISPLAY
export XAUTHORITY="$private/auth" XDG_RUNTIME_DIR="$private"
: > "$XAUTHORITY"
xauth -q add "$display" . "$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"
Xvfb "$display" -screen 0 960x540x24 -nolisten tcp -auth "$XAUTHORITY" > "$private/xvfb.log" 2>&1 &
xvfb=$!
film=
demo=
trap 'if [ -n "$demo" ]; then kill "$demo" 2>/dev/null || true; fi; if [ -n "$film" ]; then kill -INT "$film" 2>/dev/null || true; wait "$film" 2>/dev/null || true; fi; kill "$xvfb" 2>/dev/null || true; rm -rf "$private"' EXIT
sleep 2
kill -0 "$xvfb"

# Load first, so that the video starts with the first window.
status=0
DISPLAY="$display" GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1 NO_AT_BRIDGE=1 \
  DBUS_SESSION_BUS_ADDRESS=disabled: "$@" --eval '(require :asdf)' \
  --eval '(let* ((*standard-output* (make-broadcast-stream)) (*error-output* *standard-output*)) (asdf:load-system :harness-demos-webview-linux))' \
  --eval '(with-open-file (s "loaded.tmp" :direction :output :if-exists :supersede))' \
  --eval '(sleep 2)' \
  --eval '(unless (harness-demos-webview-linux:run-demo) (uiop:quit 1))' \
  > demo-output.txt 2>&1 < /dev/null &
demo=$!
while kill -0 "$demo" 2>/dev/null && [ ! -e loaded.tmp ]; do sleep 0.2; done
rm -f loaded.tmp
DISPLAY="$display" ffmpeg -y -loglevel error -f x11grab -framerate 15 -video_size 960x540 -i "$display" \
  -t 60 -c:v libx264 -pix_fmt yuv420p -crf 26 -movflags +faststart windows.mp4 < /dev/null &
film=$!
wait "$demo" || status=$?
demo=
kill -INT "$film" 2>/dev/null || true
wait "$film" 2>/dev/null || true
film=
ffprobe -v error -show_entries stream=codec_name,pix_fmt,width,height,duration -of default=nw=1 windows.mp4
exit "$status"
