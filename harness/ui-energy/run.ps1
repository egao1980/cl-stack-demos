<#
  pwsh harness/ui-energy/run.ps1            opens the page in your browser and the window, until you close the window
  pwsh harness/ui-energy/run.ps1 demo       writes demo-output.txt; opens nothing on the screen
  pwsh harness/ui-energy/run.ps1 pictures   writes the pictures of the README; opens nothing
  pwsh harness/ui-energy/run.ps1 film       writes ui-energy.mp4 (needs ffmpeg); opens nothing
  pwsh harness/ui-energy/run.ps1 measure    says how long the first window takes; opens nothing
  pwsh harness/ui-energy/run.ps1 test       runs all tests; opens nothing
#>
param([ValidateSet('open', 'demo', 'pictures', 'film', 'measure', 'test')] [string] $What = 'open')
$ErrorActionPreference = 'Stop'

# Roswell keeps cl-repo and its SBCL off the path; both are looked for there last.
$extra = @("$HOME\.roswell\bin")
$sbcl = Get-ChildItem "$HOME\.roswell\impls\x86-64\windows\sbcl-bin\*\bin\sbcl.exe" -ErrorAction Ignore |
    Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
if ($sbcl) { $extra += $sbcl.DirectoryName }
$env:Path = (@($env:Path) + $extra) -join ';'

$system = $What -eq 'open' ? 'harness-demos-ui-energy' : 'harness-demos-ui-energy/film'
$call = switch ($What) {
    'open' { '(harness-demos-ui-energy:show-home)' }
    'measure' { '(harness-demos-ui-energy/stage:measure)' }
    'demo' { '(harness-demos-ui-energy/stage:main)' }
    'pictures' { '(harness-demos-ui-energy/stage:save-pictures (uiop:getcwd))' }
    'film' { '(harness-demos-ui-energy/stage:make-film (merge-pathnames #p"ui-energy.mp4" (uiop:getcwd)))' }
}
Push-Location $PSScriptRoot
try {
    if ($What -eq 'test') {
        cl-repo.cmd test harness-demos-ui-energy
    }
    else {
        $lisp = @('run', '--', 'sbcl', '--noinform', '--non-interactive', '--no-userinit', '--eval', '(require :asdf)',
            '--eval', "(let ((*standard-output* (make-broadcast-stream))) (asdf:load-system :$system))", '--eval', $call)
        if ($What -eq 'demo') {
            [Console]::OutputEncoding = [Text.Encoding]::UTF8
            cl-repo.cmd @lisp 2>$null | Tee-Object demo-output.txt
        }
        else { cl-repo.cmd @lisp }
    }
    $code = $LASTEXITCODE
}
finally { Pop-Location }
exit $code
