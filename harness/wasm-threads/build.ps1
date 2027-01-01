# Build and measure threads for Lisp in a browser (cl-stack#1499): Miser's VM with threads
# (`make wasm-worker-threads`) under Node and in a cross-origin isolated page, our
# concurrency libraries' suites on it, and two images in two web workers that call each
# other. Everything is built in one container (Emscripten 4.0.20, SBCL as Miser's
# bootstrap host); nothing is installed on the machine.
#
#   pwsh build.ps1 -Miser <checkout of egao1980/miser> [-Minutes 10] [-SkipBrowser]
#
# Needs: Docker, cl-repo, Node 20 or later, a Chromium browser (Edge or Chrome). The Miser
# checkout is read only: the pinned commit is exported from it, whatever is checked out
# (`git fetch` there if it is missing), and build/libraries/miser-asdf/asdf.lisp is copied
# (`sbcl --script tools/libraries.lisp` there makes it).
# Output: work/out/ (the sites, transcripts), demo-output-windows.txt, measurements-windows.json
# and built-measurements-windows.json; the files without "windows" are those of build.sh.
# -Minutes is how long the mixed work runs.
param(
  [Parameter(Mandatory = $true)][string]$Miser,
  [string]$Browser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  [double]$Minutes = 10,
  [switch]$SkipBrowser
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$here = $PSScriptRoot
$work = Join-Path $here 'work'
$out = Join-Path $work 'out'
$toolchain = Join-Path $here '../wasm-worker/docker'
$image = 'cl-stack-demos-wasm-threads:1'
$volume = 'cl-stack-demos-wasm-threads-build'
# The commit of egao1980/miser, branch cl-stack, that the demo is built from.
$commit = '68c2d430c2e15cb854f2d1e29b315b1c681229f9'

function Invoke-Checked([string]$what, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}
# Run a script of this demo in the container; CRLF from a Windows checkout is dropped.
$traces = @($env:COMPUTERNAME, "$env:USERNAME[^0-9]", 'cl-workspace', 'C:.Users') -join '|'
function Invoke-InContainer([string]$script, [string[]]$environment = @()) {
  $envArgs = @($environment) + "TRACES=$traces" | ForEach-Object { '-e'; $_ }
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

Invoke-Checked 'docker build' { docker build -q -t $image "$here/docker" | Out-Null }
Invoke-Checked 'git archive' { git -C $Miser archive --format=tar -o "$work/miser-src.tar" $commit }
Invoke-Checked 'tar' { tar -xf "$work/miser-src.tar" -C "$work/miser-src" }
Remove-Item "$work/miser-src.tar"
$asdf = Join-Path $Miser 'build/libraries/miser-asdf/asdf.lisp'
if (-not (Test-Path $asdf)) { throw "no ${asdf}: run 'sbcl --script tools/libraries.lisp' in the Miser checkout first" }
Copy-Item $asdf "$work/deps/miser-asdf/asdf.lisp"

# The Lisp sources of the build, resolved for the browser (cl-repo 0.59.0). `cl-repo bundle
# --target`, which build.sh uses, fails on Windows (cl-repository#672): cl-repo exports them
# here, and ../wasm-worker/docker/bundle-in-container.sh builds the worlds.
Push-Location $here
try { Invoke-Checked 'cl-repo sync' { cl-repo sync --target emscripten/wasm32 --export "$work/deps/systems" } } finally { Pop-Location }

Invoke-InContainer '/app/docker/build-miser.sh' | Tee-Object "$out/build-miser.txt"
$worlds = [ordered]@{ work = 'work'; octets = 'octets'; two = 'app'; suites = 'suites' }
$(foreach ($system in $worlds.Keys) {
  $afterLoad = if ($system -eq 'suites') { 'built/immutable.lisp' } else { '' }
  Invoke-InContainer '/toolchain/bundle-in-container.sh' @("SYSTEM=harness-demos-wasm-threads/$system", "NAME=$($worlds[$system])", 'LEVEL=1',
    "BUNDLE=/build/worlds/$system", "AFTER_LOAD=$afterLoad")
}) | Tee-Object "$out/bundle.txt"
Invoke-InContainer '/app/built/build.sh' @('DEMO=/app', 'M=/build/miser', 'WORLDS=/build/worlds', 'OUT=/out') | Tee-Object "$out/build-site.txt"

$parts = @("Miser $commit, Emscripten 4.0.20, wasm32; built on Windows x64, in Docker", '', '== build: Miser, and its wasm VMs with their tests',
  (Get-Content "$out/build-miser.txt"), '', '== the worlds, loaded on the wasm VM', (Get-Content "$out/bundle.txt"), (Get-Content "$out/build-site.txt"))
if (-not $SkipBrowser) {
  $env:NODE_NO_WARNINGS = '1'
  foreach ($run in @(
      @{ title = 'threads in one image'; script = 'built/measure.js'; site = 'built'; json = 'built-measurements.json'; more = @("$Minutes") },
      @{ title = 'two images in two web workers'; script = 'two/measure.js'; site = 'two'; json = 'measurements.json'; more = @() })) {
    $more = $run.more
    $transcript = node --experimental-websocket "$here/$($run.script)" "$out/$($run.site)" $out $Browser @more 2>&1
    if ($LASTEXITCODE -ne 0) { $transcript; throw "$($run.script) failed" }
    $parts += '', "== browser: $($run.title) (headless $(Split-Path $Browser -Leaf))", $transcript
    Copy-Item "$out/$($run.json)" "$here/$($run.json -replace '\.json$', '-windows.json')"
  }
}
$parts | ForEach-Object { $_ } | Set-Content -Encoding utf8 "$here/demo-output-windows.txt"
"wrote $here/demo-output-windows.txt"
