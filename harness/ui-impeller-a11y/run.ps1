<#
  pwsh harness/ui-impeller-a11y/run.ps1 demo           writes demo-output.txt
  pwsh harness/ui-impeller-a11y/run.ps1 video          writes ui-impeller-a11y.mp4 (needs ffmpeg)
  pwsh harness/ui-impeller-a11y/run.ps1 check          opens the window for a person with Narrator, until it is closed
  pwsh harness/ui-impeller-a11y/run.ps1 check -Hidden  the same for three seconds, with no window to see
#>
param(
    [Parameter(Mandatory)] [ValidateSet('demo', 'video', 'check')] [string] $What,
    [switch] $Hidden
)
$ErrorActionPreference = 'Stop'

# Roswell keeps cl-repo and its SBCL off the path; both are looked for there last.
$extra = @("$HOME\.roswell\bin")
$sbcl = Get-ChildItem "$HOME\.roswell\impls\x86-64\windows\sbcl-bin\*\bin\sbcl.exe" -ErrorAction Ignore |
    Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
if ($sbcl) { $extra += $sbcl.DirectoryName }
$env:Path = (@($env:Path) + $extra) -join ';'

$call = switch ($What) {
    'demo' { '(harness-demos-ui-impeller-a11y:main)' }
    'video' { '(harness-demos-ui-impeller-a11y:record)' }
    'check' {
        if ($Hidden) { '(harness-demos-ui-impeller-a11y:person-check :visible nil :seconds 3)' }
        else { '(harness-demos-ui-impeller-a11y:person-check)' }
    }
}
Push-Location $PSScriptRoot
try {
    cl-repo.cmd run -- sbcl --noinform --non-interactive --no-userinit --eval '(require :asdf)' `
        --eval '(let ((*standard-output* (make-broadcast-stream))) (asdf:load-system :harness-demos-ui-impeller-a11y))' `
        --eval $call
    $code = $LASTEXITCODE
}
finally { Pop-Location }
exit $code
