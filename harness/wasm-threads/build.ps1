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
# Output: work/out/ (the sites, transcripts), and the committed demo-output.txt,
# measurements.json and built-measurements.json. -Minutes is how long the mixed work runs.
param(
  [Parameter(Mandatory = $true)][string]$Miser,
  [string]$Browser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  [string]$Store = (Join-Path $HOME '.local/share/cl-repository/systems'),
  [double]$Minutes = 10,
  [switch]$SkipBrowser
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$here = $PSScriptRoot
$work = Join-Path $here 'work'
$out = Join-Path $work 'out'
$image = 'cl-stack-demos-wasm-threads:1'
$volume = 'cl-stack-demos-wasm-threads-build'
# The commit of egao1980/miser, branch cl-stack, that the demo is built from.
$commit = 'ef29d48bec350bbb506c1f23e728f398e8e57f4e'

function Invoke-Checked([string]$what, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}
# Run a script of this demo in the container; CRLF from a Windows checkout is dropped.
$traces = @($env:COMPUTERNAME, "$env:USERNAME[^0-9]", 'cl-workspace', 'C:.Users') -join '|'
function Invoke-InContainer([string]$script) {
  Invoke-Checked $script {
    docker run --rm -e "TRACES=$traces" -v "${work}/miser-src:/src:ro" -v "${here}:/demo:ro" -v "${work}/deps:/deps:ro" `
      -v "${out}:/out" -v "${volume}:/build" $image bash -c "sed 's/\r`$//' $script > /tmp/run.sh && bash /tmp/run.sh"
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

# cl-repo writes a lock of only what a sync installed when a lock is already there
# (cl-repository#656): start without one, so the lock is the closure.
Remove-Item (Join-Path $here 'cl-repo.lock') -ErrorAction SilentlyContinue
Push-Location $here
try { Invoke-Checked 'cl-repo sync' { cl-repo sync } } finally { Pop-Location }
$lock = Get-Content (Join-Path $here 'cl-repo.lock') -Raw
foreach ($system in [regex]::Matches($lock, ':system "([^"]+)" :version "([^"]+)"')) {
  $name = $system.Groups[1].Value
  Copy-Item (Join-Path $Store "$name/$($system.Groups[2].Value)") "$work/deps/systems/$name" -Recurse
}

Invoke-InContainer '/demo/docker/build-miser.sh' | Tee-Object "$out/build-miser.txt"
Invoke-InContainer '/demo/built/build.sh' | Tee-Object "$out/build-site.txt"

$parts = @("Miser $commit, Emscripten 4.0.20, wasm32", '', '== build: Miser, and its wasm VMs with their tests',
  (Get-Content "$out/build-miser.txt"), '', (Get-Content "$out/build-site.txt"))
if (-not $SkipBrowser) {
  $env:NODE_NO_WARNINGS = '1'
  foreach ($run in @(
      @{ title = 'threads in one image'; script = 'built/measure.js'; site = 'built'; json = 'built-measurements.json'; more = @("$Minutes") },
      @{ title = 'two images in two web workers'; script = 'two/measure.js'; site = 'two'; json = 'measurements.json'; more = @() })) {
    $more = $run.more
    $transcript = node --experimental-websocket "$here/$($run.script)" "$out/$($run.site)" $out $Browser @more 2>&1
    if ($LASTEXITCODE -ne 0) { $transcript; throw "$($run.script) failed" }
    $parts += '', "== browser: $($run.title) (headless $(Split-Path $Browser -Leaf))", $transcript
    Copy-Item "$out/$($run.json)" "$here/$($run.json)"
  }
}
$parts | ForEach-Object { $_ } | Set-Content -Encoding utf8 "$here/demo-output.txt"
"wrote $here/demo-output.txt"
