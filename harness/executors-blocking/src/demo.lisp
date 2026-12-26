(defpackage #:harness-demos-executors-blocking
  (:use #:cl)
  (:local-nicknames (#:ex #:cl-stack-executors)
                    (#:cp #:concurrency-protocol))
  (:export #:run-demos))

(in-package #:harness-demos-executors-blocking)

(defvar *checks*)
(defvar *mismatches*)

(defun check (what got expected)
  (incf *checks*)
  (let ((ok (equalp got expected)))
    (unless ok (incf *mismatches*))
    (format t "  ~:[MISMATCH~;ok~] ~A: ~S~:[ (expected ~S)~;~]~%"
            ok what got ok expected)))

(defun section (title)
  (format t "~2%== ~A~%" title))

(defun show-stats (label pool)
  (format t "  ~36A ~{~(~A~) ~D~^, ~}~%" label (ex:thread-pool-stats pool)))

(defun stat (pool key)
  (getf (ex:thread-pool-stats pool) key))

(defun wait-until (what test &optional (seconds 20))
  "Poll TEST, with a deadline: a demo must not hang."
  (let ((end (+ (get-internal-real-time) (* seconds internal-time-units-per-second))))
    (loop until (funcall test)
          do (when (> (get-internal-real-time) end)
               (error "gave up waiting until ~A" what))
             (sleep 0.01))))

(defun nested-sum (pool depth)
  "DEPTH + ... + 1, one task per level, each waiting for the next one."
  (if (zerop depth)
      0
      (+ depth
         (ex:future-value
          (ex:executor-submit pool (lambda () (nested-sum pool (1- depth))))))))

(defmacro with-pool ((var &rest options) &body body)
  `(let ((,var (ex:make-thread-pool ,@options)))
     (unwind-protect (progn ,@body)
       (ex:executor-shutdown ,var :cancel-futures t))))

(defun demo-fixed ()
  (section "1. A fixed pool: nesting deeper than its workers gets stuck")
  (with-pool (pool :workers 2 :name "fixed")
    ;; Every wait has a limit, so that the stuck tasks end.
    (labels ((level (depth)
               (if (zerop depth)
                   :bottom
                   (ex:future-value
                    (ex:executor-submit pool (lambda () (level (1- depth))))
                    :timeout 0.5))))
      (let ((outcome (handler-case (level 4)
                       (ex:future-timeout () :timed-out))))
        (show-stats "2 workers, 4 levels" pool)
        (check "4 levels on 2 workers" outcome :timed-out)))))

(defun demo-growing ()
  (section "2. :MAX-WORKERS: the same nesting finishes")
  (with-pool (pool :workers 2 :max-workers 16 :keep-alive 0.3 :name "growing")
    (show-stats "before" pool)
    (check "sum over 12 levels" (nested-sum pool 12) 78)
    (show-stats "after 12 levels" pool)
    (check "it needed more threads than :WORKERS" (> (stat pool :peak) 2) t)
    (check "it stayed under :MAX-WORKERS" (<= (stat pool :peak) 16) t)
    (wait-until "the extra threads left" (lambda () (= 2 (stat pool :threads))))
    (show-stats "after :KEEP-ALIVE" pool)
    (check "threads left" (stat pool :threads) 2)))

(defun demo-section ()
  (section "3. WITH-BLOCKING-SECTION: a wait the pool cannot see")
  (with-pool (pool :workers 1 :max-workers 2 :name "section")
    ;; The consumer waits on a semaphore that only a later task signals.
    (let* ((items (cp:make-semaphore :name "items"))
           (consumer (ex:executor-submit
                      pool (lambda ()
                             (ex:with-blocking-section
                               (cp:wait-on-semaphore items :timeout 20))))))
      (wait-until "the consumer waits" (lambda () (= 1 (stat pool :blocked))))
      (show-stats "the only worker is blocked" pool)
      (ex:executor-submit pool (lambda () (cp:signal-semaphore items)))
      (check "the consumer got its item" (ex:future-value consumer) t)
      (show-stats "done" pool))))

(defun demo-cap ()
  (section "4. At the cap: a condition, not a silent deadlock")
  (with-pool (pool :workers 2 :max-workers 4 :name "capped")
    (let ((outcome (handler-case (nested-sum pool 10)
                     (ex:thread-pool-saturated (condition)
                       (format t "  signalled: ~A~%" condition)
                       :saturated))))
      (check "10 levels with at most 4 threads" outcome :saturated)
      (check "it used all of them" (stat pool :peak) 4))
    (wait-until "the pool is quiet"
                (lambda () (and (zerop (stat pool :blocked)) (zerop (stat pool :queued)))))
    (check "the pool still works"
           (ex:future-value (ex:executor-submit pool (lambda () :fine))) :fine))
  (section "5. The CONTINUE restart: something outside the pool ends the wait")
  (with-pool (pool :workers 1 :max-workers 2 :name "outside")
    (let* ((gate (cp:make-semaphore :name "gate"))
           (waiting (loop repeat 2
                          collect (ex:executor-submit
                                   pool (lambda ()
                                          (ex:with-blocking-section
                                            (cp:wait-on-semaphore gate :timeout 20)))))))
      (wait-until "both threads are blocked" (lambda () (= 2 (stat pool :blocked))))
      (show-stats "every thread is blocked" pool)
      (let* ((signalled 0)
             (queued (handler-bind ((ex:thread-pool-saturated
                                      (lambda (condition)
                                        (incf signalled)
                                        (continue condition))))
                       (ex:executor-submit pool (lambda () :ran-later)))))
        (check "EXECUTOR-SUBMIT signalled" signalled 1)
        (show-stats "queued with CONTINUE" pool)
        (cp:signal-semaphore gate :count 2)
        (check "the queued task" (ex:future-value queued) :ran-later)
        (check "the blocked tasks" (mapcar #'ex:future-value waiting) '(t t))))))

(defun run-demos ()
  "→ T when every check holds."
  (let ((*checks* 0) (*mismatches* 0))
    (format t "cl-stack-executors ~A on ~A ~A~%"
            (asdf:component-version (asdf:find-system "cl-stack-executors"))
            (lisp-implementation-type) (lisp-implementation-version))
    (demo-fixed)
    (demo-growing)
    (demo-section)
    (demo-cap)
    (format t "~2%~D checks, ~D mismatches~%" *checks* *mismatches*)
    (zerop *mismatches*)))
