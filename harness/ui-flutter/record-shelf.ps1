#!/usr/bin/env pwsh
# Records recordings/pictures-and-drag.mp4, the tea shelf of section 12 in the page, or with
# -Film keys recordings/keyboard-drag.mp4, that of section 13, or with -Film approvals
# recordings/approvals.mp4, an approval queue. No window opens. FILM-SHELF (src/shelf.lisp),
# FILM-KEYS (src/keys.lisp) or FILM-APPROVALS (src/approval.lisp) drives a headless browser and
# writes a picture of the page after every step; ffmpeg joins them, ten a second.
#
#   pwsh record-shelf.ps1 -WebBuild PATH-TO/ui-flutter/app/build/web [-Film keys|approvals]
#
# Needs Chrome or Edge, and sbcl, cl-repo.cmd, ffmpeg and ffprobe on PATH.
param(
  [Parameter(Mandatory)][string]$WebBuild,
  [ValidateSet('shelf', 'keys', 'approvals')][string]$Film = 'shelf',
  [string]$Out = (Join-Path $PSScriptRoot "recordings/$(@{ shelf = 'pictures-and-drag'; keys = 'keyboard-drag'; approvals = 'approvals' }[$Film]).mp4")
)
$ErrorActionPreference = 'Stop'
$build = (Resolve-Path $WebBuild).Path.Replace('\', '/')
$work = Join-Path ([IO.Path]::GetTempPath()) "ui-flutter-shelf-$PID"
$frames = (New-Item -ItemType Directory $work).FullName.Replace('\', '/')
$log = "$work.log"
Push-Location $PSScriptRoot
try {
  cl-repo.cmd run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' `
    --eval '(asdf:load-system :harness-demos-ui-flutter)' `
    --eval "(harness-demos-ui-flutter:film-$Film \`"$frames/\`" :web-build \`"$build/\`")" *> $log
  if ($LASTEXITCODE -ne 0) { throw "the film failed, see $log" }
  $null = New-Item -ItemType Directory -Force (Split-Path $Out)
  # The last picture stays for a second.
  ffmpeg -v error -y -framerate 10 -i "$frames/frame-%04d.png" `
    -vf 'scale=trunc(iw/2)*2:trunc(ih/2)*2,tpad=stop_mode=clone:stop_duration=1' `
    -c:v libx264 -pix_fmt yuv420p -movflags +faststart $Out
  if ($LASTEXITCODE -ne 0) { throw 'ffmpeg failed' }
  ffprobe -v error -count_frames -show_entries 'stream=codec_name,pix_fmt,width,height,nb_read_frames:format=duration,size' -of default=nw=1 $Out
  Remove-Item $log
}
finally {
  Pop-Location
  Remove-Item -Recurse $work
}
