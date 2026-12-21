;;; Interrupt an active generated loop and restart its frame with a new body.
(require :asdf)
(asdf:load-system "wasm-backend-lisp")
(asdf:load-system "concurrency-protocol")

(defpackage #:harness-demos-wasm/interrupt-loop (:use #:cl))
(in-package #:harness-demos-wasm/interrupt-loop)

(defun prepare-loop (wat tier)
  (let ((module (stack-wasm:read-wat wat)))
    (if (eq tier :compact)
        (wasm-backend-lisp:compact-module
         (stack-wasm:read-wasm (stack-wasm:write-wasm module) :compact t))
        module)))

(defun compare-nested-exits (tier)
  "Keep operands live across two IF labels. Compare at every instruction
budget, including partial iterations and failed memory accesses."
  (let* ((wat "(module
            (memory (export \"m\") 1 1)
            (func (export \"k\") (param $p i32) (param $n i32) (result i32) (local $a i32)
              loop
                local.get $a
                local.get $n i32.const 1 i32.and
                if
                  i32.const 13
                  local.get $n i32.const 2 i32.and
                  if
                    local.get $p local.get $n i32.store offset=2 align=1
                  else
                    local.get $p i32.load8_u offset=1 local.set $a
                  end
                  local.get $a i32.add local.set $a
                else
                  local.get $p local.get $n i32.store8
                end
                local.get $a i32.add local.set $a
                local.get $p i32.const 1 i32.add local.set $p
                local.get $n i32.const 1 i32.sub local.tee $n br_if 0
              end local.get $a))")
         (e (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
         (a (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine) (stack-wasm:read-wat wat)))
         (b (stack-wasm:instantiate e (prepare-loop wat tier)))
         (init (make-array 64 :element-type '(unsigned-byte 8) :initial-element 137))
         (count 0))
    (flet ((observe (i p fuel)
             (let ((mem (stack-wasm:instance-export i "m")))
               (stack-wasm:memory-write mem 65472 init)
               (list (handler-case (stack-wasm:invoke i "k" (list p 19) :fuel fuel)
                       (stack-wasm:wasm-fuel-exhausted (x) (list :fuel (stack-wasm:wasm-trap-path x)))
                       (stack-wasm:wasm-memory-out-of-bounds (x) (list :oob (stack-wasm:wasm-trap-path x))))
                     (stack-wasm:memory-read mem 65472 64)))))
      (observe b 65472 10000)
      (loop for p in '(65472 65514 65520 65527 65531 65532 65534 65535)
            do (loop for fuel from 0 to 500
                     do (assert (equalp (observe a p fuel) (observe b p fuel)))
                        (incf count)))
      (assert (plusp (getf (wasm-backend-lisp:execution-statistics e) (if (eq tier :compact) :compact-dispatches :loop-iterations))))
      (format t "~A ~D nested-branch comparisons passed for outcomes, trap paths and memory.~%" tier count))))

(defun run (tier &optional nested)
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine :execution-tier tier))
         (app (stack-wasm:instantiate engine
                                      (prepare-loop
                                       (if nested
                                           "(module
                        (memory (export \"mem\") 1)
                        (func $work (export \"work\") (param $n i32) (result i32)
                              (local $i i32) (local $j i32)
                          block
                            loop
                              i32.const 8 local.set $j
                              loop
                                local.get $n i32.eqz br_if 2
                                local.get $i i32.const 1 i32.add local.set $i
                                i32.const 0 local.get $i i32.store
                                local.get $n i32.const 1 i32.sub local.set $n
                                local.get $j i32.const 1 i32.sub local.tee $j br_if 0
                              end
                              local.get $n br_if 0
                            end
                          end local.get $i))"
                                           "(module
                    (memory (export \"mem\") 1)
                    (func $work (export \"work\") (param $n i32) (result i32) (local $i i32)
                      loop
                        local.get $i i32.const 1 i32.add local.set $i
                        i32.const 0 local.get $i i32.store
                        local.get $n i32.const 1 i32.sub local.tee $n br_if 0
                      end local.get $i))") tier)))
         (saved (stack-wasm:instance-export app "work"))
         (mem (stack-wasm:instance-export app "mem")))
    (flet ((iterations ()
             (if (eq tier :compact)
                 ;; Direct dispatch counts are committed at call exit. Wait for
                 ;; a store to the second word byte before interrupting instead.
                 (aref (stack-wasm:memory-read mem 1 1) 0)
                 (getf (wasm-backend-lisp:execution-statistics engine) (if nested :nested-region-runs :loop-iterations) 0))))
      (dotimes (k 32)
        (assert (equal '(512) (stack-wasm:invoke app saved '(512)))))
      (stack-wasm:memory-write mem 0 (make-array 4 :element-type '(unsigned-byte 8) :initial-element 0))
      (let* ((before (iterations))
             (worker
               (concurrency-protocol:make-thread
                (lambda ()
                  (handler-bind
                      ((stack-wasm:wasm-interrupted
                         (lambda (stop)
                           (let* ((frame (first (stack-wasm:call-frames (stack-wasm:wasm-stop-call stop))))
                                  (n (stack-wasm:frame-local frame "i"))
                                  (bytes (stack-wasm:memory-read mem 0 4))
                                  (stored (loop for v across bytes for shift from 0 by 8
                                                sum (ash v shift))))
                             (assert (plusp n))
                             (assert (or (= stored n) (= stored (1- n))))
                             (assert (equal (list n) (stack-wasm:eval-in-frame frame "(local.get $i)")))
                             (stack-wasm:redefine-fields app
                                                         "(func $work (param $n i32) (result i32)
                                  local.get $n i32.const 7 i32.add)")
                             (assert (stack-wasm:frame-live-p frame))
                             (stack-wasm:restart-frame frame stop)))))
                    (stack-wasm:invoke app saved '(500000000) :fuel 1000000000)))
                :name "Wasm loop REPL"))
             (call (loop repeat 2000
                         for active = (first (stack-wasm:engine-calls engine))
                         when (and active (> (iterations) before)) return active
                         do (sleep 0.001))))
        ;; Fuel bounds the worker even if another thread never gets to run.
        (let ((target (or call (first (stack-wasm:engine-calls engine)))))
          (when target (stack-wasm:interrupt-call target)))
        (let ((answer (concurrency-protocol:join-thread worker :timeout 30)))
          (assert call)
          (when (eq tier :compiled) (assert (> (iterations) before)))
          (assert (equal answer '(500000007)))
          (assert (eq saved (stack-wasm:instance-export app "work")))
          (assert (equal '(10) (stack-wasm:invoke app saved '(3))))
          (assert (null (stack-wasm:engine-calls engine)))
          (format t "Interrupted ~A ~:[memory loop~;nested region~]. Frame and memory agreed.~%" tier nested)
          (format t "Restarted with original argument. Saved export now returns 10 for 3.~%"))))))

(run :compiled)

(when (getf (wasm-backend-lisp:execution-statistics (make-instance 'wasm-backend-lisp:lisp-engine))
            :nested-region-runs)
  (run :compiled t))

(compare-nested-exits :compiled)

(run :compact t)
(compare-nested-exits :compact)
