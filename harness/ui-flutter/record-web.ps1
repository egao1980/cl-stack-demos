#!/usr/bin/env pwsh
# Records recordings/web-shell.mp4: the web shell of ui-flutter in a browser window, its
# page on two gallery runs, the counter on -Port and the form on the next port.
#
#   pwsh record-web.ps1 -WebBuild PATH-TO/ui-flutter/app/build/web [-Port 7472]
#
# Needs Chrome or Edge, and cl-repo.cmd, ffmpeg and ffprobe on PATH. Only the browser's
# window is captured, found by its title. FILM-WEB-SHELL of the demo (src/film.lisp)
# serves the page, opens the window with a temporary profile, clicks and types in it,
# and closes it.
param(
  [Parameter(Mandatory)][string]$WebBuild,
  [int]$Port = 7472,
  [string]$Out = (Join-Path $PSScriptRoot 'recordings/web-shell.mp4')
)
$ErrorActionPreference = 'Stop'
$title = 'ui-flutter web shell (film)'
$logs = Join-Path ([IO.Path]::GetTempPath()) "ui-flutter-web-recording-$PID"
$null = New-Item -ItemType Directory -Force $logs, (Split-Path $Out)
# The film runs while this file is there.
$go = Join-Path $PSScriptRoot 'FILM-GO'
$log = Join-Path $logs 'film.log'
$build = (Resolve-Path $WebBuild).Path.Replace('\', '/')

function Wait-Film([string]$Text, [int]$Seconds) {
  $clock = [Diagnostics.Stopwatch]::StartNew()
  while (-not ((Test-Path $log) -and (Select-String -LiteralPath $log -SimpleMatch "FILM: $Text" -Quiet))) {
    if ($lisp.HasExited) { throw "$Text`: the Lisp ended first, see $logs" }
    if ($clock.Elapsed.TotalSeconds -gt $Seconds) { throw "$Text`: not after $Seconds s, see $logs" }
    Start-Sleep -Milliseconds 200
  }
  Write-Host ('{0:HH:mm:ss} {1}' -f (Get-Date), $Text)
}

if (Get-NetTCPConnection -State Listen -LocalPort $Port, ($Port + 1) -ErrorAction Ignore) { throw "port $Port or the next one is in use" }
if (Get-Process | Where-Object MainWindowTitle -eq $title) { throw "a window named $title is open already" }
Remove-Item $go -ErrorAction Ignore
$ffmpeg = $lisp = $null
try {
  $lisp = Start-Process 'cl-repo.cmd' ('run -- sbcl --non-interactive --no-userinit --eval "(require :asdf)" ' +
    '--eval "(asdf:load-system :harness-demos-ui-flutter)" ' +
    "--eval `"(harness-demos-ui-flutter:film-web-shell :port $Port :web-build \`"$build/\`")`"") `
    -WorkingDirectory $PSScriptRoot -PassThru -WindowStyle Hidden `
    -RedirectStandardOutput $log -RedirectStandardError (Join-Path $logs 'film.err')
  $null = $lisp.Handle
  Wait-Film 'ready' 400
  for ($i = 0; -not (Get-Process | Where-Object MainWindowTitle -eq $title); $i++) {
    if ($i -gt 100) { throw "no window named $title" }
    Start-Sleep -Milliseconds 100
  }

  $info = [Diagnostics.ProcessStartInfo]::new('ffmpeg')
  foreach ($a in '-hide_banner', '-y', '-f', 'gdigrab', '-framerate', '15', '-draw_mouse', '0', '-i', "title=$title",
    '-t', '60', '-vf', "scale='min(1280,iw)':-2", '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', $Out) {
    $info.ArgumentList.Add($a)
  }
  $info.RedirectStandardInput = $true
  $ffmpeg = [Diagnostics.Process]::Start($info)
  Start-Sleep -Seconds 1
  $null = New-Item -ItemType File $go

  Wait-Film 'done' 100
  # "q" ends the film properly; killing ffmpeg would leave a broken file.
  $ffmpeg.StandardInput.Write('q'); $ffmpeg.StandardInput.Flush()
  if (-not $ffmpeg.WaitForExit(20000)) { throw 'ffmpeg does not stop' }
  if ($ffmpeg.ExitCode -ne 0) { throw 'ffmpeg failed' }
  Remove-Item $go
  if (-not $lisp.WaitForExit(60000)) { throw 'the Lisp does not end' }
  if ($lisp.ExitCode -ne 0) { throw "the film failed, see $logs" }
  & ffprobe -v error -count_frames -show_entries 'stream=codec_name,pix_fmt,width,height,nb_read_frames:format=duration,size' -of default=nw=1 $Out
}
finally {
  if ($ffmpeg -and -not $ffmpeg.HasExited) { $ffmpeg.Kill() }
  Remove-Item $go -ErrorAction Ignore
  # Only after a failure is something left: the started process with what it started,
  # and nothing else. The tree is read first: Lisp and browser are a few launchers down.
  if ($lisp -and -not $lisp.HasExited) {
    $all = Get-CimInstance Win32_Process
    $ids = [Collections.Generic.List[int]]@($lisp.Id)
    for ($i = 0; $i -lt $ids.Count; $i++) {
      foreach ($q in $all) { if ($q.ParentProcessId -eq $ids[$i] -and $q.ProcessId -notin $ids) { $ids.Add($q.ProcessId) } }
    }
    Stop-Process -Id $ids -Force -ErrorAction Ignore
  }
  Write-Host "logs: $logs"
}
