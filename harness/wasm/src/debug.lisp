(in-package #:harness-demos-wasm)

;;; 9. The debugger: wasm-protocol 0.5.0's stops, frames and restarts on
;;; wasm-backend-lisp 0.2.0 (wasm-backend-lisp#2). Fix and continue, a retry
;;; after growing memory, stepping across a call, and an interrupt from another
;;; thread (concurrency-protocol).

(defparameter *debug-wat*
  "(module
  (memory (export \"mem\") 1)
  (func $avg (export \"avg\") (param $sum i32) (param $n i32) (result i32)
    (i32.div_s (local.get $sum) (local.get $n)))
  (func $report (export \"report\") (param $total i32) (param $count i32) (result i32) (local $scaled i32)
    (local.set $scaled (i32.mul (local.get $total) (i32.const 10)))
    (i32.add (i32.const 1000) (call $avg (local.get $scaled) (local.get $count))))
  (func $peek (export \"peek\") (param $addr i32) (result i32)
    (i32.load (local.get $addr)))
  (func $sq (param $x i32) (result i32)
    (i32.mul (local.get $x) (local.get $x)))
  (func $main (export \"main\") (param $n i32) (result i32)
    (call $sq (local.get $n))
    (i32.const 1)
    (i32.add))
  (func $spin (export \"spin\") (result i32) (local $i i32)
    (loop $l
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))
    (i32.const 0)))")

(defparameter *fixed-avg*
  "(func $avg (param $sum i32) (param $n i32) (result i32)
  (if (result i32) (i32.eqz (local.get $n))
    (then (i32.const 0))
    (else (i32.div_s (local.get $sum) (local.get $n)))))")

(defvar *outer-restarts* '()
  "The restarts in place before the wasm call (the toplevel's ABORT, CONTINUE, ...).")

(defun stop-restarts (c)
  "Names of the restarts the stop C offers, innermost first: those the engine
established, not the ones around the call."
  (loop for r in (compute-restarts c)
        unless (member r *outer-restarts*)
          collect (restart-name r)))

(defun named-locals (frame)
  "FRAME's locals as (name . value), params first."
  (mapcar #'cons (stack-wasm:frame-local-names frame) (stack-wasm:frame-locals frame)))

(defun demo-fix-and-continue (instance)
  (format t "~&  Fix and continue: report(5, 0) calls avg(50, 0), which divides by zero.~%")
  (let* ((cell (stack-wasm:instance-export instance "avg"))
         seen
         (result
           (handler-bind ((stack-wasm:wasm-trap
                            (lambda (c)
                              (let* ((frames (stack-wasm:call-frames (stack-wasm:wasm-stop-call c)))
                                     (frame (first frames)))
                                (format t "    ~a~%" c)
                                (check "restarts offered" (stop-restarts c)
                                       '(stack-wasm:retry-instruction use-value
                                         stack-wasm:restart-frame stack-wasm:return-from-frame))
                                (check "backtrace (call-frames, innermost first)"
                                       (mapcar #'stack-wasm:frame-description frames)
                                       '("func 0 $avg, i32.div_s (body 2)" "func 1 $report, call (body 7)"))
                                (check "avg's locals by name" (named-locals frame) '(("sum" . 50) ("n" . 0)))
                                (check "report's locals by name" (named-locals (second frames))
                                       '(("total" . 5) ("count" . 0) ("scaled" . 50)))
                                (check "avg's operands" (stack-wasm:frame-operands frame) '(50 0))
                                (check "eval-in-frame (i32.mul (local.get $sum) (i32.const 2))"
                                       (stack-wasm:eval-in-frame frame "(i32.mul (local.get $sum) (i32.const 2))")
                                       '(100))
                                (format t "    redefine-fields with the fixed $avg:~%")
                                (indented *fixed-avg*)
                                (stack-wasm:redefine-fields (stack-wasm:frame-instance frame) *fixed-avg*)
                                (setf seen (stack-wasm:frame-live-p frame))
                                (format t "    restart-frame on ~a~%" (stack-wasm:frame-description frame))
                                (stack-wasm:restart-frame frame c)))))
             (stack-wasm:invoke instance "report" '(5 0)))))
    (check "avg's frame still live after the redefinition" seen t)
    (check "report(5, 0) finishes: 1000 + the fixed avg(50, 0)" result '(1000))
    (check "the export avg is the same cell (EQ) before and after"
           (eq cell (stack-wasm:instance-export instance "avg")) t)
    (check "avg(10, 0) and avg(10, 2) now" (list (stack-wasm:invoke instance "avg" '(10 0))
                                                (stack-wasm:invoke instance "avg" '(10 2)))
           '((0) (5)))))

(defun demo-retry (instance)
  (format t "~&~%  Retry an instruction after a fix: peek(70000) reads past the one page of memory.~%")
  (let* ((mem (stack-wasm:instance-export instance "mem"))
         (result
           (handler-bind ((stack-wasm:wasm-memory-out-of-bounds
                            (lambda (c)
                              (format t "    ~a~%" c)
                              (format t "    memory-grow by 1 page (old size ~a), write 42 at 70000, retry-instruction~%"
                                      (stack-wasm:memory-grow mem 1))
                              (stack-wasm:memory-write mem 70000 (coerce #(42 0 0 0) '(vector (unsigned-byte 8))))
                              (stack-wasm:retry-instruction c))))
             (stack-wasm:invoke instance "peek" '(70000)))))
    (check "peek(70000): the load runs again in the grown memory" result '(42))
    (check "memory size, pages" (stack-wasm:memory-size mem) 2)))

(defun demo-step (instance)
  (format t "~&~%  Stepping: main(3) = sq(3) + 1, invoke :step t; the handler picks each step.~%")
  (let* ((actions (list 'stack-wasm:step-over 'stack-wasm:step-into 'stack-wasm:step-over
                        'stack-wasm:step-out 'stack-wasm:step-over 'continue))
         (stops '())
         (result
           (handler-bind ((stack-wasm:wasm-stepped
                            (lambda (c)
                              (let ((where (stack-wasm:frame-description
                                            (first (stack-wasm:call-frames (stack-wasm:wasm-stop-call c)))))
                                    (action (or (pop actions) 'continue)))
                                (format t "    ~a  -> ~(~a~)~%" where action)
                                (push (list where action) stops)
                                (invoke-restart (find-restart action c))))))
             (stack-wasm:invoke instance "main" '(3) :step t))))
    (check "the stops and the step taken at each" (reverse stops)
           '(("func 4 $main, local.get (body 0)" stack-wasm:step-over)
             ("func 4 $main, call (body 1)" stack-wasm:step-into)
             ("func 3 $sq, local.get (body 0)" stack-wasm:step-over)
             ("func 3 $sq, local.get (body 1)" stack-wasm:step-out)
             ("func 4 $main, i32.const (body 2)" stack-wasm:step-over)
             ("func 4 $main, i32.add (body 3)" continue)))
    (check "main(3)" result '(10))))

(defun demo-interrupt (engine instance)
  (format t "~&~%  Interrupt: spin() loops forever in another thread (:fuel 10^9 as a hang guard).~%")
  (let* ((stopped (concurrency-protocol:make-semaphore))
         (resume (concurrency-protocol:make-semaphore))
         (lines '())
         (counts '())
         (worker
           (concurrency-protocol:make-thread
            (lambda ()
              (block run
                (let ((stops 0)
                      (*outer-restarts* (compute-restarts)))
                  (handler-bind ((stack-wasm:wasm-interrupted
                                   (lambda (c)
                                     (let ((frame (first (stack-wasm:call-frames (stack-wasm:wasm-stop-call c)))))
                                       (push (format nil "stop ~d: ~a, $i = ~d, restarts ~(~{~a~^ ~}~)"
                                                     (incf stops) (stack-wasm:frame-description frame)
                                                     (stack-wasm:frame-local frame "i") (stop-restarts c))
                                             lines)
                                       (push (stack-wasm:frame-local frame "i") counts)
                                       (cond ((= stops 1)
                                              (concurrency-protocol:signal-semaphore stopped)
                                              (concurrency-protocol:wait-on-semaphore resume :timeout 20)
                                              (continue c))
                                             (t
                                              ;; abort-style: leave the call by a non-local exit
                                              (return-from run (list :unwound stops))))))))
                    (list :returned (stack-wasm:invoke instance "spin" '() :fuel 1000000000))))))
            :name "spin"))
         (call (loop repeat 1000
                     thereis (first (stack-wasm:engine-calls engine))
                     do (sleep 0.01))))
    (check "engine-calls finds the running call" (typep call 'stack-wasm:wasm-call) t)
    (check "interrupt-call" (and call (stack-wasm:interrupt-call call) t) t)
    (check "stopped" (concurrency-protocol:wait-on-semaphore stopped :timeout 20) t)
    (concurrency-protocol:signal-semaphore resume)
    ;; continued: interrupt again until the thread is done; the second stop unwinds
    (loop repeat 3000
          while (concurrency-protocol:thread-alive-p worker)
          do (stack-wasm:interrupt-call call)
             (sleep 0.01))
    (let ((outcome (handler-case (concurrency-protocol:join-thread worker :timeout 30)
                     (concurrency-protocol:join-timeout () :timeout))))
      (dolist (line (reverse lines))
        (format t "    ~a~%" line))
      (check "the loop ran on between the two stops ($i grew)"
             (and (= 2 (length counts)) (> (first counts) (second counts) 0)) t)
      (check "the thread's result: unwound at the second stop" outcome '(:unwound 2))
      (check "engine-calls after" (stack-wasm:engine-calls engine) '())
      (check "interrupt-call of the finished call" (stack-wasm:interrupt-call call) nil))))

(defun demo-debug ()
  (section "9. Fix and continue: the debugger")
  (format t "  wasm-protocol ~a, wasm-backend-lisp ~a~%"
          (asdf:component-version (asdf:find-system "wasm-protocol"))
          (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
  (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine))
         (instance (stack-wasm:instantiate engine (stack-wasm:read-wat *debug-wat*)))
         (*outer-restarts* (compute-restarts)))
    (check "capabilities" (stack-wasm:engine-capabilities engine) '(:fuel :live-frames :step :interrupt :redefine :snapshot))
    (demo-fix-and-continue instance)
    (demo-retry instance)
    (demo-step instance)
    (demo-interrupt engine instance)
    (check "a plain invoke afterwards: report(7, 2)" (stack-wasm:invoke instance "report" '(7 2)) '(1035))))
