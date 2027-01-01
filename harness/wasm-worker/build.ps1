# Build and measure the demo: a Miser image in WebAssembly that answers a page
# from a web worker. Everything is built in one container (Emscripten 4.0.20,
# SBCL as Miser's bootstrap host); nothing is installed on the machine.
#
#   pwsh build.ps1 -Miser <checkout of egao1980/miser> [-SkipMeasure] [-Video]
#
# Needs: Docker, cl-repo, Node 20 or later, a Chromium browser (Edge or Chrome)
# for the measurement, ffmpeg for -Video. The Miser checkout is read only:
# the pinned commit is exported from it, whatever is checked out (`git fetch`
# there if it is missing), and build/libraries/miser-asdf/asdf.lisp is copied
# (Miser's port of ASDF; `sbcl --script tools/libraries.lisp` there makes it).
# Output: work/out/ (the sites, transcripts), demo-output-windows.txt and measurements-windows/,
# and with -Video hello.mp4. demo-output.txt and measurements/ are those of build.sh.
param(
  [Parameter(Mandatory = $true)][string]$Miser,
  [string]$Browser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  [switch]$SkipMeasure,
  [switch]$Video
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$work = Join-Path $here 'work'
$out = Join-Path $work 'out'
$image = 'cl-stack-demos-wasm-worker:1'
$volume = 'cl-stack-demos-wasm-worker-build'
# The commit of egao1980/miser, branch cl-stack, that the demo is built from.
$commit = '68c2d430c2e15cb854f2d1e29b315b1c681229f9'
foreach ($directory in "$work/miser-src", "$work/deps") {
  if (Test-Path $directory) { Remove-Item -Recurse -Force $directory }
}
New-Item -ItemType Directory -Force "$work/miser-src", "$work/deps/systems", "$work/deps/miser-asdf", $out | Out-Null

function Invoke-Checked([string]$what, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}
# Run a script of this demo in the container; CRLF from a Windows checkout is dropped.
function Invoke-InContainer([string]$script, [string[]]$environment = @()) {
  $envArgs = $environment | ForEach-Object { '-e'; $_ }
  Invoke-Checked $script {
    docker run --rm @envArgs -v "${work}/miser-src:/src:ro" -v "${here}:/app:ro" -v "${work}/deps:/deps:ro" `
      -v "${out}:/out" -v "${volume}:/build" $image `
      bash -c "sed 's/\r`$//' $script > /tmp/run.sh && bash /tmp/run.sh"
  }
}

# 1. The toolchain image.
Invoke-Checked 'docker build' { docker build -q -t $image "$here/docker" }

# 2. Miser: the pinned commit, and its port of ASDF.
Invoke-Checked 'git archive' { git -C $Miser archive --format=tar -o "$work/miser-src.tar" $commit }
Invoke-Checked 'tar' { tar -xf "$work/miser-src.tar" -C "$work/miser-src" }
Remove-Item "$work/miser-src.tar"
$asdf = Join-Path $Miser 'build/libraries/miser-asdf/asdf.lisp'
if (-not (Test-Path $asdf)) { throw "no ${asdf}: run 'sbcl --script tools/libraries.lisp' in the Miser checkout first" }
Copy-Item $asdf "$work/deps/miser-asdf/asdf.lisp"

# 3. The Lisp sources of the build, resolved for the browser (cl-repo 0.59.0). `cl-repo bundle
# --target`, which build.sh uses, fails on Windows (cl-repository#672): cl-repo exports them
# here, and docker/bundle-in-container.sh builds the worlds.
Push-Location $here
try { Invoke-Checked 'cl-repo sync' { cl-repo sync --target emscripten/wasm32 --export "$work/deps/systems" } } finally { Pop-Location }

# 4. Build: native Miser and the wasm VMs for Node and for a web worker; the worlds, on the
#    wasm VM; the two sites (page, worker, service worker, VM, worlds).
Invoke-InContainer '/app/docker/build-miser.sh' | Tee-Object "$out/build-miser.txt"
function Invoke-Bundle([string]$system, [string]$name, [string]$directory, [int]$level, [string]$roots, [string]$afterLoad = '') {
  Invoke-InContainer '/app/docker/bundle-in-container.sh' @("SYSTEM=harness-demos-wasm-worker$system", "NAME=$name",
    "BUNDLE=/build/bundle/$directory", "LEVEL=$level", "ROOTS=$roots", "AFTER_LOAD=$afterLoad", 'LOG=/out/bundle-log.txt')
}
$(
  Invoke-Bundle '' 'app' 'app' 1 'wasm-hello:serve'
  foreach ($level in 1, 2, 3) { Invoke-Bundle '/json' 'app-json' "json-$level" $level 'wasm-hello-json:serve' }
  Invoke-Bundle '/eval-libs' 'app-eval-libs' 'eval-libs' 1 'wasm-hello:serve'
) | Tee-Object "$out/bundle.txt"
Invoke-Bundle '/probes' 'probes' 'probes' 3 'json-protocol:encode' 'libs/probes.lisp' | Out-Null
$log = Get-Content "$out/bundle-log.txt"
$first = [array]::FindIndex([string[]]$log, [Predicate[string]] { param($line) $line -like 'OS probes*' })
$last = [array]::IndexOf([string[]]$log, 'end of the probes')
if ($first -lt 0 -or $last -lt $first) { throw 'the probes did not run to their end' }
$log[$first..$last] | Tee-Object "$out/probes.txt"
$traces = @($env:COMPUTERNAME, "$env:USERNAME[^0-9]", 'cl-workspace', 'C:.Users') -join '|'
$site = @('HELLO=/app/hello', 'OUT=/out', 'BUNDLE=/build/bundle/app', "TRACES=$traces")
Invoke-InContainer '/app/hello/build.sh' ($site + 'EXTRA_WORLDS=app-json.mir=/build/bundle/json-3/app-json.mir') | Tee-Object "$out/build-site.txt"
Invoke-InContainer '/app/hello/build.sh' ($site + 'SITE_NAME=site-big' + 'EXTRA_WORLDS=app-eval-libs.mir=/build/bundle/eval-libs/app-eval-libs.mir') | Tee-Object "$out/build-site-big.txt"

# 5. Measure in a headless browser; make the video from the frames of the first run.
$parts = @("Miser $commit, Emscripten 4.0.20, wasm32; built on Windows x64, in Docker", '', '== build: native Miser, the wasm VM under Node, and the VM for a web worker',
  (Get-Content "$out/build-miser.txt"), '', '== the worlds, loaded on the wasm VM', (Get-Content "$out/bundle.txt"), '',
  '== what works on the WebAssembly VM, under Node.js', (Get-Content "$out/probes.txt"),
  '', '== site: sizes, and the Node smoke test of each world', (Get-Content "$out/build-site.txt"),
  '', '== site-big: the world with the ten libraries, ASDF and the compiler', (Get-Content "$out/build-site-big.txt"))
if (-not $SkipMeasure) {
  New-Item -ItemType Directory -Force "$here/measurements-windows" | Out-Null
  foreach ($run in @('site', 'app.mir'), @('site', 'app-json.mir'), @('site-big', 'app-eval-libs.mir')) {
    $tag = $run[1] -replace '\.mir$', ''
    $transcript = node --experimental-websocket "$here/hello/measure.js" "$out/$($run[0])" $out $run[1] $Browser 2>&1
    if ($LASTEXITCODE -ne 0) { $transcript; throw "measure $($run[1]) failed" }
    $parts += '', "== browser: $($run[1]) in a web worker (headless $(Split-Path $Browser -Leaf))", ($transcript | Where-Object { $_ -notmatch '^measurements: ' })
    Copy-Item "$out/measurements-$tag.json" "$here/measurements-windows/$tag.json"
  }
  if ($Video) { Invoke-Checked 'ffmpeg' {
    ffmpeg -y -loglevel error -framerate 8 -i "$out/frames-app/f%04d.png" -vf 'scale=900:-2' `
      -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/hello.mp4"
  } }
}
($parts | ForEach-Object { $_ }) -replace 'http://127\.0\.0\.1:\d+/', 'http://127.0.0.1:<port>/' | Set-Content -Encoding utf8 "$here/demo-output-windows.txt"
"wrote $here/demo-output-windows.txt"
