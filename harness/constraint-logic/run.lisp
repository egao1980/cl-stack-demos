;;; Load the demo and run it: cl-repo run -- ros +Q run -- --non-interactive --load run.lisp
(require :asdf)
(asdf:load-system "harness-demos-constraint-logic")
(uiop:quit (if (uiop:symbol-call :harness-demos-constraint-logic :run-demos) 0 1))
