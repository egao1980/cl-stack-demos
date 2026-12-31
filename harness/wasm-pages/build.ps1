# Build, measure and record two static pages whose Lisp side is a Miser image in
# WebAssembly, in a web worker: a one-line REPL (repl/) and a ui-protocol app whose
# page is a view end of ui-wire (todo/). Everything is built in one container
# (Emscripten 4.0.20, SBCL as Miser's bootstrap host); nothing is installed.
#
#   pwsh build.ps1 -Miser <checkout of egao1980/miser> [-UiWire <checkout>] [-SkipBuild] [-SkipMeasure] [-Publish <dir>]
#
# Needs: Docker, cl-repo, Node 20 or later, a Chromium browser (Edge or Chrome)
# for the measurement, ffmpeg for the videos. The Miser checkout is read only:
# the pinned commit is exported, and build/libraries/miser-asdf/asdf.lisp is copied
# (Miser's port of ASDF; `sbcl --script tools/libraries.lisp` there makes it).
# -UiWire builds with the sources of a ui-wire checkout in place of the published
# package. -Publish copies the two built sites to <dir>/wasm-repl and <dir>/wasm-todo
# (the static/ directory of a blog, say). -SkipBuild measures what work/out has.
# Output: work/out/ (the sites, worlds, transcripts), and the committed
# demo-output.txt, measurements/, repl.mp4 and todo.mp4.
param(
  [Parameter(Mandatory = $true)][string]$Miser,
  [string]$Commit = 'b4d2ae81dcebe2c09fc45023288d1570086a9a60',
  [string]$UiWire,
  [string]$Browser = 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  [string]$Store = (Join-Path $HOME '.local/share/cl-repository/systems'),
  [string]$Publish,
  [switch]$SkipBuild,
  [switch]$SkipMeasure
)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
$work = Join-Path $here 'work'
$out = Join-Path $work 'out'
$image = 'cl-stack-demos-wasm-pages:1'
$volume = 'cl-stack-demos-wasm-pages-build'
if (-not $SkipBuild) { Remove-Item "$work/deps/systems", "$work/miser-src" -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Force "$work/miser-src", "$work/deps/systems", "$work/deps/miser-asdf", $out | Out-Null

function Invoke-Checked([string]$what, [scriptblock]$command) {
  & $command
  if ($LASTEXITCODE -ne 0) { throw "$what failed (exit $LASTEXITCODE)" }
}
# Run a script of this demo in the container; CRLF from a Windows checkout is dropped.
function Invoke-InContainer([string]$script) {
  Invoke-Checked $script {
    docker run --rm -v "${work}/miser-src:/src:ro" -v "${here}/docker:/scripts:ro" -v "${here}:/proj:ro" `
      -v "${work}/deps:/deps:ro" -v "${out}:/out" -v "${volume}:/build" $image `
      bash -c "sed 's/\r`$//' $script > /tmp/run.sh && bash /tmp/run.sh"
  }
}

if (-not $SkipBuild) {
# 1. The toolchain image.
Invoke-Checked 'docker build' { docker build -q -t $image "$here/docker" }

# 2. Miser at the pinned commit, and its port of ASDF.
Invoke-Checked 'git archive' { git -C $Miser archive --format=tar -o "$work/miser-src.tar" $Commit }
Invoke-Checked 'tar' { tar -xf "$work/miser-src.tar" -C "$work/miser-src" }
Remove-Item "$work/miser-src.tar"
$asdf = Join-Path $Miser 'build/libraries/miser-asdf/asdf.lisp'
if (-not (Test-Path $asdf)) { throw "no ${asdf}: run 'sbcl --script tools/libraries.lisp' in the Miser checkout first" }
Copy-Item $asdf "$work/deps/miser-asdf/asdf.lisp"

# 3. The stack libraries: cl-repo resolves the closure, the sources are copied from its store.
# cl-repo writes a lock with only the packages a sync installed when a lock is
# already there; start without one so the lock is the closure.
Remove-Item (Join-Path $here 'cl-repo.lock') -ErrorAction SilentlyContinue
Push-Location $here
try { Invoke-Checked 'cl-repo sync' { cl-repo sync } } finally { Pop-Location }
}
$lock = Get-Content (Join-Path $here 'cl-repo.lock') -Raw
$systems = [regex]::Matches($lock, ':system "([^"]+)" :version "([^"]+)"')
$versions = @{}
foreach ($system in $systems) {
  $name = $system.Groups[1].Value
  $versions[$name] = $system.Groups[2].Value
  if ($SkipBuild) { continue }
  Copy-Item (Join-Path $Store "$name/$($system.Groups[2].Value)") "$work/deps/systems/$name" -Recurse -Force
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

# 4. Build: native Miser and the stock wasm VM; the VM for a worker; the two worlds; the two sites.
if (-not $SkipBuild) {
  Invoke-InContainer '/scripts/build-miser.sh' | Tee-Object "$out/build-miser.txt"
  Invoke-InContainer '/scripts/build-pages.sh' | Tee-Object "$out/build-pages.txt"
}

# 5. Nothing of this machine in what is published: no path, and no host or user name
#    (as whole words: a longer name that starts with one of them is another name).
$paths = @(($here -replace '\\', '/'), $here, $HOME, ($HOME -replace '\\', '/')) | Where-Object { $_ } | ForEach-Object { [regex]::Escape($_) }
$names = @($env:COMPUTERNAME, $env:USERNAME) | Where-Object { $_ -and $_.Length -ge 4 } | ForEach-Object { '\b' + [regex]::Escape($_) + '\b' }
$private = [regex]::new((($paths + $names) -join '|'), 'IgnoreCase')
$worlds = Get-ChildItem "$out/worlds/*.mir"
$found = @()
foreach ($file in @(Get-ChildItem "$out/site" -Recurse -File) + $worlds) {
  $text = [Text.Encoding]::GetEncoding(28591).GetString([IO.File]::ReadAllBytes($file.FullName))
  $hit = $private.Match($text)
  if ($hit.Success) { $found += "$($file.Name): $($hit.Value)" }
}
if ($found) { throw "private text in the built files: $($found -join '; ')" }
$privacy = "checked $(@(Get-ChildItem "$out/site" -Recurse -File).Count) site files and $($worlds.Count) worlds (unpacked) for the host name, the user name and the paths of the build machine: none found"

# 6. Measure in a headless browser; make the videos from the frames.
$parts = @("Miser $Commit, Emscripten 4.0.20, wasm32; ui-protocol $($versions['ui-protocol']), ui-wire $($versions['ui-wire'])", '',
  '== build: native Miser and the stock wasm VM under Node', (Get-Content "$out/build-miser.txt"), '',
  '== build: the VM for a web worker, the two worlds, the two sites, and the Node smoke test of each', (Get-Content "$out/build-pages.txt"), '',
  '== privacy', $privacy)
if (-not $SkipMeasure) {
  New-Item -ItemType Directory -Force "$here/measurements" | Out-Null
  foreach ($app in 'repl', 'todo') {
    $transcript = node --experimental-websocket "$here/tools/measure.js" $app "$out/site" $out --browser $Browser 2>&1
    if ($LASTEXITCODE -ne 0) { $transcript; throw "measure $app failed" }
    $parts += '', "== browser: the $app page (headless $(Split-Path $Browser -Leaf))", ($transcript | Where-Object { $_ -notmatch '^measurements: ' })
    Copy-Item "$out/measurements-$app.json" "$here/measurements/$app.json"
    Invoke-Checked 'ffmpeg' {
      ffmpeg -y -loglevel error -framerate 8 -i "$out/frames-$app/f%04d.png" -vf 'scale=900:-2' `
        -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart "$here/$app.mp4"
    }
  }
}
($parts | ForEach-Object { $_ }) -replace 'http://127\.0\.0\.1:\d+/', 'http://127.0.0.1:<port>/' | Set-Content -Encoding utf8 "$here/demo-output.txt"
"wrote $here/demo-output.txt"

# 7. The copies for a static host.
if ($Publish) {
  foreach ($app in 'repl', 'todo') {
    $target = Join-Path $Publish "wasm-$app"
    Remove-Item $target -Recurse -Force -ErrorAction SilentlyContinue
    Copy-Item "$out/site/$app" $target -Recurse
    "copied $app to $target"
  }
}
