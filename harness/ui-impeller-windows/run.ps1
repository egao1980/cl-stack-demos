#!/usr/bin/env pwsh
<#
  pwsh harness/ui-impeller-windows/run.ps1 demo    writes demo-output.txt
  pwsh harness/ui-impeller-windows/run.ps1 video   writes ui-impeller-windows.mp4 (needs ffmpeg)
#>
param([Parameter(Mandatory)] [ValidateSet('demo', 'video')] [string] $What)
$ErrorActionPreference = 'Stop'

if ($IsWindows) {
    # Roswell keeps cl-repo and its SBCL off the path; both are looked for there last.
    $extra = @("$HOME\.roswell\bin")
    $sbcl = Get-ChildItem "$HOME\.roswell\impls\x86-64\windows\sbcl-bin\*\bin\sbcl.exe" -ErrorAction Ignore |
        Sort-Object { [version]$_.Directory.Parent.Name } | Select-Object -Last 1
    if ($sbcl) { $extra += $sbcl.DirectoryName }
    $env:Path = (@($env:Path) + $extra) -join ';'
}
$clRepo = if ($IsWindows) { 'cl-repo.cmd' } else { 'cl-repo' }
$call = if ($What -eq 'demo') { '(harness-demos-ui-impeller-windows:main)' } else { '(harness-demos-ui-impeller-windows:record)' }

Push-Location $PSScriptRoot
try {
    & $clRepo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require :asdf)' `
        --eval '(let ((*standard-output* (make-broadcast-stream))) (asdf:load-system :harness-demos-ui-impeller-windows))' `
        --eval $call
    $code = $LASTEXITCODE
}
finally { Pop-Location }
exit $code
