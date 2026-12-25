#!/usr/bin/env pwsh
# Records recordings/desktop-shell.mp4: the Windows shell of ui-flutter on two
# gallery runs, the second in the first one's place on the same port.
#
#   pwsh record.ps1 -Shell PATH-TO/ui-flutter/app [-Port 7471]
#
# Needs flutter, cl-repo.cmd and ffmpeg on PATH. Only the shell's window is
# captured. The gestures are those of the shell's own
# integration_test/demo_recording_test.dart, which prints where to act.
param(
  [Parameter(Mandatory)][string]$Shell,
  [int]$Port = 7471,
  [string]$Out = (Join-Path $PSScriptRoot 'recordings/desktop-shell.mp4')
)
$ErrorActionPreference = 'Stop'
$title = 'ui_flutter_shell'
$logs = Join-Path ([IO.Path]::GetTempPath()) "ui-flutter-recording-$PID"
$null = New-Item -ItemType Directory -Force $logs, (Split-Path $Out)
# The form's process loads at once and serves when this file appears. The
# forms given to cl-repo.cmd hold no strings, so the name is a keyword's.
$go = Join-Path $PSScriptRoot 'FORM-GO'
$started = @()

function Get-Listener { (Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction Ignore).OwningProcess | Select-Object -First 1 }

function Wait-Until([string]$What, [int]$Seconds, [scriptblock]$Test, $Process) {
  $clock = [Diagnostics.Stopwatch]::StartNew()
  while (-not (& $Test)) {
    if ($Process -and $Process.HasExited) { throw "$What`: the process ended first, see $logs" }
    if ($clock.Elapsed.TotalSeconds -gt $Seconds) { throw "$What`: not after $Seconds s, see $logs" }
    Start-Sleep -Milliseconds 200
  }
  Write-Host ('{0:HH:mm:ss} {1}' -f (Get-Date), $What)
}

function Test-Log([string]$Name, [string]$Text) {
  $f = Join-Path $logs $Name
  (Test-Path $f) -and (Select-String -LiteralPath $f -SimpleMatch $Text -Quiet)
}

function Start-Logged([string]$Name, [string]$File, [string]$Arguments, [string]$Dir) {
  $p = Start-Process $File $Arguments -WorkingDirectory $Dir -PassThru -WindowStyle Hidden `
    -RedirectStandardOutput (Join-Path $logs "$Name.log") -RedirectStandardError (Join-Path $logs "$Name.err")
  $null = $p.Handle
  $p
}

function Start-Lisp([string]$Name, [string]$Forms) {
  Start-Logged $Name 'cl-repo.cmd' ('run -- sbcl --non-interactive --no-userinit --eval "(require :asdf)" ' +
    '--eval "(asdf:load-system :harness-demos-ui-flutter)" ' + $Forms) $PSScriptRoot
}

if (Get-Listener) { throw "port $Port is in use" }
if (Get-Process | Where-Object MainWindowTitle -eq $title) { throw "a window named $title is open already" }
Remove-Item $go -ErrorAction Ignore
$ffmpeg = $null
try {
  $counter = Start-Lisp 'counter' "--eval `"(harness-demos-ui-flutter:serve-gallery :counter :port $Port)`""
  $started += $counter
  Wait-Until 'the counter is served' 400 { Get-Listener } $counter
  $form = Start-Lisp 'form' ('--eval "(progn (print :form-loaded) (finish-output))" ' +
    '--eval "(loop until (probe-file (string :form-go)) do (sleep 1/10))" ' +
    "--eval `"(harness-demos-ui-flutter:serve-gallery :form :port $Port)`"")
  $started += $form
  Wait-Until 'the form is loaded' 400 { Test-Log 'form.log' 'FORM-LOADED' } $form

  $test = Start-Logged 'flutter' 'flutter.bat' ("test integration_test/demo_recording_test.dart -d windows " +
    "--dart-define UI_WIRE_DEMO_URL=ws://127.0.0.1:$Port/ws") (Resolve-Path $Shell).Path
  $started += $test
  Wait-Until 'the shell is ready' 400 { Test-Log 'flutter.log' 'DEMO: ready' } $test

  $info = [Diagnostics.ProcessStartInfo]::new('ffmpeg')
  foreach ($a in '-hide_banner', '-y', '-f', 'gdigrab', '-framerate', '15', '-draw_mouse', '0', '-i', "title=$title",
    '-t', '60', '-vf', "scale='min(1280,iw)':-2", '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-movflags', '+faststart', $Out) {
    $info.ArgumentList.Add($a)
  }
  $info.RedirectStandardInput = $true
  $ffmpeg = [Diagnostics.Process]::Start($info)

  Wait-Until 'the counter is done' 60 { Test-Log 'flutter.log' 'DEMO: replace the run' } $test
  Stop-Process -Id (Get-Listener) -Force
  Wait-Until 'the counter has stopped' 20 { -not (Get-Listener) }
  $null = New-Item -ItemType File $go
  Wait-Until 'the form is served' 20 { Get-Listener } $form
  Wait-Until 'the form is saved' 90 { Test-Log 'flutter.log' 'DEMO: done' } $test
  # "q" ends the film properly; killing ffmpeg would leave a broken file.
  $ffmpeg.StandardInput.Write('q'); $ffmpeg.StandardInput.Flush()
  if (-not $ffmpeg.WaitForExit(20000)) { throw 'ffmpeg does not stop' }
  if (-not $test.WaitForExit(60000)) { throw 'the test does not end' }
  Get-Content (Join-Path $logs 'flutter.log') -Tail 3
  if ($test.ExitCode -ne 0) { throw "the test failed, see $logs" }
  & ffprobe -v error -count_frames -show_entries 'stream=codec_name,width,height,nb_read_frames:format=duration,size' -of default=nw=1 $Out
}
finally {
  if ($ffmpeg -and -not $ffmpeg.HasExited) { $ffmpeg.Kill() }
  # Each started process with what it started, and nothing else. The tree is
  # read first: the Lisp is a few launchers down.
  $all = Get-CimInstance Win32_Process
  $ids = [Collections.Generic.List[int]]@($started | Where-Object { -not $_.HasExited } | ForEach-Object Id)
  for ($i = 0; $i -lt $ids.Count; $i++) {
    foreach ($q in $all) { if ($q.ParentProcessId -eq $ids[$i] -and $q.ProcessId -notin $ids) { $ids.Add($q.ProcessId) } }
  }
  if ($ids.Count) { Stop-Process -Id $ids -Force -ErrorAction Ignore }
  Remove-Item $go -ErrorAction Ignore
  Write-Host "logs: $logs"
}
