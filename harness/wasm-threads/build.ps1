# Build and measure the threads study (cl-stack#1499): Miser's fibers and threads
# on WebAssembly under Node, and two Miser images in two web workers that call
# each other. Everything is built in one container (Emscripten 4.0.20, SBCL as
# Miser's bootstrap host); nothing is installed on the machine.
#
#   pwsh build.ps1 -Miser <checkout of egao1980/miser> [-Commit <rev>] [-SkipMeasure]
#
# Needs: Docker, Node 22 or later, a Chromium browser (Edge or Chrome) for the
# measurement. The Miser checkout is read only: the commit is exported.
# Output: work/out/ (the site, transcripts), and the committed demo-output.txt
# and measurements.json.
param(
  [Parameter(Mandatory = $true)][string]$Miser,
  [string]$Commit = 'b4d2ae8',
  [string]$Browser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  [switch]$SkipMeasure
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$work = Join-Path $here 'work'
$out = Join-Path $work 'out'
$image = 'cl-stack-demos-wasm-threads:1'
$volume = 'cl-stack-demos-wasm-threads-build'
New-Item -ItemType Directory -Force "$work/miser-src", $out | Out-Null

function Invoke-Checked([string]$what, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}
# Run a script of this demo in the container; CRLF from a Windows checkout is dropped.
function Invoke-InContainer([string]$script) {
  Invoke-Checked $script {
    docker run --rm -v "${work}/miser-src:/src:ro" -v "${here}/docker:/scripts:ro" `
      -v "${here}/two:/two:ro" -v "${here}/probes:/probes:ro" -v "${out}:/out" -v "${volume}:/build" $image `
      bash -c "sed 's/\r`$//' $script > /tmp/run.sh && bash /tmp/run.sh"
  }
}

Invoke-Checked 'docker build' { docker build -q -t $image "$here/docker" }
$rev = (git -C $Miser rev-parse $Commit).Trim()
Invoke-Checked 'git archive' { git -C $Miser archive --format=tar -o "$work/miser-src.tar" $rev }
Invoke-Checked 'tar' { tar -xf "$work/miser-src.tar" -C "$work/miser-src" }
Remove-Item "$work/miser-src.tar"

Invoke-InContainer '/scripts/build-miser.sh' 2>&1 | Tee-Object "$out/build-miser.txt"
Invoke-InContainer '/two/build.sh' 2>&1 | Tee-Object "$out/build-site.txt"

$parts = @("Miser $rev, Emscripten 4.0.20, wasm32", '', '== build: native Miser, the stock wasm VM and the wasm VM with pthreads',
  (Get-Content "$out/build-miser.txt"), '', (Get-Content "$out/build-site.txt"))
if (-not $SkipMeasure) {
  $transcript = node --experimental-websocket "$here/two/measure.js" "$out/site" $out $Browser 2>&1
  if ($LASTEXITCODE -ne 0) { $transcript; throw 'measure failed' }
  $parts += '', "== browser: two images in two web workers (headless $(Split-Path $Browser -Leaf))", $transcript
  Copy-Item "$out/measurements.json" "$here/measurements.json"
}
($parts | ForEach-Object { $_ }) -replace 'http://127\.0\.0\.1:\d+/', 'http://127.0.0.1:<port>/' | Set-Content -Encoding utf8 "$here/demo-output.txt"
"wrote $here/demo-output.txt"
