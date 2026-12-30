#!/bin/sh
# Compose paired captures from a successful record.sh run on macOS.
set -eu
cd "$(dirname "$0")"
dir=${1:?absolute path to the capture directory}
grep -q '  Verified   /' "$dir/driver.log"
swift frames.swift "$dir"
# The last frame needs an explicit end timestamp in the concat demuxer.
awk '{printf "file \047frame-%03d.png\047\nduration %.3f\n", NR,$1/1000}
     END {printf "file \047frame-%03d.png\047\n", NR}' "$dir/timeline.txt" > "$dir/movie.ffconcat"
seconds=$(awk '{ms+=$1} END {print ms/1000}' "$dir/timeline.txt")
ffmpeg -nostdin -y -loglevel error -f concat -i "$dir/movie.ffconcat" \
  -f lavfi -i "color=c=0x72ebc4:s=1728x4:r=24:d=$seconds" \
  -filter_complex "[0:v]fps=24[panes];[panes][1:v]overlay=x='-W+W*t/$seconds':y=H-h:shortest=1,format=yuv420p" \
  -c:v libx264 -crf 15 -movflags +faststart live.mp4
{
  awk '/^Micro [0-9].*host Miser/ {print}
       /\(commit [0-9]+\)/ {
         title=$0; sub(/^[0-9]+  /,"",title); sub(/  \(commit.*/,"",title)
         if (title!=prev) print
         prev=title
       }' "$dir/driver.log"
  for pair in $(awk '$1==2000 || $1==2300 || $1==3800 {printf "%03d ",NR}' "$dir/timeline.txt"); do
    printf '\n'
    sed -E 's/[ │]+$//; /^$/d' "$dir/pair-$pair.txt"
  done
} > demo-output.txt
