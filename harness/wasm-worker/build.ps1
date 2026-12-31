# Build and measure the demo: a Miser image in WebAssembly that answers a page
# from a web worker. Everything is built in one container (Emscripten 4.0.20,
# SBCL as Miser's bootstrap host); nothing is installed on the machine.
#
#   pwsh build.ps1 -Miser <checkout of egao1980/miser> [-SkipMeasure]
#
# Needs: Docker, cl-repo, Node 20 or later, a Chromium browser (Edge or Chrome)
# for the measurement, ffmpeg for the video. The Miser checkout is read only:
# the pinned commit is exported from it, whatever is checked out (`git fetch`
# there if it is missing), and build/libraries/miser-asdf/asdf.lisp is copied
# (Miser's port of ASDF; `sbcl --script tools/libraries.lisp` there makes it).
# Output: work/out/ (the sites, worlds, transcripts), and the committed
# demo-output.txt, measurements/ and hello.mp4.
param(
  [Parameter(Mandatory = $true)][string]$Miser,
  [string]$Browser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  [string]$Store = (Join-Path $HOME '.local/share/cl-repository/systems'),
  [switch]$SkipMeasure
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$work = Join-Path $here 'work'
$out = Join-Path $work 'out'
$image = 'cl-stack-demos-wasm-worker:1'
$volume = 'cl-stack-demos-wasm-worker-build'
# The commit of egao1980/miser, branch cl-stack, that the demo is built from.
$commit = '92515bfbc842d90d24e77872b467639538f07d3e'
New-Item -ItemType Directory -Force "$work/miser-src", "$work/deps/systems", "$work/deps/miser-asdf", $out | Out-Null

function Invoke-Checked([string]$what, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}
# Run a script of this demo in the container; CRLF from a Windows checkout is dropped.
function Invoke-InContainer([string]$script, [string[]]$environment = @()) {
  $envArgs = $environment | ForEach-Object { '-e'; $_ }
  Invoke-Checked $script {
    docker run --rm @envArgs -v "${work}/miser-src:/src:ro" -v "${here}/docker:/scripts:ro" `
      -v "${here}/hello:/hello:ro" -v "${here}/libs:/libs:ro" -v "${work}/deps:/deps:ro" `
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

# 3. The stack libraries: cl-repo resolves the closure, the sources are copied from its store.
# cl-repo 0.56.0 writes a lock with only the packages a sync installed when a lock is
# already there (see the README, Found); start without one so the lock is the closure.
Remove-Item (Join-Path $here 'cl-repo.lock') -ErrorAction SilentlyContinue
Push-Location $here
try { Invoke-Checked 'cl-repo sync' { cl-repo sync } } finally { Pop-Location }
$lock = Get-Content (Join-Path $here 'cl-repo.lock') -Raw
$systems = [regex]::Matches($lock, ':system "([^"]+)" :version "([^"]+)"')
foreach ($system in $systems) {
  $name = $system.Groups[1].Value
  Copy-Item (Join-Path $Store "$name/$($system.Groups[2].Value)") "$work/deps/systems/$name" -Recurse -Force
}

# 4. Build: native Miser and the wasm VMs for Node and for a web worker; worlds with the libraries, built on
#    the wasm VM; the two sites (page, worker, service worker, VM, worlds).
Invoke-InContainer '/scripts/build-miser.sh' | Tee-Object "$out/build-miser.txt"
Invoke-InContainer '/libs/build-world.sh' | Tee-Object "$out/build-world.txt"
Invoke-InContainer '/hello/build.sh' @('EXTRA_WORLDS=app-json.mir=/out/libs/app-json-l3.mir') | Tee-Object "$out/build-site.txt"
Invoke-InContainer '/hello/build.sh' @('SITE_NAME=site-big', 'EXTRA_WORLDS=app-eval-libs.mir=/out/libs/app-eval-l0.mir') | Tee-Object "$out/build-site-big.txt"

# 5. Measure in a headless browser; make the video from the frames of the first run.
$parts = @("Miser $commit, Emscripten 4.0.20, wasm32", '', '== build: native Miser, the wasm VM under Node, and the VM for a web worker',
  (Get-Content "$out/build-miser.txt"), '', '== build: worlds with stack libraries, on the wasm VM', (Get-Content "$out/build-world.txt"),
  '', '== site: sizes, and the Node smoke test of each world', (Get-Content "$out/build-site.txt"),
  '', '== site-big: the unstripped world with the ten libraries, ASDF and the compiler', (Get-Content "$out/build-site-big.txt"))
if (-not $SkipMeasure) {
  New-Item -ItemType Directory -Force "$here/measurements" | Out-Null
  foreach ($run in @('site', 'app.mir'), @('site', 'app-json.mir'), @('site-big', 'app-eval-libs.mir')) {
    $tag = $run[1] -replace '\.mir$', ''
    $transcript = node --experimental-websocket "$here/hello/measure.js" "$out/$($run[0])" $out $run[1] $Browser 2>&1
    if ($LASTEXITCODE -ne 0) { $transcript; throw "measure $($run[1]) failed" }
    $parts += '', "== browser: $($run[1]) in a web worker (headless $(Split-Path $Browser -Leaf))", ($transcript | Where-Object { $_ -notmatch '^measurements: ' })
    Copy-Item "$out/measurements-$tag.json" "$here/measurements/$tag.json"
  }
  Invoke-Checked 'ffmpeg' {
    ffmpeg -y -loglevel error -framerate 8 -i "$out/frames-app/f%04d.png" -vf 'scale=900:-2' `
      -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/hello.mp4"
  }
}
($parts | ForEach-Object { $_ }) -replace 'http://127\.0\.0\.1:\d+/', 'http://127.0.0.1:<port>/' | Set-Content -Encoding utf8 "$here/demo-output.txt"
"wrote $here/demo-output.txt"
