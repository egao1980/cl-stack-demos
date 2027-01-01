# Build the application for the browser, test it under Node.js and in a headless
# browser, and make the video. The toolchain (Emscripten 4.0.20, SBCL as Miser's
# bootstrap host) is the container image of ../wasm-worker; nothing is installed.
#
#   pwsh build.ps1 -Miser <checkout of egao1980/miser> [-SkipBrowser] [-Video]
#
# Needs: Docker, cl-repo, Node 20 or later, a Chromium browser (Edge or Chrome),
# and ffmpeg for -Video.
# The Miser checkout is read only: the pinned commit is exported from it, whatever is
# checked out (`git fetch` there if it is missing), and
# build/libraries/miser-asdf/asdf.lisp is copied (`sbcl --script tools/libraries.lisp`
# there makes it).
# Output: work/out/site, browser-output-windows.txt and measurements-windows.json, and with -Video
# web-worker-app.mp4. browser-output.txt and measurements.json are those of build.sh.
param(
  [Parameter(Mandatory = $true)][string]$Miser,
  [string]$Browser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  [switch]$SkipBrowser,
  [switch]$Video
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$here = $PSScriptRoot
$work = Join-Path $here 'work'
$out = Join-Path $work 'out'
$toolchain = Join-Path $here '../wasm-worker/docker'
$image = 'cl-stack-demos-wasm-worker:1'
$volume = 'cl-stack-demos-web-worker-app-build'
# The commit of egao1980/miser, branch cl-stack, that the demo is built from.
$commit = '68c2d430c2e15cb854f2d1e29b315b1c681229f9'

function Invoke-Checked([string]$what, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}
# Run a script in the container; CRLF from a Windows checkout is dropped.
function Invoke-InContainer([string]$script, [string[]]$environment = @()) {
  $envArgs = $environment | ForEach-Object { '-e'; $_ }
  Invoke-Checked $script {
    docker run --rm @envArgs -v "${work}/miser-src:/src:ro" -v "${toolchain}:/toolchain:ro" -v "${here}:/app:ro" `
      -v "${work}/deps:/deps:ro" -v "${out}:/out" -v "${volume}:/build" $image `
      bash -c "sed 's/\r`$//' $script > /tmp/run.sh && bash /tmp/run.sh"
  }
}

foreach ($directory in "$work/miser-src", "$work/deps") {
  if (Test-Path $directory) { Remove-Item -Recurse -Force $directory }
}
New-Item -ItemType Directory -Force "$work/miser-src", "$work/deps/systems", "$work/deps/miser-asdf", $out | Out-Null

# 1. The toolchain image, and Miser: the pinned commit and its port of ASDF.
Invoke-Checked 'docker build' { docker build -q -t $image $toolchain | Out-Null }
Invoke-Checked 'git archive' { git -C $Miser archive --format=tar -o "$work/miser-src.tar" $commit }
Invoke-Checked 'tar' { tar -xf "$work/miser-src.tar" -C "$work/miser-src" }
Remove-Item "$work/miser-src.tar"
$asdf = Join-Path $Miser 'build/libraries/miser-asdf/asdf.lisp'
if (-not (Test-Path $asdf)) { throw "no ${asdf}: run 'sbcl --script tools/libraries.lisp' in the Miser checkout first" }
Copy-Item $asdf "$work/deps/miser-asdf/asdf.lisp"

# 2. The Lisp sources of the build, resolved for the browser (cl-repo 0.59.0). `cl-repo bundle
# --target`, which build.sh uses, fails on Windows (cl-repository#672): cl-repo exports them
# here, and ../wasm-worker/docker/bundle-in-container.sh builds the world.
Push-Location $here
try { Invoke-Checked 'cl-repo sync' { cl-repo sync --target emscripten/wasm32 --export "$work/deps/systems" } } finally { Pop-Location }

# 3. The VMs, the world, the site, and its test under Node.js.
Invoke-InContainer '/toolchain/build-miser.sh' | Tee-Object "$out/build-miser.txt"
$traces = @($env:COMPUTERNAME, "$env:USERNAME[^0-9]", 'cl-workspace', 'C:.Users') -join '|'
Invoke-InContainer '/toolchain/bundle-in-container.sh' @('SYSTEM=harness-demos-web-worker-app/app', 'ROOTS=web-worker-app:start web-worker-app:entry',
  'AFTER_LOAD=web/js-modules.lisp') | Tee-Object "$out/bundle.txt"
# For node-test.js: the same, whole, with web/probes.lisp.
Invoke-InContainer '/toolchain/bundle-in-container.sh' @('SYSTEM=harness-demos-web-worker-app/probes', 'ROOTS=web-worker-app:start web-worker-app:entry',
  'LEVEL=0', 'BUNDLE=/build/bundle/probes') | Tee-Object "$out/bundle.txt" -Append
Invoke-InContainer '/app/web/build-site.sh' @("TRACES=$traces", 'APP=/app', 'OUT=/out', 'BUNDLE=/build/bundle/bundle', 'PROBES=/build/bundle/probes/app.mir') | Tee-Object "$out/build-site.txt"

# 4. The page in a headless browser, and the video from its frames.
$parts = @("Miser $commit, Emscripten 4.0.20, wasm32; built on Windows x64, in Docker", '', '== the VMs', (Get-Content "$out/build-miser.txt"),
  '', '== the world and the site, and the site under Node.js', (Get-Content "$out/bundle.txt"), (Get-Content "$out/build-site.txt"))
if (-not $SkipBrowser) {
  $run = node --experimental-websocket "$here/web/measure.js" "$out/site" $out $Browser 2>&1
  $failed = $LASTEXITCODE -ne 0
  $run
  if ($failed) { throw 'the browser run failed' }
  $parts += '', "== the page in a headless browser ($(Split-Path $Browser -Leaf))", $run
  Copy-Item "$out/measurements.json" "$here/measurements-windows.json"
  if ($Video) { Invoke-Checked 'ffmpeg' {
    ffmpeg -y -loglevel error -framerate 8 -i "$out/frames/f%04d.png" -vf 'scale=900:-2' `
      -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/web-worker-app.mp4"
  } }
}
$parts | ForEach-Object { $_ } | Set-Content -Encoding utf8 "$here/browser-output-windows.txt"
"wrote $here/browser-output-windows.txt"
"To open the page: node ../wasm-worker/hello/serve.js work/out/site 8480   then http://127.0.0.1:8480/"
