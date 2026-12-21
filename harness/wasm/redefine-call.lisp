;;; Interrupt a running caller and replace only the innermost callee.
(require :asdf)
(asdf:load-system "wasm-backend-lisp")
(asdf:load-system "concurrency-protocol")

(defpackage #:harness-demos-wasm/redefine-call (:use #:cl))
(in-package #:harness-demos-wasm/redefine-call)

(defun change-working-set (engine)
  "Exercise new plans on the same engine while the original caller is stopped."
  (let* ((stats (wasm-backend-lisp:execution-statistics engine))
         (before (getf stats :plan-evictions)))
    (when before
      (let ((other
              (stack-wasm:instantiate
               engine
               (stack-wasm:read-wat
                (with-output-to-string (s)
                  (write-string "(module " s)
                  (dotimes (i 192)
                    (format s "(func (export \"f~D\") (param i32) (result i32)
                                local.get 0 i32.const ~D i32.add)" i i))
                  (write-string ")" s))))))
        (dotimes (i 192)
          (let ((f (stack-wasm:instance-export other (format nil "f~D" i))))
            (dotimes (n 12)
              (assert (equal (list (+ n i)) (stack-wasm:invoke other f (list n)))))))
        (assert (> (getf (wasm-backend-lisp:execution-statistics engine) :plan-evictions)
                   before))
        (format t "Evicted plans on the same engine with the original caller stopped.~%")))))

(defun run ()
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier :compiled))
         (app (stack-wasm:instantiate
               engine (stack-wasm:read-wat
                       "(module
                          (func $leaf (export \"leaf\") (param i32) (result i32)
                            local.get 0 i32.const 1 i32.sub)
                          (func $mid (param i32) (result i32) local.get 0 call $leaf)
                          (func $count (export \"count\") (param i32) (result i32) (local $i i32)
                            loop
                              local.get $i i32.const 1 i32.add local.set $i
                              local.get 0 call $mid local.tee 0 br_if 0
                            end local.get $i))")))
         (saved (stack-wasm:instance-export app "count"))
         (leaf (stack-wasm:instance-export app "leaf"))
         (stopped nil))
    (flet ((calls () (getf (wasm-backend-lisp:execution-statistics engine) :inlined-calls 0)))
      (dotimes (k 24)
        (assert (equal '(1024) (stack-wasm:invoke app saved '(1024)))))
      (assert (plusp (calls)))
      (let* ((before (calls))
             (worker
               (concurrency-protocol:make-thread
                (lambda ()
                  (handler-bind
                      ((stack-wasm:wasm-interrupted
                         (lambda (stop)
                           (let* ((frames (stack-wasm:call-frames (stack-wasm:wasm-stop-call stop)))
                                  (outer (car (last frames))))
                             (setf stopped (stack-wasm:frame-local outer "i"))
                             (change-working-set engine)
                             (assert (equal (list stopped)
                                            (stack-wasm:eval-in-frame outer "(local.get $i)")))
                             (stack-wasm:redefine-fields
                              app "(func $leaf (param i32) (result i32) i32.const 0)")
                             (continue stop)))))
                    (stack-wasm:invoke app saved '(50000000) :fuel 800000000)))
                :name "Guarded Wasm caller"))
             (call (loop repeat 5000
                         for running = (first (stack-wasm:engine-calls engine))
                         when (and running (> (calls) before)) return running
                         do (sleep 0.001))))
        (when call (stack-wasm:interrupt-call call))
        (let ((answer (concurrency-protocol:join-thread worker :timeout 30)))
          ;; A call already in flight can complete under the old definition.
          ;; A poll just before incrementing i can leave one more increment.
          (assert (and call stopped (plusp stopped)))
          (assert (<= stopped (first answer) (+ stopped 2)))
          (assert (eq saved (stack-wasm:instance-export app "count")))
          (assert (equal '(0) (stack-wasm:invoke app leaf '(17))))
          (assert (equal '(1) (stack-wasm:invoke app saved '(1024))))
          (assert (null (stack-wasm:engine-calls engine)))
          (format t "Interrupted a caller with two inlined levels and edited only its leaf.~%")
          (format t "The running loop exited within two increments. The saved caller now returns 1.~%")))
      (stack-wasm:redefine-fields
       app "(func $leaf (param i32) (result i32) local.get 0 i32.const 2 i32.sub)")
      (dotimes (k 24)
        (assert (equal '(512) (stack-wasm:invoke app saved '(1024) :fuel 20000))))
      (let ((before (calls)))
        (assert (equal '(512) (stack-wasm:invoke app saved '(1024) :fuel 20000)))
        (assert (> (calls) before))
        (format t "A second edit returned 512 and the new definition ran inline.~%")))))

(defun check-many-edits ()
  "A saved caller must see edits even after more than 64 changes."
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier :compiled))
         (app (stack-wasm:instantiate
               engine (stack-wasm:read-wat
                       "(module
                          (func $leaf (param i32) (result i32) local.get 0)
                          (func (export \"sum\") (param i32) (result i32) (local i32)
                            loop
                              local.get 1 local.get 0 call $leaf i32.add local.set 1
                              local.get 0 i32.const 1 i32.sub local.tee 0 br_if 0
                            end local.get 1))")))
         (saved (stack-wasm:instance-export app "sum")))
    (assert (equal '(2080) (stack-wasm:invoke app saved '(64))))
    (loop for revision from 1 to 80 do
      (stack-wasm:redefine-fields
       app (format nil "(func $leaf (param i32) (result i32) local.get 0 i32.const ~D i32.add)"
                   revision))
      (dotimes (k 2)
        (assert (equal (list (+ 2080 (* 64 revision)))
                       (stack-wasm:invoke app saved '(64) :fuel 2000)))))
    (let ((stats (wasm-backend-lisp:execution-statistics engine)))
      (if (getf stats :cached-compilations)
          (progn
            (assert (<= 0 (getf stats :cached-compilations) 64))
            (let ((before (getf stats :inlined-calls)))
              (assert (equal '(50805000) (stack-wasm:invoke app saved '(10000))))
              (assert (> (getf (wasm-backend-lisp:execution-statistics engine) :inlined-calls)
                         before))))
          (assert (<= 1 (getf stats :compilations) 64)))
      (assert (plusp (getf stats :inlined-calls)))
      (format t "80 edits reached the saved caller with ~D total compilations.~%"
              (getf stats :compilations)))))

(defun check-running-edit ()
  "Change a leaf from another thread without interrupting the caller."
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier :compiled))
         (app (stack-wasm:instantiate
               engine (stack-wasm:read-wat
                       "(module
                          (func $leaf (param i32) (result i32) local.get 0)
                          (func $mid (param i32) (result i32) local.get 0 call $leaf)
                          (func (export \"go\") (param i32) (result i32) (local i32)
                            loop
                              local.get 1 i32.const 1 i32.add local.set 1
                              local.get 0 call $mid br_if 0
                            end local.get 1))")))
         (saved (stack-wasm:instance-export app "go")))
    (flet ((calls () (getf (wasm-backend-lisp:execution-statistics engine) :inlined-calls 0)))
      (dotimes (k 12)
        (let* ((before (calls))
               (worker (concurrency-protocol:make-thread
                        (lambda ()
                          (handler-case (stack-wasm:invoke app saved '(1) :fuel 200000000)
                            (error (e) e)))
                        :name "Live Wasm direct calls"))
               (observed (loop repeat 2000 thereis (> (calls) before) do (sleep 0.001))))
          ;; Always install the exit condition and join before asserting.
          (stack-wasm:redefine-fields app "(func $leaf (param i32) (result i32) i32.const 0)")
          (let ((answer (concurrency-protocol:join-thread worker :timeout 10)))
            (assert (and observed (consp answer) (plusp (first answer))))
            (assert (equal '(1) (stack-wasm:invoke app saved '(1) :fuel 100))))
          (stack-wasm:redefine-fields app "(func $leaf (param i32) (result i32) local.get 0)")))
      (format t "12 running callers saw cross-thread edits without a debugger stop.~%"))))

(run)

(check-many-edits)

(check-running-edit)
