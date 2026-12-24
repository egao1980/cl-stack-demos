;;; Load the demo and run it: cl-repo run -- ros +Q run -- --non-interactive --load run.lisp
(require :asdf)
(asdf:load-system "harness-demos-command")
(uiop:symbol-call :harness-demos-command :run-demos)
