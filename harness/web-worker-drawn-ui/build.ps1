# build.ps1 -- build.sh for Windows: build the drawn UI for the browser, then test and measure
# it in a headless browser. The two scripts change together.
#
#   pwsh build.ps1 -Miser <checkout of egao1980/miser> [-Video]
#
# -Miser        the checkout. It is only read: the commit that build.sh names is exported from it,
#               whatever is checked out (`git fetch` there if it is missing), and built in the
#               container of ../wasm-worker (Emscripten 4.0.20, SBCL); nothing is installed.
# -Asdf         Miser's port of asdf.lisp, when it is not where sbcl --script tools/libraries.lisp
#               puts it in the checkout (build/libraries/miser-asdf/asdf.lisp)
# -Browser      Chrome or Edge; default: Edge
# -SkipBrowser  leave the browser run out; demo-output-windows.txt stays as it is
# -ClRepo       another cl-repo than the one on PATH
# -Video        make drawn-ui-windows.mp4 again from the frames of the run (ffmpeg)
#
# Needs: Docker, cl-repo 0.59.0, Node 20 or later. Output: work/out/site, and the committed
# demo-output-windows.txt and measurements-windows.json.
#
# build.sh makes the world with `cl-repo bundle --target emscripten/wasm32`. That fails on
# Windows (cl-repository#672), so here cl-repo exports the sources and
# web/bundle-in-container.sh does the rest.
param(
  [Parameter(Mandatory = $true)][string]$Miser,
  [string]$Asdf,
  [string]$Browser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  [switch]$SkipBrowser,
  [string]$ClRepo = 'cl-repo',
  [switch]$Video
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$here = $PSScriptRoot
$work = Join-Path $here 'work'
$out = Join-Path $work 'out'
$toolchain = Join-Path $here '../wasm-worker/docker'
$image = 'cl-stack-demos-wasm-worker:1'
$volume = 'cl-stack-demos-web-worker-drawn-ui-build'
if (-not $Asdf) { $Asdf = Join-Path $Miser 'build/libraries/miser-asdf/asdf.lisp' }
if (-not (Test-Path $Asdf)) { throw "no ${Asdf}: run 'sbcl --script tools/libraries.lisp asdf' in the Miser checkout first" }
$commit = [regex]::Match((Get-Content -Raw "$here/build.sh"), '(?m)^commit=(\w+)').Groups[1].Value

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
New-Item -ItemType Directory -Force "$work/miser-src", "$work/deps/miser-asdf", $out | Out-Null

# 1. What build.sh takes as given: Miser's VMs, and its port of ASDF.
Invoke-Checked 'docker build' { docker build -q -t $image $toolchain | Out-Null }
Invoke-Checked 'git archive' { git -C $Miser archive --format=tar -o "$work/miser-src.tar" $commit }
Invoke-Checked 'tar' { tar -xf "$work/miser-src.tar" -C "$work/miser-src" }
Remove-Item "$work/miser-src.tar"
Invoke-InContainer '/toolchain/build-miser.sh' | Tee-Object "$out/build-miser.txt"
Copy-Item $Asdf "$work/deps/miser-asdf/asdf.lisp"

# 2. The Lisp sources, resolved for the browser; the world and the site. The build fails when
#    the site names this machine.
$quiet = '^(cl-repo: (re)?building|Pulling|Installed|  Recorded|; cl-repo: found|  Dropped|  Symlink)'
& {
  (& $ClRepo --version) -replace ' \(.*'
  '$ cl-repo sync --target emscripten/wasm32 --export work/deps/systems'
  Push-Location $here
  try {
    Invoke-Checked 'cl-repo sync' { & $ClRepo sync --target emscripten/wasm32 --export "$work/deps/systems" 2>&1 } |
      ForEach-Object { "$_".Replace('\', '/').Replace($here.Replace('\', '/'), '.') } | Where-Object { $_ -notmatch $quiet }
  } finally { Pop-Location }
  $traces = @($env:COMPUTERNAME, "$env:USERNAME[^0-9]", 'cl-workspace', 'C:.Users') -join '|'
  Invoke-InContainer '/app/web/bundle-in-container.sh' @("TRACES=$traces")
} | Tee-Object "$out/build-site.txt"

# 3. The page in a headless browser, and the video from its frames.
if ($SkipBrowser) { return }
Invoke-Checked 'the browser run' {
  node --experimental-websocket "$here/web/measure.js" "$out/site" $out $Browser 2>&1
} | ForEach-Object { "$_" } | Tee-Object "$out/browser.txt"
Copy-Item "$out/measurements.json" "$here/measurements-windows.json"
@("Miser $commit, Emscripten 4.0.20, wasm32; built on Windows $($env:PROCESSOR_ARCHITECTURE.ToLower()), the world in a Linux container",
  '', '== the VMs', (Get-Content "$out/build-miser.txt"),
  '', '== the world, with cl-repo', (Get-Content "$out/build-site.txt"),
  '', "== the page in a headless browser ($(Split-Path $Browser -Leaf))", (Get-Content "$out/browser.txt")) |
  ForEach-Object { $_ } | Set-Content -Encoding utf8 "$here/demo-output-windows.txt"
"wrote $here/demo-output-windows.txt"
if ($Video) {
  Invoke-Checked 'ffmpeg' {
    ffmpeg -y -loglevel error -framerate 8 -i "$out/frames/f%04d.png" -vf 'scale=900:-2' `
      -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/drawn-ui-windows.mp4"
  }
}
"To open the page: node web/serve.js work/out/site 8497   then http://127.0.0.1:8497/"
