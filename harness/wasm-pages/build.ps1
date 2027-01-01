# Build, measure and record two static pages whose Lisp side is a Miser image in
# WebAssembly, in a web worker: a one-line REPL (repl/) and a ui-protocol app whose
# page is a view end of ui-wire (todo/). Everything is built in one container
# (Emscripten 4.0.20, SBCL as Miser's bootstrap host); nothing is installed.
#
#   pwsh build.ps1 -Miser <checkout of egao1980/miser> [-UiWire <checkout>] [-SkipBuild] [-SkipMeasure] [-Video] [-Publish <dir>]
#
# Needs: Docker, cl-repo, Node 20 or later, a Chromium browser (Edge or Chrome)
# for the measurement, ffmpeg for -Video. The Miser checkout is read only:
# the pinned commit is exported, and build/libraries/miser-asdf/asdf.lisp is copied
# (Miser's port of ASDF; `sbcl --script tools/libraries.lisp` there makes it).
# -UiWire builds with the sources of a ui-wire checkout in place of the published
# package. -Publish copies the two built sites to <dir>/wasm-repl and <dir>/wasm-todo
# (the static/ directory of a blog, say). -SkipBuild measures what work/out has.
# Output: work/out/ (the sites, transcripts), demo-output-windows.txt and measurements-windows/,
# and with -Video repl.mp4 and todo.mp4. demo-output.txt and measurements/ are those of build.sh.
param(
  [Parameter(Mandatory = $true)][string]$Miser,
  [string]$Commit = '68c2d430c2e15cb854f2d1e29b315b1c681229f9',
  [string]$UiWire,
  [string]$Browser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  [string]$Publish,
  [switch]$SkipBuild,
  [switch]$SkipMeasure,
  [switch]$Video
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$work = Join-Path $here 'work'
$out = Join-Path $work 'out'
$toolchain = Join-Path $here '../wasm-worker/docker'
$image = 'cl-stack-demos-wasm-worker:1'
$volume = 'cl-stack-demos-wasm-pages-build'
if (-not $SkipBuild) { Remove-Item "$work/deps/systems", "$work/miser-src" -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Force "$work/miser-src", "$work/deps/systems", "$work/deps/miser-asdf", $out | Out-Null

function Invoke-Checked([string]$what, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}
# Run a script of this demo in the container; CRLF from a Windows checkout is dropped.
function Invoke-InContainer([string]$script, [string[]]$environment = @()) {
  $envArgs = $environment | ForEach-Object { '-e'; $_ }
  Invoke-Checked $script {
    docker run --rm @envArgs -v "${work}/miser-src:/src:ro" -v "${toolchain}:/toolchain:ro" -v "${here}:/app:ro" `
      -v "${work}/deps:/deps:ro" -v "${out}:/out" -v "${volume}:/build" $image `
      bash -c "sed 's/\r`$//' $script > /tmp/run.sh && bash /tmp/run.sh"
  }
}

if (-not $SkipBuild) {
# 1. The toolchain image.
Invoke-Checked 'docker build' { docker build -q -t $image $toolchain }

# 2. Miser at the pinned commit, and its port of ASDF.
Invoke-Checked 'git archive' { git -C $Miser archive --format=tar -o "$work/miser-src.tar" $Commit }
Invoke-Checked 'tar' { tar -xf "$work/miser-src.tar" -C "$work/miser-src" }
Remove-Item "$work/miser-src.tar"
$asdf = Join-Path $Miser 'build/libraries/miser-asdf/asdf.lisp'
if (-not (Test-Path $asdf)) { throw "no ${asdf}: run 'sbcl --script tools/libraries.lisp' in the Miser checkout first" }
Copy-Item $asdf "$work/deps/miser-asdf/asdf.lisp"

# 3. The Lisp sources of the build, resolved for the browser (cl-repo 0.59.0). `cl-repo bundle
# --target`, which build.sh uses, fails on Windows (cl-repository#672): cl-repo exports them
# here, and ../wasm-worker/docker/bundle-in-container.sh builds the worlds.
Push-Location $here
try { Invoke-Checked 'cl-repo sync' { cl-repo sync --target emscripten/wasm32 --export "$work/deps/systems" } } finally { Pop-Location }
}
$versions = @{}
foreach ($name in 'ui-protocol', 'ui-wire') {
  $versions[$name] = [regex]::Match((Get-Content "$work/deps/systems/$name/$name.asd" -Raw), ':version "([^"]+)"').Groups[1].Value
}
if ($UiWire -and -not $SkipBuild) {
  Remove-Item "$work/deps/systems/ui-wire" -Recurse -Force
  New-Item -ItemType Directory "$work/deps/systems/ui-wire" | Out-Null
  Invoke-Checked 'git archive ui-wire' { git -C $UiWire archive --format=tar -o "$work/ui-wire.tar" HEAD }
  Invoke-Checked 'tar' { tar -xf "$work/ui-wire.tar" -C "$work/deps/systems/ui-wire" }
  Remove-Item "$work/ui-wire.tar"
  $versions['ui-wire'] = 'checkout ' + (git -C $UiWire rev-parse --short HEAD).Trim()
}
if (-not (Test-Path "$work/deps/systems/ui-wire/js/wire-view.js")) { throw 'this ui-wire has no js/wire-view.js: 0.16.0 or later is needed' }

# 4. Build: native Miser and the wasm VMs; the two worlds; the two sites. The build fails when
# a site or a world names this machine.
if (-not $SkipBuild) {
  Invoke-InContainer '/toolchain/build-miser.sh' | Tee-Object "$out/build-miser.txt"
  $(
    Invoke-InContainer '/toolchain/bundle-in-container.sh' @('SYSTEM=harness-demos-wasm-pages/repl', 'NAME=repl', 'LEVEL=1',
      'BUNDLE=/build/bundle/repl', 'ROOTS=wasm-hello:serve')
    Invoke-InContainer '/toolchain/bundle-in-container.sh' @('SYSTEM=harness-demos-wasm-pages/todo', 'NAME=todo',
      'BUNDLE=/build/bundle/todo', 'ROOTS=wasm-todo:serve', 'AFTER_LOAD=todo/js-files.lisp')
  ) | Tee-Object "$out/bundle.txt"
  $traces = @($env:COMPUTERNAME, "$env:USERNAME[^0-9]", 'cl-workspace', 'C:.Users') -join '|'
  Invoke-InContainer '/app/tools/build-site.sh' @('PROJECT=/app', 'REPL=/build/bundle/repl', 'TODO=/build/bundle/todo', 'OUT=/out',
    "TRACES=$traces") | Tee-Object "$out/build-site.txt"
}

# 5. Measure in a headless browser; make the videos from the frames.
$parts = @("Miser $Commit, Emscripten 4.0.20, wasm32; built on Windows x64, in Docker; ui-protocol $($versions['ui-protocol']), ui-wire $($versions['ui-wire'])", '',
  '== build: native Miser and the stock wasm VM under Node', (Get-Content "$out/build-miser.txt"), '',
  '== the two worlds, loaded on the wasm VM', (Get-Content "$out/bundle.txt"), '',
  '== the two sites, and the Node smoke test of each', (Get-Content "$out/build-site.txt"))
if (-not $SkipMeasure) {
  New-Item -ItemType Directory -Force "$here/measurements-windows" | Out-Null
  foreach ($app in 'repl', 'todo') {
    $transcript = node --experimental-websocket "$here/tools/measure.js" $app "$out/site" $out --browser $Browser 2>&1
    if ($LASTEXITCODE -ne 0) { $transcript; throw "measure $app failed" }
    $parts += '', "== browser: the $app page (headless $(Split-Path $Browser -Leaf))", ($transcript | Where-Object { $_ -notmatch '^measurements: ' })
    Copy-Item "$out/measurements-$app.json" "$here/measurements-windows/$app.json"
    if ($Video) { Invoke-Checked 'ffmpeg' {
      ffmpeg -y -loglevel error -framerate 8 -i "$out/frames-$app/f%04d.png" -vf 'scale=900:-2' `
        -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/$app.mp4"
    } }
  }
}
($parts | ForEach-Object { $_ }) -replace 'http://127\.0\.0\.1:\d+/', 'http://127.0.0.1:<port>/' | Set-Content -Encoding utf8 "$here/demo-output-windows.txt"
"wrote $here/demo-output-windows.txt"

# 6. The copies for a static host.
if ($Publish) {
  foreach ($app in 'repl', 'todo') {
    $target = Join-Path $Publish "wasm-$app"
    Remove-Item $target -Recurse -Force -ErrorAction SilentlyContinue
    Copy-Item "$out/site/$app" $target -Recurse
    "copied $app to $target"
  }
}
