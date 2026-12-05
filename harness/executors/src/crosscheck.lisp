;;;; Section 12: the same scenarios on cl-stack-executors and on Python
;;;; concurrent.futures (python/futures_scenarios.py), compared fact by fact.
;;;; Then RUN-DEMOS.

(in-package #:harness-demos-executors)

(defun fmt (value)
  "VALUE as the Python script prints it."
  (cond ((eq value t) "t")
        ((null value) "nil")
        ((stringp value) value)
        ((floatp value) (format nil "~,1f" value))
        ((listp value) (format nil "(~{~a~^ ~})" (mapcar #'fmt value)))
        (t (string-downcase (princ-to-string value)))))

(defvar *facts* '())

(defun fact (key value)
  (push (cons key (fmt value)) *facts*))

(defun lisp-facts ()
  (let ((*facts* '()))
    ;; parallel
    (let ((t0 (clock)) (starts (make-recorder)))
      (with-pool (pool :workers 4)
        (let ((fs (loop for i below 8
                        collect (let ((i i))
                                  (ex:executor-submit pool (lambda ()
                                                             (record starts (elapsed t0))
                                                             (sleep 0.2)
                                                             (* i i)))))))
          (fact "parallel.results" (mapcar #'ex:future-value fs))))
      (fact "parallel.waves" (length (remove-duplicates (mapcar #'tenths (recorded starts))
                                                        :test #'string=)))
      (fact "parallel.wall" (tenths (elapsed t0))))
    ;; as-completed
    (with-pool (pool :workers 4)
      (let ((fs (named-jobs pool nil (clock))) (order '()))
        (fact "as-completed.submit-order" '(a b c d))
        (ex:as-completed (lambda (f) (push (ex:future-value f) order)) fs)
        (fact "as-completed.order" (reverse order))))
    ;; error identity
    (with-pool (pool :workers 1)
      (let* ((err (make-condition 'boom :tag "boom"))
             (f (ex:executor-submit pool (lambda () (error err)))))
        (ex:wait-all (list f))
        (fact "error.state-failed" (eq (ex:future-state f) :failed))
        (fact "error.same-object" (eq err (handler-case (ex:future-value f) (boom (c) c))))
        (fact "error.exception-same" (eq err (ex:future-condition f)))))
    ;; timeout
    (let ((gate (make-gate)))
      (with-pool (pool :workers 1)
        (let ((f (ex:executor-submit pool (lambda () (gate-wait gate) 7))))
          (fact "timeout.signalled" (handler-case (progn (ex:future-value f :timeout 0.1) nil)
                                      (ex:future-timeout () t)))
          (fact "timeout.still-running" (eq (ex:future-state f) :running))
          (gate-open! gate)
          (fact "timeout.then-value" (ex:future-value f)))))
    ;; cancel
    (let ((gate (make-gate)))
      (with-pool (pool :workers 1)
        (let ((running (ex:executor-submit pool (lambda () (gate-wait gate) "r"))))
          (gate-await-arrivals gate 1)
          (let ((queued (ex:executor-submit pool (lambda () "q"))))
            (fact "cancel.queued" (ex:future-cancel queued))
            (fact "cancel.running" (ex:future-cancel running))
            (fact "cancel.queued-cancelled-p" (ex:future-cancelled-p queued))
            (fact "cancel.wait-on-cancelled"
                  (handler-case (progn (ex:future-value queued) "value")
                    (ex:future-cancelled () "cancelled-error")))
            (gate-open! gate)
            (fact "cancel.running-value" (ex:future-value running))
            (fact "cancel.done" (ex:future-cancel running))))))
    ;; callbacks
    (let ((gate (make-gate)) (seen (make-recorder)))
      (with-pool (pool :workers 1)
        (let ((f (ex:executor-submit pool (lambda () (gate-wait gate) 5))))
          (ex:future-add-done-callback
           f (lambda (fut) (record seen (format nil "before:~a" (ex:future-value fut)))))
          (let ((queued (ex:executor-submit pool (lambda () 6))))
            (ex:future-add-done-callback
             queued (lambda (fut) (record seen (format nil "cancelled:~a"
                                                       (fmt (ex:future-cancelled-p fut))))))
            (gate-await-arrivals gate 1)
            (ex:future-cancel queued))
          (gate-open! gate)
          (ex:future-value f)
          (sleep 0.05)
          (ex:future-add-done-callback
           f (lambda (fut) (record seen (format nil "after:~a" (ex:future-value fut)))))))
      (fact "callbacks.seen" (recorded seen)))
    ;; pmap
    (with-pool (pool :workers 4)
      (fact "map.order" (ex:pmap pool (lambda (s) (sleep s) s) '(0.3 0.1 0.2 0.0))))
    (let ((ran (make-recorder)))
      (with-pool (pool :workers 1)
        (fact "map.error"
              (handler-case (progn (ex:pmap pool (lambda (x)
                                                   (record ran x)
                                                   (when (= x 3) (error 'boom :tag "item 3"))
                                                   (sleep 0.1)
                                                   x)
                                            '(1 2 3 4 5 6))
                                   nil)
                (boom (c) (boom-tag c)))))
      (fact "map.ran" (recorded ran)))
    (with-pool (pool :workers 2)
      (let ((t0 (clock)))
        (fact "map.timeout" (handler-case (progn (ex:pmap pool (lambda (s) (sleep s))
                                                          '(0.1 0.1 0.5 0.5) :timeout 0.3)
                                                 nil)
                              (ex:future-timeout () t)))
        (fact "map.timeout-after" (tenths (elapsed t0)))))
    ;; wait
    (with-pool (pool :workers 3)
      (let ((fast (ex:executor-submit pool (sleeper 0.1 nil)))
            (slow (ex:executor-submit pool (sleeper 0.5 nil))))
        (fact "wait.first-completed"
              (multiple-value-call #'counts (ex:wait-all (list fast slow) :return-when :first-completed)))
        (let ((b (ex:executor-submit pool (lambda () (sleep 0.1) (error 'boom :tag "x"))))
              (s2 (ex:executor-submit pool (sleeper 0.6 nil))))
          (fact "wait.first-exception"
                (multiple-value-call #'counts (ex:wait-all (list b s2) :return-when :first-exception)))
          (let ((s3 (ex:executor-submit pool (sleeper 0.6 nil))))
            (fact "wait.timeout" (multiple-value-call #'counts (ex:wait-all (list s3) :timeout 0.1)))
            (fact "wait.all" (multiple-value-call #'counts
                               (ex:wait-all (list fast slow b s2 s3))))))))
    ;; shutdown
    (let* ((ran (make-recorder))
           (pool (ex:make-thread-pool :workers 1))
           (fs (loop for i below 4
                     collect (let ((i i))
                               (ex:executor-submit pool (lambda () (sleep 0.05) (record ran i)))))))
      (ex:executor-shutdown pool :wait t)
      (fact "shutdown.drain-ran" (sort (recorded ran) #'<))
      (fact "shutdown.drain-states" (mapcar (lambda (f) (if (eq (ex:future-state f) :done) "done" "x")) fs)))
    (let* ((gate (make-gate))
           (pool (ex:make-thread-pool :workers 1))
           (first (ex:executor-submit pool (lambda () (gate-wait gate) (sleep 0.2) "first"))))
      (gate-await-arrivals gate 1)
      (gate-open! gate)
      (let ((rest (loop repeat 3 collect (ex:executor-submit pool (lambda () "rest")))))
        (ex:executor-shutdown pool :wait t :cancel-futures t)
        (fact "shutdown.cancel-first" (ex:future-value first))
        (fact "shutdown.cancel-rest" (mapcar (lambda (f) (if (ex:future-cancelled-p f) "cancelled" "ran"))
                                             rest))
        (fact "shutdown.submit-after"
              (handler-case (progn (ex:executor-submit pool (lambda () 1)) "accepted")
                (ex:executor-shutdown-error () "refused")))))
    (reverse *facts*)))

;;; Python side

(defun python-script ()
  (asdf:system-relative-pathname "harness-demos-executors" "python/futures_scenarios.py"))

(defun python-facts ()
  "(values facts version) from `uv run`, or NIL when uv is missing."
  (handler-case
      (multiple-value-bind (code stdout stderr)
          (proc:run (list "uv" "run" "--no-project" "python" "-I"
                          (namestring (python-script)))
                    :output :string :error-output :string :timeout 600)
        (unless (zerop code)
          (out "!! python exited ~d: ~a~%" code stderr)
          (return-from python-facts nil))
        (values
         (loop for line in (uiop:split-string (string-right-trim '(#\Newline) stdout)
                                              :separator '(#\Newline))
               for space = (position #\Space line)
               when space collect (cons (subseq line 0 space) (subseq line (1+ space))))
         (string-trim '(#\Newline #\Space)
                      (nth-value 1 (proc:run '("uv" "run" "--no-project" "python" "-V")
                                             :output :string :error-output :string
                                             :timeout 120)))))
    (error (c)
      (out "!! could not run uv: ~a~%" c)
      nil)))

(defun demo-crosscheck ()
  (section "12. Cross-check: the same scenarios on Python concurrent.futures"
    (out "python/futures_scenarios.py runs each scenario on ThreadPoolExecutor~%~
          (uv run --no-project python -I, standard library only); the Lisp side runs~%~
          it on cl-stack-executors. Timings are rounded to 0.1 s.~%~%")
    (let ((lisp (lisp-facts)))
      (multiple-value-bind (py version) (python-facts)
        (if (null py)
            (out "(Python side skipped)~%")
            (let ((same 0))
              (out "~a~%~%" version)
              (out "~28a ~30a ~30a~%" "fact" "cl-stack-executors" "concurrent.futures")
              (dolist (l lisp)
                (let* ((p (cdr (assoc (car l) py :test #'string=)))
                       (ok (equal p (cdr l))))
                  (when ok (incf same))
                  (out "~28a ~30a ~30a~:[ <- differs~;~]~%" (car l) (cdr l) (or p "-") ok)
                  (check (cdr l) p (car l))))
              (out "~%~d of ~d facts agree; Python printed ~d facts.~%" same (length lisp) (length py))))))))

(defun run-demos ()
  (let ((*package* (find-package '#:harness-demos-executors))
        (*print-right-margin* 200))
    (%run-demos)))

(defun %run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "cl-stack-executors ~a (+ /promises) on event-backend-libuv ~a, event-protocol ~a (~a ~a)~%"
       (asdf:component-version (asdf:find-system "cl-stack-executors"))
       (asdf:component-version (asdf:find-system "event-backend-libuv"))
       (asdf:component-version (asdf:find-system "event-protocol"))
       (lisp-implementation-type) (lisp-implementation-version))
  (demo-parallel)
  (demo-states)
  (demo-errors)
  (demo-timeouts)
  (demo-cancel)
  (demo-callbacks)
  (demo-as-completed)
  (demo-wait-all)
  (demo-pmap)
  (demo-shutdown)
  (demo-promises)
  (demo-crosscheck)
  (banner "Summary")
  (out "~d checks, ~d mismatches~@[; sections stopped on an error: ~{~a~^, ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
