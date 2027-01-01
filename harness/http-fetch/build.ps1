# Build the application for the browser, test it in a headless browser and make the
# video. The toolchain (Emscripten 4.0.20, SBCL as Miser's bootstrap host) is the
# container image of ../wasm-worker; nothing is installed.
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
# http-fetch.mp4. browser-output.txt and measurements.json are those of build.sh.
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
$volume = 'cl-stack-demos-http-fetch-build'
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

# 3. The VMs, the world and the site.
Invoke-InContainer '/toolchain/build-miser.sh' | Tee-Object "$out/build-miser.txt"
$traces = @($env:COMPUTERNAME, "$env:USERNAME[^0-9]", 'cl-workspace', 'C:.Users') -join '|'
Invoke-InContainer '/toolchain/bundle-in-container.sh' @('SYSTEM=harness-demos-http-fetch/app', 'ROOTS=http-fetch-app:start http-fetch-app:entry',
  'AFTER_LOAD=web/js-modules.lisp') | Tee-Object "$out/bundle.txt"
# What the backend adds. The functions are the :keep-functions of the .asd.
$roots = 'js-bridge-protocol:handle-message js-bridge-protocol:js-call-async js-bridge-backend-miser:make-miser-bridge ' +
  'event-protocol:sleep* log-protocol:log-record cl-stack-config:load-config web-worker-storage:mount-storage'
$protocol = ' http:get http-protocol:send-async http-protocol:make-http-client http-protocol:cancel-request http-protocol:body-pipe-on-data'
$worlds = [ordered]@{ 'without' = $roots; 'with-protocol' = $roots + $protocol
                      'with-backend' = $roots + $protocol + ' http-backend-fetch:make-fetch-backend' }
foreach ($name in $worlds.Keys) {
  Invoke-InContainer '/toolchain/bundle-in-container.sh' @("SYSTEM=harness-demos-http-fetch/$name", "ROOTS=$($worlds[$name])",
    "NAME=$name", "BUNDLE=/build/bundle/sizes/$name") | Tee-Object "$out/bundle.txt" -Append
}
Invoke-InContainer '/app/web/build-site.sh' @("TRACES=$traces", 'APP=/app', 'OUT=/out', 'BUNDLE=/build/bundle/bundle', 'SIZES=/build/bundle/sizes') | Tee-Object "$out/build-site.txt"

# 4. The page in a headless browser, and the video from its frames.
$parts = @("Miser $commit, Emscripten 4.0.20, wasm32; built on Windows x64, in Docker", '', '== the VMs', (Get-Content "$out/build-miser.txt"),
  '', '== the world and the site', (Get-Content "$out/bundle.txt"), (Get-Content "$out/build-site.txt"))
if (-not $SkipBrowser) {
  $run = node --experimental-websocket "$here/web/measure.js" "$out/site" $out $Browser 2>&1
  $failed = $LASTEXITCODE -ne 0
  $run
  if ($failed) { throw 'the browser run failed' }
  $parts += '', "== the page in a headless browser ($(Split-Path $Browser -Leaf))", $run
  Copy-Item "$out/measurements.json" "$here/measurements-windows.json"
  if ($Video) { Invoke-Checked 'ffmpeg' {
    ffmpeg -y -loglevel error -framerate 8 -i "$out/frames/f%04d.png" -vf 'scale=900:-2' `
      -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/http-fetch.mp4"
  } }
}
$parts | ForEach-Object { $_ } | Set-Content -Encoding utf8 "$here/browser-output-windows.txt"
"wrote $here/browser-output-windows.txt"
"To open the page: node web/serve.js work/out/site 8490   then http://127.0.0.1:8490/"
