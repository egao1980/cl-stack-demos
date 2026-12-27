# Make recordings/macos-shell.mp4 and recordings/linux-shell.mp4 from the raw
# films of a run of ui-flutter's workflow desktop.yml; with -Film drag, from a run
# that was started with film=drag, macos-drag.mp4 and linux-drag.mp4.
#   pwsh record-ci.ps1 -Run 51885483761
# Needs gh, ffmpeg and ffprobe on PATH.
param([Parameter(Mandatory)][string]$Run,
      [ValidateSet('shell', 'drag')][string]$Film = 'shell',
      [string]$Repo = 'egao1980/ui-flutter',
      [string]$Out = (Join-Path $PSScriptRoot 'recordings'))
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$x264 = '-an', '-r', '20', '-c:v', 'libx264', '-crf', '23', '-preset', 'slow', '-movflags', '+faststart'
$tmp = Join-Path ([IO.Path]::GetTempPath()) "ui-flutter-film-$PID"
New-Item -ItemType Directory $tmp | Out-Null
try {
  gh run download $Run -R $Repo -n film-linux -D "$tmp/linux"
  gh run download $Run -R $Repo -n film-macos -D "$tmp/macos"

  # Linux: gzipped XWD frames, and the time each was taken.
  New-Item -ItemType Directory "$tmp/xwd" | Out-Null
  foreach ($f in Get-ChildItem "$tmp/linux/frames" -Filter *.gz) {
    $in = [IO.Compression.GZipStream]::new([IO.File]::OpenRead($f.FullName), [IO.Compression.CompressionMode]::Decompress)
    $to = [IO.File]::Create("$tmp/xwd/$($f.BaseName)")
    $in.CopyTo($to); $to.Dispose(); $in.Dispose()
  }
  $inv = [Globalization.CultureInfo]::InvariantCulture
  $times = @(Get-Content "$tmp/linux/times.txt" | ForEach-Object { [double]::Parse($_, $inv) })
  $rate = (($times.Count - 1) / ($times[-1] - $times[0])).ToString('0.###', $inv)
  ffmpeg -v error -y -framerate $rate -i "$tmp/xwd/%05d.xwd" -vf format=yuv420p @x264 "$Out/linux-$Film.mp4"

  # macOS: the whole screen of the runner, 1024x768; the shell's window, until the test ended.
  $mark = { param($n) [double](Get-Content "$tmp/macos/$n") }
  $length = ((& $mark done) - (& $mark started) - 0.5).ToString($inv)
  ffmpeg -v error -y -i "$tmp/macos/screen.mov" -t $length -vf 'crop=804:636:110:52,format=yuv420p' @x264 "$Out/macos-$Film.mp4"

  foreach ($n in 'linux', 'macos') {
    "$n-$Film.mp4"
    ffprobe -v error -show_entries stream=codec_name,width,height,duration -show_entries format=size -of default=nw=1 "$Out/$n-$Film.mp4"
  }
} finally { Remove-Item -Recurse -Force $tmp }
