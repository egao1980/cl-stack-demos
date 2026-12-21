;;; Run with cl-repo run -- sbcl --noinform --no-userinit --no-sysinit --script calls.lisp
(require :asdf)
(asdf:load-system "wasm-backend-lisp")
(asdf:load-system "concurrency-protocol")

(defpackage #:harness-demos-wasm/calls (:use #:cl))
(in-package #:harness-demos-wasm/calls)

(defparameter *module*
  "(module
     (memory (export \"mem\") 1)
     (func $id (param i32) (result i32) local.get 0)
     (func $leaf (export \"leaf\") (param i32 i32) (result i32)
       local.get 0 local.get 1 i32.sub)
     (func $middle (param i32) (result i32) (local i32)
       local.get 0 i32.const 3 i32.mul local.set 1
       local.get 1 i32.const 2 call $leaf)
     (func (export \"direct\") (param i32) (result i32)
       local.get 0 call $middle i32.const 1 i32.add)
     (func (export \"identity\") (param i32) (result i32)
       loop local.get 0 call $id i32.const 1 i32.sub local.tee 0 br_if 0 end local.get 0)
     (func (export \"plain\") (param i32) (result i32) (local i32)
       loop
         local.get 1 local.get 0 i32.const 3 i32.mul i32.const 2 i32.sub i32.add local.set 1
         local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
       end local.get 1)
     (func (export \"single\") (param i32) (result i32) (local i32)
       loop
         local.get 1 local.get 0 i32.const 3 i32.mul i32.const 2 call $leaf i32.add local.set 1
         local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
       end local.get 1)
     (func (export \"chain\") (param i32) (result i32) (local i32)
       loop
         local.get 1 local.get 0 call $middle i32.add local.set 1
         local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
       end local.get 1)
     (func (export \"store\") (param i32) (result i32) (local i32)
       loop
         local.get 1 local.get 0 call $middle i32.add local.set 1
         i32.const 0 local.get 1 i32.store
         local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
       end local.get 1)
     (func (export \"twice\") (param i32) (result i32) (local i32)
       loop
         local.get 1 local.get 0 call $middle local.get 0 call $middle i32.add i32.add local.set 1
         local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
       end local.get 1))")

(defun metric (engine key)
  (getf (wasm-backend-lisp:execution-statistics engine) key 0))

(defun i32 (n)
  (- (mod (+ n #x80000000) #x100000000) #x80000000))

(defun measure (tier name n count expected)
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
         (app (stack-wasm:instantiate engine (stack-wasm:read-wat *module*)))
         (saved (stack-wasm:instance-export app name))
         (args (list n)))
    (flet ((batch ()
             (let ((start (get-internal-run-time)) (answer nil))
               (dotimes (k count)
                 (setf answer (first (stack-wasm:invoke app saved args))))
               (let ((elapsed (- (get-internal-run-time) start)))
                 (assert (= answer expected))
                 (when (string= name "store")
                   (assert (equalp (stack-wasm:memory-read (stack-wasm:instance-export app "mem") 0 4)
                                   (loop for shift from 0 by 8 repeat 4
                                         collect (ldb (byte 8 shift) expected) into bytes
                                         finally (return (coerce bytes 'vector))))))
                 (* 1000d0 (/ elapsed internal-time-units-per-second))))))
      (let ((cold (batch)))
        (batch)
        (let* ((before (metric engine :inlined-calls))
               (samples (loop repeat 7 collect (batch)))
               (delta (- (metric engine :inlined-calls) before)))
          (format t "~&~12A ~10A ~10,3F ~10,3F ~12D ~12D~%"
                  tier name cold (fourth (sort samples #'<)) delta expected)
          (finish-output))))))

(defun run ()
  (format t "~A ~A / wasm-backend-lisp ~A~%"
          (lisp-implementation-type) (lisp-implementation-version)
          (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
  (format t "CPU milliseconds. Cold batch and median of seven warm batches.~%")
  (format t "Tier         kernel           cold     median      inlined       answer~%")
  (let* ((n 200000) (sum (- (* 3 (/ (* n (1+ n)) 2)) (* 2 n))))
    (dolist (spec (list (list "identity" 500000 1 0)
                        (list "direct" 11 100000 32)
                        (list "plain" n 1 (i32 sum))
                        (list "single" n 1 (i32 sum))
                        (list "chain" n 1 (i32 sum))
                        (list "store" n 1 (i32 sum))
                        (list "twice" n 1 (i32 (* 2 sum)))))
      (dolist (tier '(:interpreter :compiled))
        (apply #'measure tier spec)))))

(run)
