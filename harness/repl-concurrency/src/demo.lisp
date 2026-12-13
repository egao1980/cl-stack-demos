(in-package #:harness-demos-repl-concurrency)

;;;; repl-protocol 0.11.0 (#60): one connection, calls from several threads.

(defvar *checks* 0)
(defvar *failures* '())
(defvar *start* 0)

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun ms ()
  (round (* 1000 (- (get-internal-real-time) *start*)) internal-time-units-per-second))

(defun check (label ok)
  (incf *checks*)
  (unless ok (push label *failures*))
  (out "  ~:[MISMATCH~;ok~]: ~a~%" ok label)
  ok)

(defun banner (title)
  (out "~%== ~a~%" title)
  (setf *start* (get-internal-real-time)))

(defun in-threads (count function)
  "FUNCTION of 0 … COUNT-1, each in its own thread, all at once. → their values, in order."
  (let ((threads (loop for i below count
                       collect (let ((i i))
                                 (bt2:make-thread (lambda () (funcall function i))
                                                  :name (format nil "caller ~d" i))))))
    (mapcar #'bt2:join-thread threads)))

(defun text (result)
  (cond ((and (typep result 'eval-result) (eval-result-aborted-p result))
         (format nil "aborted~@[: ~a~]" (eval-result-reason result)))
        ((typep result 'eval-result)
         (format nil "values ~s output ~s" (eval-result-values result)
                 (string-right-trim '(#\Newline) (eval-result-output result))))
        (t (princ-to-string result))))

(defun abort-index (state)
  (or (position-if (lambda (r) (search "ABORT" (string (restart-info-name r)) :test #'char-equal))
                   (debugger-state-restarts state))
      0))

(defun evals-at-once (conn count code-of value-of output-of)
  "COUNT threads evaluate at once on CONN; print and check what each got."
  (let ((results (in-threads count (lambda (i)
                                     (let ((r (repl-eval conn (funcall code-of i))))
                                       (list i (ms) r))))))
    (loop for (i at r) in results
          do (out "  caller ~d (~4d ms): ~a~%" i at (text r)))
    (check (format nil "~d callers, each its own value and output" count)
           (loop for (i nil r) in results
                 always (and (typep r 'eval-result)
                             (equal (eval-result-values r) (list (funcall value-of i)))
                             (equal (string-trim '(#\Newline) (eval-result-output r)) (funcall output-of i)))))))

;;; 1. Swank: side by side

(defun swank-section (conn)
  (banner "1. A Lisp image (Swank): calls run side by side")
  (out "  (repl-concurrent-p conn) => ~s~%" (repl-concurrent-p conn))
  (evals-at-once conn 8
                 (lambda (i) (format nil "(progn (sleep 0.5) (princ \"caller ~d\") (* ~d 7))" i i))
                 (lambda (i) (format nil "~d" (* i 7)))
                 (lambda (i) (format nil "caller ~d" i)))
  (check "8 evaluations of 0.5 s each took about 0.5 s, not 4 s" (< (ms) 2500))
  (setf *start* (get-internal-real-time))
  (let* ((slow (bt2:make-thread (lambda () (repl-eval conn "(progn (sleep 2) :slow-done)"))))
         (described (progn (sleep 0.2) (repl-describe conn "car")))
         (at (ms)))
    (out "  while a 2 s evaluation runs, repl-describe \"car\" answers at ~d ms: ~a…~%"
         at (subseq described 0 (min 40 (or (position #\Newline described) (length described)))))
    (check "describe did not wait for the slow evaluation" (< at 1500))
    (out "  the slow evaluation: ~a~%" (text (bt2:join-thread slow)))))

;;; 2. Debugger calls take turns

(defun restarts-section (conn)
  (banner "2. Four errors at once, then four ABORTs at once")
  (let ((stops (in-threads 4 (lambda (i) (repl-eval conn (format nil "(error \"boom ~d\")" i))))))
    (out "  four callers got: ~{~a~^, ~}~%"
         (mapcar (lambda (s) (if (typep s 'debugger-state) (debugger-state-condition s) (text s))) stops))
    (out "  (length (repl-debugger-states conn)) => ~d~%" (length (repl-debugger-states conn)))
    (let ((outcomes (in-threads 4 (lambda (i)
                                    (declare (ignore i))
                                    (handler-case
                                        (let ((state (repl-debugger-state conn)))
                                          (text (repl-invoke-restart conn (abort-index state))))
                                      (repl-error (e) (format nil "~a" e)))))))
      (loop for o in outcomes for i from 0
            do (out "  restart ~d: ~a~%" i o))
      (out "  stops left: ~d~%" (length (repl-debugger-states conn)))
      (check "each ABORT left one stop, none got a stray reply"
             (and (null (repl-debugger-states conn))
                  (every (lambda (o) (search "aborted" o :test #'char-equal)) outcomes))))))

;;; 3. Node: one at a time

(defun node-section (conn)
  (banner "3. Node.js (CDP): calls take turns")
  (out "  (repl-concurrent-p conn) => ~s  ; CDP console events carry no request id~%"
       (repl-concurrent-p conn))
  (evals-at-once conn 6
                 (lambda (i) (format nil "console.log('caller ~d'); ~d * 7" i i))
                 (lambda (i) (format nil "~d" (* i 7)))
                 (lambda (i) (format nil "caller ~d" i))))

;;; 4. Failure path: no turn in time

(defun busy-section (conn)
  (banner "4. Failure path: a call that cannot get its turn")
  (let ((slow (bt2:make-thread
               (lambda () (repl-eval conn "const t0 = Date.now(); while (Date.now() - t0 < 3000) {}; 'busy-done'")))))
    (sleep 0.3)
    (let ((seen nil))
      (let ((answer
              (handler-bind ((repl-timeout
                               (lambda (c)
                                 (out "  ~d ms: ~a~%  restarts: ~{~a~^, ~}~%" (ms) c
                                      (mapcar #'restart-name (compute-restarts c)))
                                 (setf seen t)
                                 (out "  invoking KEEP-WAITING~%")
                                 (invoke-restart (find-restart 'keep-waiting c)))))
                (let ((*repl-timeout* 0.5))
                  (repl-describe conn "JSON.stringify")))))
        (out "  ~d ms: repl-describe answered: ~a~%" (ms)
             (subseq answer 0 (min 50 (or (position #\Newline answer) (length answer)))))
        (check "REPL-TIMEOUT with KEEP-WAITING, then the answer once the turn came" seen)))
    (out "  the busy evaluation: ~a~%" (text (bt2:join-thread slow)))))

;;; 5. Python

(defun python-section (conn)
  (banner "5. Python: a stop beside other evaluations")
  (out "  (repl-concurrent-p conn) => ~s~%" (repl-concurrent-p conn))
  (let ((results (in-threads 4 (lambda (i)
                                 (repl-eval conn (if (zerop i)
                                                     "1 / 0"
                                                     (format nil "print('caller ~d')~%~d * 7" i i)))))))
    (loop for r in results for i from 0
          do (out "  caller ~d: ~a~%" i (text r)))
    (check "the stop belongs to caller 0, the others got their values"
           (and (typep (first results) 'debugger-state)
                (loop for r in (rest results) for i from 1
                      always (and (typep r 'eval-result)
                                  (equal (eval-result-values r) (list (format nil "~d" (* i 7))))))))
    (out "  backtrace of the stop: ~{~a~^ | ~}~%"
         (mapcar #'frame-info-description (repl-backtrace conn :end 2)))
    (out "  ABORT: ~a~%" (text (repl-invoke-restart conn (abort-index (first results)))))))

(defun run-demos ()
  "Run every section. → true when every check passed."
  (process-backend-uiop:use-uiop-process-backend)
  (setf *checks* 0 *failures* '())
  (let ((*print-pretty* nil))
    (out "~{~a~^, ~}~%"
         (loop for s in '("repl-protocol" "repl-backend-swank" "repl-backend-python" "repl-backend-cdp")
               collect (format nil "~a ~a" s (asdf:component-version (asdf:find-system s)))))
    (flet ((with-session (backend fn)
             (let ((conn (repl-spawn backend)))
               (unwind-protect (funcall fn conn)
                 (repl-disconnect conn :kill t)))))
      (with-session (repl-backend-swank:make-swank-backend)
        (lambda (conn) (swank-section conn) (restarts-section conn)))
      (with-session (repl-backend-cdp:make-cdp-backend)
        (lambda (conn) (node-section conn) (busy-section conn)))
      (with-session (repl-backend-python:make-python-backend)
        #'python-section))
    (out "~%repl-concurrency demo: ~d checks, ~d mismatches~{~%  MISMATCH: ~a~}~%"
         *checks* (length *failures*) (reverse *failures*))
    (null *failures*)))
