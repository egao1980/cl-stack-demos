#!/bin/bash
# Record a cl-stack-micro session: run.sh in an iTerm2 window that this script
# opens, the lines of prompts.txt typed one per turn, captured with ffmpeg
# (AVFoundation) and cropped to that window.
# - Input goes only to the window's own session (write text). No System Events
#   keystrokes: other iTerm2 windows are in use.
# - Writes recording/micro-demo.mp4, recording/events.tsv,
#   recording/final-screen.txt and demo-output.txt (the session log).
#
# Environment:
#   PROFILE   iTerm2 profile for the window (default: the default profile)
#   MAXTIME   give up after this many seconds (default 1200)
#   TURNTIME  longest wait for one turn (default 420)
#   MICRO_HOME, WORKSPACE_ENV: see run.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
PROFILE=${PROFILE:-}
MAXTIME=${MAXTIME:-1200}
TURNTIME=${TURNTIME:-420}
RX=${RX:-110} RY=${RY:-25} RW=1600 RH=900   # RX clears a Dock on the left

for tool in ffmpeg ffprobe osascript cl-repo; do
  command -v "$tool" > /dev/null || { echo "record.sh: $tool is not on PATH" >&2; exit 2; }
done

out="$here/recording"
work=$(mktemp -d "${TMPDIR:-/tmp}/micro-demo-rec.XXXXXX")
mkdir -p "$out"
: > "$work/events.tsv"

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
# say: the text travels inside an AppleScript string, so \ and " are escaped.
say() {
  local t
  t=$(printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')
  osascript -e "tell application \"iTerm2\" to tell current session of window id $W to write text \"$t\""
}
screen() { osascript -e "tell application \"iTerm2\" to tell current session of window id $W to get contents" 2> /dev/null; }
# The last line that is not blank, without trailing spaces.
last_line() { screen | awk 'NF { l = $0 } END { sub(/[ \t]+$/, "", l); print l }'; }
# Wait until micro shows its prompt. A "?" line is a (read-line): hand the choice back.
wait_prompt() {
  local until=$(( $(date +%s) + $1 )) l
  while [ "$(date +%s)" -lt "$until" ]; do
    l=$(last_line)
    case "$l" in
      ">") return 0 ;;
      "?") ev read-line; say "your call, decide yourself"; sleep 2 ;;
    esac
    sleep 1
  done
  return 1
}

ev "window $(osascript -e "tell application \"iTerm2\" to tell current session of window id $W to get columns" 2> /dev/null)x$(osascript -e "tell application \"iTerm2\" to tell current session of window id $W to get rows" 2> /dev/null)"

sleep 2
say "cd '$here' && clear"
sleep 1
say "MICRO_WORK='$work/run' ./run.sh"
ev start

ok=1; n=0
if wait_prompt 180; then
  ev ready
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    n=$((n + 1))
    sleep 2
    say "$line"
    ev "line-$n"
    sleep 3
    if wait_prompt "$TURNTIME"; then ev "done-$n"; else ev "timeout-$n"; ok=0; break; fi
  done < "$here/prompts.txt"
else
  ev no-prompt; ok=0
fi

sleep 5
screen > "$out/final-screen.txt"
# End of input quits micro.
osascript -e "tell application \"iTerm2\" to tell current session of window id $W to write text (ASCII character 4) newline NO" > /dev/null 2>&1
sleep 3
kill -INT "$rec"; wait "$rec" 2> /dev/null; rec=""
say "exit"
sleep 1
osascript -e "tell application \"iTerm2\" to close window id $W" > /dev/null 2>&1
W=""

ffmpeg -y -loglevel error -i "$work/raw.mov" -vf "fps=15" -c:v libx264 -crf 28 -pix_fmt yuv420p \
  -movflags +faststart "$out/micro-demo.mp4" || { echo "record.sh: encoding failed, raw take in $work" >&2; exit 1; }
cp "$work/events.tsv" "$out/events.tsv"
# The session log, with home and temp paths replaced.
if [ -f "$work/run/session/session.lisp" ]; then
  cp "$work/run/session/session.lisp" "$here/demo-output.txt"
fi
# Temp and home paths out of the kept files (macOS shows the temp directory
# with and without /private, and with one or two slashes).
sed -i '' -E -e 's#(/private)?/var/folders/[^ ")]*/micro-demo-rec\.[A-Za-z0-9]+/run#<work>#g' -e "s|$HOME|~|g" \
  "$here/demo-output.txt" "$out/final-screen.txt" 2> /dev/null
d=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out/micro-demo.mp4")
echo "$out/micro-demo.mp4 dur=${d}s finished=$ok"
cat "$out/events.tsv"
[ "$ok" = 1 ] && rm -rf "$work"
[ "$ok" = 1 ]
