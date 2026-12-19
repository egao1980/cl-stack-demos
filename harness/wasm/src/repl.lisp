(in-package #:harness-demos-wasm)

;;; 10. The REPL: repl-backend-wasm 0.1.0 (cl-stack#981) drives a live wasm
;;; instance through repl-protocol only, the way a harness whose replies are
;;; annotated WAT would: define, run, redefine, trap, look at frames, fix and
;;; continue, step, interrupt.

(defun show-result (r)
  "One line for an eval-result or a debugger-state."
  (typecase r
    (stack-repl:eval-result
     (if (stack-repl:eval-result-aborted-p r)
         (format nil "aborted: ~a" (stack-repl:eval-result-reason r))
         (format nil "~{~a~^ ~}~@[  output ~s~]" (stack-repl:eval-result-values r)
                 (let ((o (stack-repl:eval-result-output r))) (and (plusp (length o)) o)))))
    (stack-repl:debugger-state
     (format nil "STOP level ~d: ~a~%      restarts: ~{~a~^ ~}"
             (stack-repl:debugger-state-level r) (stack-repl:debugger-state-condition r)
             (mapcar #'stack-repl:restart-info-name (stack-repl:debugger-state-restarts r))))
    (t (princ-to-string r))))

(defun repl-in (w input &rest keys)
  "Print INPUT as typed, evaluate it, print the outcome. Returns the outcome."
  (format t "~&  wasm> ")
  (with-input-from-string (in input)
    (loop for line = (read-line in nil) for first = t then nil
          while line do (format t "~:[~&        ~;~]~a~%" first line)))
  (let ((r (apply #'stack-repl:repl-eval w input keys)))
    (format t "    => ~a~%" (show-result r))
    r))

(defun restart-no (state name)
  (stack-repl:restart-info-index
   (find name (stack-repl:debugger-state-restarts state)
         :key (lambda (r) (string (stack-repl:restart-info-name r))) :test #'string-equal)))

(defun values-of (r)
  (and (typep r 'stack-repl:eval-result) (not (stack-repl:eval-result-aborted-p r))
       (stack-repl:eval-result-values r)))

(defun demo-repl ()
  (section (format nil "10. The REPL: repl-backend-wasm ~a through repl-protocol"
                   (asdf:component-version (asdf:find-system "repl-backend-wasm"))))
  (let ((w (stack-repl:repl-spawn
            (repl-backend-wasm:make-wasm-backend
             :module "(module (import \"env\" \"print\" (func $print (param i32))))"
             :imports `(("env" . (("print" . ,(stack-wasm:make-host-function
                                              '((:i32) ())
                                              (lambda (x) (format t "~d" x) (values))
                                              :name "print")))))))))
    (unwind-protect
         (progn
           (check "capabilities" (stack-repl:repl-capabilities w)
                  '(:eval :output :interrupt :compile-string :compiler-notes :redefine-function
                    :patch-live-frame :break-on-error :backtrace :frame-locals :eval-in-frame :step
                    :restart-arguments :restart-frame :return-from-frame :describe :documentation
                    :arglist :completions :apropos :macroexpand))
           (format t "~&~% Define in annotated WAT; comments stay with the field:~%")
           (check "define" (values-of (repl-in w ";;@think 1: mean of two numbers
(func $avg (export \"avg\") (param $sum i32) (param $n i32) (result i32)
  (i32.div_s (local.get $sum) (local.get $n)))"))
                  '("added func 1 $avg" "added export \"avg\""))
           (check "documentation" (stack-repl:repl-documentation w "$avg") "@think 1: mean of two numbers")
           (check "arglist" (stack-repl:repl-arglist w "$avg") "(param $sum i32) (param $n i32) (result i32)")
           (format t "~&~% Bare instructions run as $repl:<results>; values print as WAT:~%")
           (check "run" (values-of (repl-in w "(call $avg (i32.const 10) (i32.const 4))")) '("(i32.const 2)"))
           (check "flat, two results" (values-of (repl-in w "i32.const 6 i32.const 7 i32.mul (i64.const -1)"))
                  '("(i32.const 42)" "(i64.const -1)"))
           (check "output of a host import"
                  (stack-repl:eval-result-output (repl-in w "(call $print (i32.const 2026))")) "2026")
           (check "refused: needs operands"
                  (stack-repl:eval-result-reason (repl-in w "i32.add"))
                  "instructions take operands: [i32 i32]")
           (format t "~&~% A trap stops with live frames:~%")
           (let ((stop (repl-in w "(call $avg (i32.const 10) (i32.const 0))")))
             (check "stopped" (typep stop 'stack-repl:debugger-state) t)
             (check "backtrace" (mapcar #'stack-repl:frame-info-description (stack-repl:repl-backtrace w))
                    '("func 1 $avg, i32.div_s (body 2)" "func 2 $repl:i32, call (body 2)"))
             (check "locals of frame 0"
                    (mapcar (lambda (l) (list (stack-repl:frame-local-name l) (stack-repl:frame-local-value l)))
                            (stack-repl:repl-frame-locals w 0))
                    '(("$sum" "(i32.const 10)") ("$n" "(i32.const 0)")))
             (check "eval in frame 0" (stack-repl:repl-eval-in-frame w 0 "(i32.mul (local.get $sum) (i32.const 3))")
                    "(i32.const 30)")
             (format t "~&~% Fix and continue: redefine while stopped, restart the frame:~%")
             (check "redefine" (values-of (repl-in w "(func $avg (param $sum i32) (param $n i32) (result i32)
  (if (result i32) (i32.eqz (local.get $n)) (then (i32.const 0))
    (else (i32.div_s (local.get $sum) (local.get $n)))))"))
                    '("redefined func 1 $avg"))
             (check "restart frame 0" (values-of (stack-repl:repl-restart-frame w 0)) '("(i32.const 0)")))
           (format t "~&~% A failure path with a restart: USE-VALUE at a memory trap:~%")
           (repl-in w "(memory 0) (func $peek (param $a i32) (result i32) (i32.load (local.get $a)))")
           (let ((stop (repl-in w "(call $peek (i32.const 8))")))
             (check "use-value 7" (values-of (stack-repl:repl-invoke-restart w (restart-no stop "USE-VALUE")
                                                                       :arguments '("(i32.const 7)")))
                    '("(i32.const 7)")))
           (let ((stop (repl-in w "(call $peek (i32.const 8))")))
             (check "grow, then retry" (values-of (repl-in w "(memory.grow (i32.const 1))")) '("(i32.const 0)"))
             (check "retry-instruction" (values-of (stack-repl:repl-invoke-restart w (restart-no stop "RETRY-INSTRUCTION")))
                    '("(i32.const 0)")))
           (format t "~&~% Step with ;;@step:~%")
           (let ((r (repl-in w ";;@step
(call $avg (i32.const 9) (i32.const 3))")))
             (loop for i from 1 to 10
                   while (typep r 'stack-repl:debugger-state)
                   do (format t "    step ~d: ~a~%" i (stack-repl:frame-info-description
                                                       (first (stack-repl:repl-backtrace w))))
                      (setf r (stack-repl:repl-step w 0 :mode (if (< i 4) :into :out))))
             (check "stepped to the end" (values-of r) '("(i32.const 3)")))
           (format t "~&~% Interrupt an endless loop (repl-timeout, INTERRUPT restart):~%")
           (let ((stop (handler-bind ((stack-repl:repl-timeout
                                        (lambda (c) (invoke-restart (find-restart 'stack-repl:interrupt c)))))
                         (repl-in w "(loop $forever (br $forever))" :timeout 0.5))))
             (check "interrupted" (and (typep stop 'stack-repl:debugger-state)
                                       (search "interrupted" (stack-repl:debugger-state-condition stop)))
                    0)
             (check "abort" (stack-repl:eval-result-aborted-p
                             (stack-repl:repl-invoke-restart w (restart-no stop "ABORT")))
                    t))
           (check "the session goes on" (values-of (repl-in w "(call $avg (i32.const 8) (i32.const 0))"))
                  '("(i32.const 0)")))
      (stack-repl:repl-disconnect w))))
