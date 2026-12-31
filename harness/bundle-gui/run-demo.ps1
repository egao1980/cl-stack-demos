# Bundles app/ as a Windows GUI program, runs it from another directory and
# prints what happened (demo-output.txt is one run). It also makes greeter.mp4
# from the pictures the program takes of its own window; that needs ffmpeg.
#
#   pwsh run-demo.ps1 > demo-output.txt
#
# CL_REPO names another cl-repo than the one on PATH.
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$app = Join-Path $here 'app'
$work = Join-Path ([IO.Path]::GetTempPath()) "bundle-gui-$PID"
$elsewhere = Join-Path $work 'elsewhere'
$film = Join-Path $work 'film'
$log = Join-Path $env:LOCALAPPDATA 'greeter\greeter.log'
$clRepo = if ($env:CL_REPO) { $env:CL_REPO } else { 'cl-repo' }
$script:failures = 0

function Show($text) {
    # No path of this machine in the captured output.
    $text = "$text".Replace($elsewhere, '<elsewhere>').Replace($work, '<work>').Replace($here, '<demo>')
    $text.Replace($env:LOCALAPPDATA, '%LOCALAPPDATA%').Replace($HOME, '~')
}
function Test-Demo($ok, $what) {
    if (-not $ok) { $script:failures++ }
    '  {0} {1}' -f $(if ($ok) { 'ok  ' } else { 'FAIL' }), $what
}
function Get-Subsystem($file) {
    # The PE header: its offset is at 0x3c, the subsystem 24 + 68 bytes into it.
    $bytes = [IO.File]::ReadAllBytes($file)
    [BitConverter]::ToUInt16($bytes, [BitConverter]::ToInt32($bytes, 0x3c) + 92)
}
function Start-Greeter([string[]]$More = @()) {
    # Start-Process asks the shell to start it, as a double click does: the
    # program gets no console and no standard handles.
    Remove-Item $log -ErrorAction Ignore
    $arguments = @{ FilePath = (Join-Path $elsewhere 'greeter.exe'); WorkingDirectory = $work; PassThru = $true
                    ArgumentList = @('--film', "`"$film`"") + $More }
    $process = Start-Process @arguments
    $helpers = @()
    while (-not $process.WaitForExit(500)) {
        $helpers += Get-CimInstance Win32_Process -Filter "ParentProcessId=$($process.Id)" |
            ForEach-Object ExecutablePath
    }
    [pscustomobject]@{ ExitCode = $process.ExitCode; Children = @($helpers | Sort-Object -Unique) }
}

New-Item -ItemType Directory -Force $film | Out-Null
try {
    '=== 1. cl-repo bundle, with :bundle (:gui t :log-file "greeter.log") in the .asd'
    Push-Location $app
    try { $output = & $clRepo bundle 2>&1 | ForEach-Object { "$_" } } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { $output | Select-Object -Last 30; throw "cl-repo bundle: exit $LASTEXITCODE" }
    $output | Where-Object { $_ -match '^; cl-repo: (bundling|\d|helper|data|libraries|licence)|^;   |^Bundled' } |
        ForEach-Object { '  ' + (Show $_) }
    $dist = $output[-1]
    "  the last line is the bundle's directory: $(Show $dist)"
    ''
    '=== 2. bundle.sexp'
    Get-Content (Join-Path $dist 'bundle.sexp') | ForEach-Object { "  $_" }
    ''
    '=== 3. The files, copied elsewhere'
    Copy-Item -Recurse $dist $elsewhere
    Get-ChildItem $elsewhere -Recurse -File |
        ForEach-Object { '  {0,12:N0}  {1}' -f $_.Length, [IO.Path]::GetRelativePath($elsewhere, $_.FullName) }
    Test-Demo ((Get-Subsystem (Join-Path $elsewhere 'greeter.exe')) -eq 2) 'greeter.exe is for the GUI subsystem (2)'
    ''
    '=== 4. Started as a double click starts it'
    $run = Start-Greeter
    '  its log, %LOCALAPPDATA%\greeter\greeter.log:'
    Get-Content $log | Where-Object { $_ -notmatch ' INFO ' } | ForEach-Object { '    ' + (Show $_) }
    Test-Demo ($run.ExitCode -eq 0) "exit code $($run.ExitCode)"
    $frames = @(Get-ChildItem $film -Filter 'frame-*.png' | Sort-Object Name)
    Test-Demo ($frames.Count -eq 5) "$($frames.Count) pictures of the window"
    if (Get-Command ffmpeg -ErrorAction Ignore) {
        $video = Join-Path $here 'greeter.mp4'
        ffmpeg -loglevel error -y -framerate 1 -i (Join-Path $film 'frame-%d.png') `
            -vf 'scale=trunc(iw/2)*2:trunc(ih/2)*2,tpad=stop_mode=clone:stop_duration=2,fps=25' -c:v libx264 -crf 26 -pix_fmt yuv420p `
            -movflags +faststart $video
        Test-Demo ($LASTEXITCODE -eq 0) 'greeter.mp4 written'
    }
    ''
    '=== 5. With --helper: the window belongs to the bundled helper program'
    $run = Start-Greeter '--helper'
    Get-Content $log | Where-Object { $_ -notmatch ' INFO ' } | ForEach-Object { '    ' + (Show $_) }
    Test-Demo ($run.ExitCode -eq 0) "exit code $($run.ExitCode)"
    Test-Demo ($run.Children -contains (Join-Path $elsewhere 'cl-stack-webview-helper.exe')) 'it ran the helper program of the bundle'
    ''
    '=== 6. With --helper, and the helper program is missing'
    Remove-Item (Join-Path $elsewhere 'cl-stack-webview-helper.exe')
    $run = Start-Greeter '--helper'
    Get-Content $log | Where-Object { $_ -notmatch ' INFO ' } | ForEach-Object { '    ' + (Show $_) }
    Test-Demo ($run.ExitCode -eq 0) 'the restart use-value :in-process shows the window all the same'
    ''
    if ($script:failures) { "$script:failures checks failed"; exit 1 } else { 'All checks passed.' }
} finally {
    Remove-Item -Recurse -Force $work -ErrorAction Ignore
}
