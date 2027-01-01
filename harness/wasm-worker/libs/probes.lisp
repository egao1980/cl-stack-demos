;;;; probes.lisp -- What works on the WebAssembly VM, under Node.js: the operating-system side
;;;; (probe.lisp), and a ui-protocol run with ui-wire's two ends (probe-ui.lisp).
;;;; `cl-repo bundle --target` runs this file (:after-load in the .asd).

(in-package :cl-user)

(format t "~&OS probes (libs/probe.lisp):~%")
(load (merge-pathnames "probe.lisp" *load-truename*))
(format t "~&UI probe (libs/probe-ui.lisp): a ui-protocol run and ui-wire's two ends, stepped by hand:~%")
(load (merge-pathnames "probe-ui.lisp" *load-truename*))
(format t "~&end of the probes~%")
