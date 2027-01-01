;;;; suites.lisp -- the test suites of concurrency-protocol and cl-stack-executors in
;;;; a world that a web worker calls by name (cl-stack#1499).
;;;;
;;;; Loaded by the native Miser after ASDF, with the systems under /deps/systems. The
;;;; browser has no files, so every system is made immutable before the world is saved.

(in-package #:cl-user)

(asdf:initialize-source-registry
 '(:source-registry (:tree "/deps/systems/") :ignore-inherited-configuration))

(defparameter *suites*
  '("concurrency-protocol/conformance" "concurrency-protocol/tests"
    "cl-stack-executors/tests" "cl-stack-executors/promises/tests"))

(mapc #'asdf:load-system *suites*)
(mapc #'asdf:register-immutable-system (asdf:already-loaded-systems))

(defpackage #:suites
  (:use #:cl)
  (:export #:run #:backend))

(in-package #:suites)

(defun run (system)
  "Run the Rove tests of SYSTEM, a name. The report goes to the output; the answer is
passed or failed."
  (if (rove:run (asdf:find-system system)) "passed" "failed"))

(defun backend (text)
  "What concurrency-protocol runs on."
  (declare (ignore text))
  (format nil "~A ~A, features ~{~(~S~)~^ ~}"
          (lisp-implementation-type) (lisp-implementation-version)
          (remove-if-not (lambda (feature) (member feature '(:miser :wasm32 :emscripten :x86-64)))
                         *features*)))
