;;;; Section 7: PowerShell. repl-backend-powershell is optional: the section
;;;; runs when ASDF finds the system and pwsh is on PATH, and says so otherwise.
;;;; It uses the protocol's generic functions only, each behind its capability.

(in-package #:harness-demos-repl)

(defmacro when-capable ((conn capability) &body body)
  "Run BODY when CONN claims CAPABILITY, else print a line saying it does not."
  `(if (repl-capability-p ,conn ,capability)
       (progn ,@body)
       (note "this session does not claim ~(~s~)" ,capability)))

(defparameter *ratio-ps1*
  (lines "function Get-Ratio([int]$Count, [int]$Total) {"
         "    <# .SYNOPSIS"
         "       Count as a share of Total. #>"
         "    [math]::Round($Count / $Total, 2)"
         "}"
         "function Get-Report($Counts) {"
         "    foreach ($c in $Counts) { Get-Ratio $c ($Counts.Count - 3) }"
         "}"))

(defsection 7 "PowerShell"
  (let ((pwsh (session :pwsh)))
    (scene "Objects as values"
      (show (repl-connection-info pwsh))
      (show (repl-eval pwsh "$stack = 'swank', 'python', 'cdp', 'shell', 'powershell'; $stack.Count"))
      (show (repl-eval pwsh "$stack | Where-Object Length -gt 5 | ForEach-Object ToUpper"))
      (show (repl-eval pwsh "[pscustomobject]@{ Name = 'repl-protocol'; Backends = $stack.Count; Released = [datetime]'2026-12-01' }"))
      (show (repl-eval pwsh "Get-Process -Id $PID | Select-Object ProcessName, Id"))
      (show (repl-eval pwsh "Write-Output 'to the pipeline'; Write-Host 'to the host'; Write-Warning 'careful'")))
    (scene "An error stop with the call stack"
      (listing "*ratio-ps1*:" *ratio-ps1*)
      (when-capable (pwsh :compile-string)
        (show (repl-compile-string pwsh *ratio-ps1*)))
      (unless (repl-capability-p pwsh :compile-string)
        (show (repl-eval pwsh *ratio-ps1*)))
      (let ((result (show (repl-eval pwsh "Get-Report 1, 2, 3"))))
        (cond ((stopped-p result)
               (when-capable (pwsh :backtrace) (show (repl-backtrace pwsh)))
               (when-capable (pwsh :frame-locals) (show (repl-frame-locals pwsh 0)))
               (when-capable (pwsh :eval-in-frame) (show (repl-eval-in-frame pwsh 0 "$Count, $Total")))
               (when-capable (pwsh :inspect-condition) (show (repl-inspect-condition pwsh) :max 6))
               (show (repl-invoke-restart pwsh 0)))
              (t (check (not (repl-capability-p pwsh :break-on-error))
                        "a session with :break-on-error stops on the error")
                 (note "No :break-on-error: the error is an aborted result with its message.")))))
    (scene "Look-up"
      (when-capable (pwsh :documentation) (show (repl-documentation pwsh "Get-Ratio") :max 6))
      (when-capable (pwsh :arglist) (show (repl-arglist pwsh "Get-Ratio")))
      (when-capable (pwsh :describe) (show (repl-describe pwsh "Get-ChildItem") :max 6))
      (when-capable (pwsh :completions) (show (repl-completions pwsh "Get-Chi")))
      (when-capable (pwsh :apropos) (show (repl-apropos pwsh "Ratio")))
      (when-capable (pwsh :find-definitions) (show (repl-find-definitions pwsh "Get-Ratio")))
      (when-capable (pwsh :inspect) (show (repl-inspect pwsh "$stack"))))
    (scene "Trace"
      (repl-events pwsh :clear t)
      (when-capable (pwsh :trace-function)
        (show (repl-trace pwsh "Get-Ratio"))
        (show (repl-eval pwsh "Get-Ratio 1 4"))
        (show (trace-events pwsh))
        (show (repl-untrace pwsh :all)))
      (when-capable (pwsh :trace-all)
        (show (repl-trace pwsh :all))
        (show (repl-eval pwsh "Get-Ratio 3 4"))
        (show (trace-events pwsh))
        (show (repl-untrace pwsh :all))))))
