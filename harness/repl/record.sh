#!/bin/bash
# Record the repl-protocol backends demo: (harness-demos-repl:run-demos :pace 1.2)
# in an iTerm2 window that this script opens, captured with ffmpeg (AVFoundation)
# and cropped to that window.
# - Input goes only to the window's own session (write text). No System Events
#   keystrokes: other iTerm2 windows are in use.
# - Writes recording/repl-demo.mp4, recording/events.tsv, recording/final-screen.txt.
#
# Environment:
#   PACE      seconds between steps (default 1.2)
#   ONLY      section numbers, e.g. "3 4" (default: all)
#   PROFILE   iTerm2 profile for the window (default: the default profile);
#             pick one whose font gives at least 150 columns at 1600x900
#   MAXTIME   give up after this many seconds (default 1800)
#   CL_SOURCE_REGISTRY  passed on to the demo's shell when set (unpublished backends)
set -u

here=$(cd "$(dirname "$0")" && pwd)
PACE=${PACE:-1.2}
ONLY=${ONLY:-}
PROFILE=${PROFILE:-}
MAXTIME=${MAXTIME:-1800}
RX=${RX:-110} RY=${RY:-25} RW=1600 RH=900   # RX clears a Dock on the left
DONE="repl-demo finished"

for tool in ffmpeg ffprobe osascript cl-repo; do
  command -v "$tool" > /dev/null || { echo "record.sh: $tool is not on PATH" >&2; exit 2; }
done

out="$here/recording"
work=$(mktemp -d "${TMPDIR:-/tmp}/repl-demo-rec.XXXXXX")
mkdir -p "$out"
: > "$work/events.tsv"

# The command typed into the window. No double quotes in it: it travels inside
# an AppleScript string. awk drops the compile output before the version line.
args=":pace $PACE"
[ -n "$ONLY" ] && args="$args :only (quote ($ONLY))"
demo="cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' --eval '(asdf:load-system :harness-demos-repl)' --eval '(harness-demos-repl:run-demos $args)' 2>/dev/null | awk '/^repl-protocol [0-9]/ { p = 1 } p { print; fflush() }'"
[ -n "${CL_SOURCE_REGISTRY:-}" ] && demo="CL_SOURCE_REGISTRY='$CL_SOURCE_REGISTRY' $demo"
case "$demo" in *\"*|*\\*) echo "record.sh: the command holds a double quote or a backslash" >&2; exit 2 ;; esac

# Compile first, so the take starts printing at once.
echo "record.sh: loading the system once (compile) ..."
(cd "$here" && cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
   --eval '(asdf:load-system :harness-demos-repl)' > "$work/warm.log" 2>&1) \
  || { tail -30 "$work/warm.log"; echo "record.sh: the system does not load" >&2; exit 1; }

W=""; rec=""
finish() {
  [ -n "$rec" ] && kill -INT "$rec" 2> /dev/null && wait "$rec" 2> /dev/null
  [ -n "$W" ] && osascript -e "tell application \"iTerm2\" to close window id $W" > /dev/null 2>&1
  rec=""; W=""
}
trap 'finish; exit 130' INT TERM

# Screen pixels per point (2 on a Retina display): ffmpeg crops in pixels.
scale=$(system_profiler SPDisplaysDataType 2> /dev/null | awk '/Resolution:/ { px = $2 } /UI Looks like:/ { pt = $4 } END { if (px && pt) printf "%d", px / pt }')
scale=${scale:-1}

perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV' \
  ffmpeg -hide_banner -loglevel error -f avfoundation -capture_cursor 0 -framerate 15 -i "0:none" \
  -vf "crop=$((RW * scale)):$((RH * scale)):$((RX * scale)):$((RY * scale)),scale=$RW:$RH" \
  -t "$MAXTIME" -c:v libx264 -preset ultrafast -crf 23 -pix_fmt yuv420p \
  "$work/raw.mov" < /dev/null > "$work/ffmpeg.log" 2>&1 &
rec=$!
t0=$(perl -MTime::HiRes=time -e 'printf "%.1f", time')
ev() { printf "%s\t%s\n" "$(perl -MTime::HiRes=time -e "printf '%.1f', time - $t0")" "$1" >> "$work/events.tsv"; }

if [ -n "$PROFILE" ]; then make="create window with profile \"$PROFILE\""; else make="create window with default profile"; fi
W=$(osascript -e "tell application \"iTerm2\"
  set w to ($make)
  set bounds of w to {$RX, $RY, $((RX + RW)), $((RY + RH))}
  return id of w
end tell") || { echo "record.sh: no iTerm2 window" >&2; finish; exit 1; }

# Everything below talks to window id $W only.
say() { osascript -e "tell application \"iTerm2\" to tell current session of window id $W to write text \"$1\""; }
screen() { osascript -e "tell application \"iTerm2\" to tell current session of window id $W to get contents" 2> /dev/null; }
cols=$(osascript -e "tell application \"iTerm2\" to tell current session of window id $W to get columns" 2> /dev/null)
rows=$(osascript -e "tell application \"iTerm2\" to tell current session of window id $W to get rows" 2> /dev/null)
ev "window ${cols:-?}x${rows:-?}"
[ "${cols:-0}" -lt 150 ] 2> /dev/null && echo "record.sh: the window has ${cols} columns; long lines will wrap (set PROFILE to one with a smaller font)" >&2

sleep 2
say "cd '$here' && clear"
sleep 1
say "$demo"
ev command

# One event per section heading as it scrolls by, then the summary line.
seen=""; ok=0
deadline=$(( $(date +%s) + MAXTIME - 20 ))
while [ "$(date +%s)" -lt "$deadline" ]; do
  c=$(screen)
  for n in 1 2 3 4 5 6 7 8; do
    case " $seen " in *" $n "*) continue ;; esac
    if printf '%s\n' "$c" | grep -q "^== $n\. "; then seen="$seen $n"; ev "section-$n"; fi
  done
  if printf '%s\n' "$c" | grep -q "^$DONE"; then ok=1; ev finished; break; fi
  sleep 1
done
[ "$ok" = 1 ] || { ev timeout; echo "record.sh: no \"$DONE\" line after ${MAXTIME}s" >&2; }

sleep 6
screen > "$out/final-screen.txt"
kill -INT "$rec"; wait "$rec" 2> /dev/null; rec=""
say "exit"
sleep 1
osascript -e "tell application \"iTerm2\" to close window id $W" > /dev/null 2>&1
W=""

ffmpeg -y -loglevel error -i "$work/raw.mov" -vf "fps=15" -c:v libx264 -crf 28 -pix_fmt yuv420p \
  -movflags +faststart "$out/repl-demo.mp4" || { echo "record.sh: encoding failed, raw take in $work" >&2; exit 1; }
cp "$work/events.tsv" "$out/events.tsv"
d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out/repl-demo.mp4")
echo "$out/repl-demo.mp4 dur=${d}s finished=$ok"
cat "$out/events.tsv"
rm -rf "$work"
[ "$ok" = 1 ]
