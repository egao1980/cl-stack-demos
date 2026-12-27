;;; What the compiled tier logs, and a redefinition the host cannot carry out.
(require :asdf)
(asdf:load-system "wasm-backend-lisp")

(defpackage #:harness-demos-wasm/refusals (:use #:cl))
(in-package #:harness-demos-wasm/refusals)

(defparameter *module*
  "(module
     (memory (export \"mem\") i64 1)
     (func $sum (export \"sum\") (param $n i32) (result i32) (local $s i32)
       loop
         local.get $s local.get $n i32.add local.set $s
         local.get $n i32.const 1 i32.sub local.tee $n br_if 0
       end
       local.get $s)
     (func (export \"read\") (param i64) (result i32) local.get 0 i32.load))")

(defun show-log ()
  (format t "~&1. The compiled tier says what it did (log level :debug)~%")
  (let ((app (stack-wasm:instantiate
              (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier :compiled)
              (stack-wasm:read-wat *module*))))
    (stack-log:set-level :debug)
    (unwind-protect
         (loop repeat 3 do (assert (equal '(50005000) (stack-wasm:invoke app "sum" '(10000)))))
      (stack-log:set-level :info))
    (format t "sum(10000) = 50005000~%")))

(defun show-refusal ()
  (format t "~&2. A redefinition the host has no memory for~%")
  (let* ((app (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                                      (stack-wasm:read-wat *module*)))
         (memory (stack-wasm:instance-export app "mem")))
    (stack-wasm:memory-write memory 16 (coerce '(42 0 0 0) '(vector (unsigned-byte 8))))
    (handler-case
        (stack-wasm:redefine-fields
         app (stack-wasm:read-wat-input
              "(memory $huge i64 200000000000000)
               (func $sum (param $n i32) (result i32) i32.const -1)"
              :module (stack-wasm:instance-module app) :redefine t))
      (stack-wasm:wasm-access-error (c) (format t "refused: ~A~%" c)))
    (assert (equal '(42) (stack-wasm:invoke app "read" '(16))))
    (assert (equal '(55) (stack-wasm:invoke app "sum" '(10))))
    (format t "nothing changed: read(16) = 42, sum(10) = 55~%")))

(format t "wasm-backend-lisp ~A~%"
        (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
(show-log)
(show-refusal)
