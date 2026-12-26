(in-package #:harness-demos-agent-root)

;;; Demo 5 (ai-agent-protocol#118): the shell tool cannot name what sh -c runs.
;;; A deny rule that may apply to such a call asks, under an allow for
;;; everything too.

(defun print-call (inv)
  (say "   bash ~a" (gethash "command" (json:decode (a:agent-invocation-arguments inv))))
  (say "     permission resources: ~s" (a:agent-invocation-permission-resources inv))
  (say "     status: ~(~a~)" (a:agent-invocation-status inv))
  (when (a:agent-invocation-ask-reason inv)
    (say "     asked: ~a" (a:agent-invocation-ask-reason inv))))

(defun run-shell-call (shell rules command)
  "Run an agent whose model gives COMMAND to bash once, nobody answering. -> run."
  (let ((run (a:run-ai-agent
              (a:make-ai-agent :name "coder"
                               :backend (scripted-backend
                                         (list (cons "bash" (json-args "command" command)) "done"))
                               :tools (list shell)
                               :permissions rules)
              "go")))
    (print-call (first (a:agent-run-invocations run)))
    run))

(defun demo-possible-ban ()
  (banner "Demo 5: ai-agent-protocol 0.29.0, a ban the shell tool cannot rule out")
  (let* ((root (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "possible-ban-~36r" (random (expt 36 8)
                                                                          (make-random-state t)))
                                 (uiop:temporary-directory))))
         (file (merge-pathnames "x.txt" root))
         (allow '("bash" "*" :allow))
         (ban '("bash" "program:rm" :deny)))
    (ensure-directories-exist root)
    (with-open-file (out file :direction :output) (write-string "keep" out))
    (with-agent-loop
      (let ((shell (at:make-shell-tools :root (namestring root))))
        (flet ((file-state ()
                 (say "   x.txt is ~:[gone~;there~]" (probe-file file))))
          (unwind-protect
               (progn
                 (say "-- the ban names a program of the command: denied")
                 (run-shell-call shell (list allow ban) "rm x.txt")
                 (say "-- nothing hidden in the command: runs")
                 (run-shell-call shell (list allow ban) "ls")
                 (say "-- sh -c hides the program (\"*\" in the list), allow then deny: asks")
                 (run-shell-call shell (list allow ban) "sh -c 'rm x.txt'")
                 (file-state)
                 (say "-- deny then allow: asks too")
                 (let ((run (run-shell-call shell (list ban allow) "sh -c 'rm x.txt'")))
                   (file-state)
                   (say "-- a person approves that call")
                   (a:approve-invocation run (first (a:agent-run-invocations run)))
                   (a:resume-ai-agent run)
                   (file-state)))
            (at:close-shell-tools shell)
            (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore)))))))
