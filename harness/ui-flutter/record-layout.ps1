#!/usr/bin/env pwsh
# Records recordings/constrained-resize.mp4, section 14 in the page: the same program on two
# runs, while the browser windows of both get narrower and wider. The run on the left lays out
# the constrained container, the one on the right does not. No window opens. FILM-LAYOUT
# (src/layout.lisp) drives two headless browsers and writes a picture of each after every
# step; ffmpeg joins them, ten a second.
#
#   pwsh record-layout.ps1 -WebBuild PATH-TO/ui-flutter/app/build/web
#
# Needs Chrome or Edge, and sbcl, cl-repo.cmd, ffmpeg and ffprobe on PATH.
param(
  [Parameter(Mandatory)][string]$WebBuild,
  [string]$Out = (Join-Path $PSScriptRoot 'recordings/constrained-resize.mp4')
)
$ErrorActionPreference = 'Stop'
$build = (Resolve-Path $WebBuild).Path.Replace('\', '/')
$work = Join-Path ([IO.Path]::GetTempPath()) "ui-flutter-layout-$PID"
$frames = (New-Item -ItemType Directory $work).FullName.Replace('\', '/')
$log = "$work.log"
Push-Location $PSScriptRoot
try {
  cl-repo.cmd run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' `
    --eval '(asdf:load-system :harness-demos-ui-flutter)' `
    --eval "(harness-demos-ui-flutter:film-layout \`"$frames/\`" :web-build \`"$build/\`")" *> $log
  if ($LASTEXITCODE -ne 0) { throw "the film failed, see $log" }
  $null = New-Item -ItemType Directory -Force (Split-Path $Out)
  # Every picture is as wide as its window was: grey stands for what is beside the window.
  foreach ($side in 'left', 'right') {
    ffmpeg -v error -y -framerate 10 -i "$frames/$side-%04d.png" `
      -vf 'pad=700:440:0:0:color=0x9a9aa2' -start_number 1 "$frames/even-$side-%04d.png"
    if ($LASTEXITCODE -ne 0) { throw 'ffmpeg failed' }
  }
  ffmpeg -v error -y -framerate 10 -i "$frames/even-left-%04d.png" -framerate 10 -i "$frames/even-right-%04d.png" `
    -filter_complex '[0]pad=708:440:0:0:color=black[l];[l][1]hstack,tpad=stop_mode=clone:stop_duration=1' `
    -c:v libx264 -pix_fmt yuv420p -movflags +faststart $Out
  if ($LASTEXITCODE -ne 0) { throw 'ffmpeg failed' }
  ffprobe -v error -count_frames -show_entries 'stream=codec_name,pix_fmt,width,height,nb_read_frames:format=duration,size' -of default=nw=1 $Out
  Remove-Item $log
}
finally {
  Pop-Location
  Remove-Item -Recurse $work
}
