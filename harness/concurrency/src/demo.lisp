;;;; A tour of concurrency-protocol 0.3.0 (egao1980/cl-stack#883): threads,
;;;; locks, semaphores, condition variables and weak hash tables written per
;;;; Lisp, with the conditions and restarts of the failure paths. Every result
;;;; with a known answer is checked: RUN-DEMOS returns NIL when one differs or a
;;;; section stops on an error.

(in-package #:harness-demos-concurrency)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun condition-text (c)
  (format nil "~(~a~): ~a" (type-of c) c))

(defun say (&rest lines)
  "Print each of LINES on its own line, indented by two spaces (\"\" is a blank line)."
  (dolist (line lines)
    (if (string= line "")
        (terpri)
        (out "  ~a~%" line))))

(defun start-workers (n function &key (prefix "worker"))
  "Start N threads named PREFIX-i calling FUNCTION with i. → the threads"
  (loop for i below n
        collect (let ((i i))
                  (conc:make-thread (lambda () (funcall function i))
                                    :name (format nil "~a-~d" prefix i)))))

(defun join-all (threads)
  (mapcar #'conc:join-thread threads))

;;; 1. Which Lisp, which paths ------------------------------------------------

(defun demo-implementation ()
  (let ((impl (conc:concurrency-implementation))
        (features (conc:concurrency-features)))
    (say (format nil "(concurrency-implementation) -> ~s   (~a ~a)" impl
                 (lisp-implementation-type) (lisp-implementation-version))
         ""
         "Each Lisp supplies a small kernel (guard mutex, parker, native threads)."
         "Locks and semaphores use the Lisp's own object where it has the exact"
         "operation; everything else runs on grant tokens: a waiter parks on a"
         "token and whoever frees the resource hands it over."
         ""
         "(concurrency-features) ->")
    (loop for (operation how) on features by #'cddr
          do (say (format nil "  ~20a ~(~a~)" (format nil "~(~s~)" operation) how)))
    (say "")
    (check (and (member impl '(:sbcl :ccl :ecl :abcl :miser)) t) t "a supported Lisp")
    (check (loop for (nil how) on features by #'cddr always (member how '(:native :tokens)))
           t "every operation is native or on tokens")
    (let ((me (conc:current-thread)))
      (say (format nil "(current-thread) -> ~s, the same object twice: ~s"
                   (conc:thread-name me) (eq me (conc:current-thread))))
      (check (eq me (conc:current-thread)) t "current-thread is stable")
      (check (conc:threadp me) t "threadp")
      (check (and (member me (conc:all-threads)) t) t "all-threads has this one"))))

;;; 2. Threads and joins ------------------------------------------------------

(defun demo-threads ()
  (let ((th (conc:make-thread (lambda () (values 6 7 (* 6 7))) :name "multiply")))
    (let ((vals (multiple-value-list (conc:join-thread th))))
      (say (format nil "thread ~s returns (values 6 7 42); join-thread -> ~s"
                   (conc:thread-name th) vals)
           (format nil "joined again (every joiner gets the values)      -> ~s"
                   (multiple-value-list (conc:join-thread th))))
      (check vals '(6 7 42) "all values")
      (check (multiple-value-list (conc:join-thread th)) '(6 7 42) "second join")
      (check (conc:thread-alive-p th) nil "finished thread not alive")))
  (say "")
  ;; a failed thread: its unhandled error comes back as the cause
  (let* ((th (conc:make-thread
              (lambda () (error "disk full writing ~a" "/var/spool/job-17"))
              :name "spooler"))
         (caught (handler-case (conc:join-thread th)
                   (conc:thread-failed (c) c))))
    (say "thread \"spooler\" signals an error nobody handles:"
         (format nil "  join-thread signals ~a" (condition-text caught))
         (format nil "  (thread-failed-cause c) -> ~a: ~a"
                 (type-of (conc:thread-failed-cause caught))
                 (conc:thread-failed-cause caught)))
    (check (typep caught 'conc:thread-failed) t "thread-failed")
    (check (eq (conc:thread-failed-thread caught) th) t "thread-failed-thread")
    (check (typep (conc:thread-failed-cause caught) 'simple-error) t "cause is the error")
    (let ((value (handler-bind ((conc:thread-failed
                                  (lambda (c) (use-value :no-report c))))
                   (conc:join-thread th))))
      (say (format nil "  handler-bind + use-value :no-report -> ~s" value))
      (check value :no-report "use-value on thread-failed")))
  (say "")
  ;; join-timeout: retry once, then use-value
  (let* ((gate (conc:make-semaphore :name "gate"))
         (th (conc:make-thread (lambda () (conc:wait-on-semaphore gate) :finally)
                               :name "slow"))
         (timeouts 0)
         (value (handler-bind ((conc:join-timeout
                                 (lambda (c)
                                   (incf timeouts)
                                   (when (= timeouts 1)
                                     (say (format nil "join :timeout 0.1 -> ~a" (condition-text c))
                                          "  restart retry: wait again")
                                     (invoke-restart 'conc:retry))
                                   (say "  timed out again; restart use-value :gave-up")
                                   (use-value :gave-up c))))
                 (conc:join-thread th :timeout 0.1))))
    (say (format nil "  join-thread -> ~s after ~d timeouts" value timeouts))
    (check value :gave-up "join use-value")
    (check timeouts 2 "two join timeouts")
    (conc:signal-semaphore gate)
    (let ((late (conc:join-thread th :timeout 5)))
      (say (format nil "  after signal-semaphore the thread ends; join -> ~s" late))
      (check late :finally "join after the gate opens"))))

;;; 3. Mutual exclusion -------------------------------------------------------

(defun bump (box n lock)
  "N read-yield-write increments of (CAR BOX); under LOCK when it is non-NIL."
  (flet ((once ()
           (let ((v (car box)))
             (conc:thread-yield)
             (setf (car box) (1+ v)))))
    (loop repeat n
          do (if lock
                 (conc:with-lock (lock) (once))
                 (once)))))

(defun demo-mutual-exclusion ()
  (let* ((threads 8) (n 2000) (expected (* threads n))
         (unsafe (list 0))
         (safe (list 0))
         (lock (conc:make-lock :name "counter")))
    (join-all (start-workers threads (lambda (i) (declare (ignore i)) (bump unsafe n nil))))
    (join-all (start-workers threads (lambda (i) (declare (ignore i)) (bump safe n lock))))
    (say (format nil "~d threads x ~d increments, each read / thread-yield / write:" threads n)
         (format nil "  no lock        -> ~d   (~d updates lost)" (car unsafe) (- expected (car unsafe)))
         (format nil "  with-lock      -> ~d" (car safe)))
    (check (car safe) expected "locked counter exact")
    (say "")
    (let ((other (conc:with-lock (lock)
                   (conc:join-thread
                    (conc:make-thread (lambda () (conc:acquire-lock lock :wait nil))
                                      :name "other")))))
      (say (format nil "while this thread holds it, another's acquire-lock :wait nil -> ~s" other))
      (check other nil "held lock refuses :wait nil")
      (handler-case (conc:with-lock (lock) (conc:with-lock (lock) :inner))
        (conc:lock-already-owned (c)
          (say (format nil "with-lock inside with-lock on a plain lock -> ~a" (condition-text c)))
          (check (eq (conc:lock-error-lock c) lock) t "lock-already-owned lock")))
      (handler-case (conc:release-lock lock)
        (conc:lock-not-owned (c)
          (say (format nil "release-lock without holding it -> ~a" (condition-text c)))
          (check (typep c 'conc:lock-not-owned) t "lock-not-owned")))
      (let* ((rlock (conc:make-recursive-lock :name "tree"))
             (depth (conc:with-lock (rlock) (conc:with-lock (rlock) (conc:with-lock (rlock) 3)))))
        (say (format nil "a recursive lock nests: three with-lock levels -> ~d" depth))
        (check depth 3 "recursive nesting")))))

;;; 4. with-lock :timeout ------------------------------------------------------

(defun hold-lock-in-thread (lock seconds)
  "Start a thread that holds LOCK for SECONDS; return once it holds it."
  (let* ((held (conc:make-semaphore :name "held"))
         (th (conc:make-thread (lambda ()
                                 (conc:with-lock (lock)
                                   (conc:signal-semaphore held)
                                   (sleep seconds))
                                 :released)
                               :name "holder")))
    (conc:wait-on-semaphore held :timeout 5)
    th))

(defun demo-lock-timeout ()
  (let* ((lock (conc:make-lock :name "ledger"))
         (holder (hold-lock-in-thread lock 0.6))
         (timeouts 0)
         (result (handler-bind ((conc:lock-timeout
                                  (lambda (c)
                                    (incf timeouts)
                                    (when (= timeouts 1)
                                      (say (format nil "\"holder\" keeps ~s for 0.6 s; with-lock :timeout 0.25 ->" (conc:lock-name lock))
                                           (format nil "  ~a" (condition-text c))
                                           (format nil "  (concurrency-timeout-seconds c) -> ~s; restart retry"
                                                   (conc:concurrency-timeout-seconds c))))
                                    (invoke-restart 'conc:retry))))
                   (conc:with-lock (lock :timeout 0.25) :posted))))
    (say (format nil "  retried after ~d timeout~:p, then the body ran -> ~s" timeouts result))
    (check result :posted "retry gets the lock")
    (check (<= 1 timeouts 4) t "1..4 timeouts before the holder lets go")
    (conc:join-thread holder))
  (say "")
  (let* ((lock (conc:make-lock :name "ledger"))
         (holder (hold-lock-in-thread lock 0.5))
         (body-ran nil)
         (result (handler-bind ((conc:lock-timeout
                                  (lambda (c) (use-value :busy-try-later c))))
                   (conc:with-lock (lock :timeout 0.1)
                     (setf body-ran t)
                     :posted))))
    (say (format nil "same again, :timeout 0.1, restart use-value :busy-try-later -> ~s" result)
         (format nil "  body ran: ~s" body-ran))
    (check result :busy-try-later "use-value result")
    (check body-ran nil "use-value skips the body")
    (conc:join-thread holder)
    (let ((free (conc:acquire-lock lock :timeout 0)))
      (say (format nil "  after the holder ends: acquire-lock :timeout 0 -> ~s" free))
      (check free t "lock free again")
      (conc:release-lock lock))))

;;; 5. A semaphore bounds concurrency -----------------------------------------

(defun demo-semaphore ()
  (let* ((slots (conc:make-semaphore :name "downloads" :count 3))
         (lock (conc:make-lock :name "stats"))
         (active 0) (peak 0) (done 0))
    (join-all
     (start-workers 10
                    (lambda (i)
                      (declare (ignore i))
                      (conc:wait-on-semaphore slots)
                      (unwind-protect
                           (progn
                             (conc:with-lock (lock)
                               (incf active)
                               (setf peak (max peak active)))
                             (sleep 0.05)
                             (conc:with-lock (lock)
                               (decf active)
                               (incf done)))
                        (conc:signal-semaphore slots)))
                    :prefix "download"))
    (say "10 \"download\" threads share (make-semaphore :count 3), 50 ms each:"
         (format nil "  finished ~d, most running at once ~d, semaphore-count after ~d"
                 done peak (conc:semaphore-count slots)))
    (check done 10 "all downloads done")
    (check peak 3 "at most 3 at once (and 3 reached)")
    (check (conc:semaphore-count slots) 3 "permits back")
    (let ((empty (conc:make-semaphore :name "empty")))
      (say (format nil "  wait-on-semaphore on an empty one, :timeout 0.05 -> ~s"
                   (conc:wait-on-semaphore empty :timeout 0.05)))
      (check (conc:wait-on-semaphore empty :timeout 0) nil "empty semaphore"))))

;;; 6. A bounded queue on condition variables ---------------------------------

(defstruct (bqueue (:constructor make-bqueue (capacity)))
  capacity
  (items '())
  (size 0)
  (peak 0)
  (full-waits 0)
  (lock (conc:make-lock :name "queue"))
  (not-full (conc:make-condition-variable :name "not-full"))
  (not-empty (conc:make-condition-variable :name "not-empty")))

(defun bq-put (q item)
  (conc:with-lock ((bqueue-lock q))
    (loop while (>= (bqueue-size q) (bqueue-capacity q))
          do (incf (bqueue-full-waits q))
             (conc:condition-wait (bqueue-not-full q) (bqueue-lock q)))
    (setf (bqueue-items q) (append (bqueue-items q) (list item)))
    (incf (bqueue-size q))
    (setf (bqueue-peak q) (max (bqueue-peak q) (bqueue-size q))))
  (conc:condition-notify (bqueue-not-empty q)))

(defun bq-take (q)
  (prog1 (conc:with-lock ((bqueue-lock q))
           (loop while (zerop (bqueue-size q))
                 do (conc:condition-wait (bqueue-not-empty q) (bqueue-lock q)))
           (decf (bqueue-size q))
           (pop (bqueue-items q)))
    (conc:condition-notify (bqueue-not-full q))))

(defun demo-queue ()
  (let* ((q (make-bqueue 4))
         (producers (start-workers 3
                                   (lambda (i)
                                     (loop for k from 1 to 100
                                           do (bq-put q (+ (* 1000 i) k)))
                                     :produced)
                                   :prefix "producer"))
         (consumers (start-workers 3
                                   (lambda (i)
                                     (declare (ignore i))
                                     (loop repeat 100 sum (bq-take q)))
                                   :prefix "consumer"))
         (sums (join-all consumers))
         (expected (loop for i below 3
                         sum (loop for k from 1 to 100 sum (+ (* 1000 i) k)))))
    (join-all producers)
    (say "3 producers x 100 items, 3 consumers x 100 takes, capacity 4;"
         "put waits on \"not-full\", take on \"not-empty\" (condition-wait in a loop):"
         (format nil "  consumed sum ~d (expected ~d), left in queue ~d"
                 (reduce #'+ sums) expected (bqueue-size q))
         (format nil "  largest queue length ~d; producers found it full ~:[~;at least once~]"
                 (bqueue-peak q) (plusp (bqueue-full-waits q))))
    (check (reduce #'+ sums) expected "every item consumed once")
    (check (bqueue-size q) 0 "queue drained")
    (check (<= (bqueue-peak q) 4) t "never above capacity"))
  (let* ((lock (conc:make-lock :name "idle"))
         (cv (conc:make-condition-variable :name "nobody-notifies"))
         (woken (conc:with-lock (lock) (conc:condition-wait cv lock :timeout 0.05))))
    (say (format nil "  condition-wait :timeout 0.05 with no notify -> ~s (lock held again)" woken))
    (check woken nil "condition-wait timeout")))

;;; 7. interrupt-thread and destroy-thread ------------------------------------

(defun demo-interrupt-destroy ()
  (let* ((ran (conc:make-semaphore :name "interrupt-ran"))
         (seen nil)
         (cleanup nil)
         (th (conc:make-thread
              (lambda ()
                (unwind-protect (loop (sleep 0.01))
                  (setf cleanup :ran)))
              :name "poller")))
    (conc:interrupt-thread th (lambda ()
                                (setf seen (conc:thread-name (conc:current-thread)))
                                (conc:signal-semaphore ran)))
    (let ((ok (conc:wait-on-semaphore ran :timeout 5)))
      (say (format nil "interrupt-thread \"poller\": the function ran inside ~s (~:[timed out~;ok~])"
                   seen ok))
      (check seen "poller" "interrupt runs in the target"))
    (conc:destroy-thread th)
    (let ((c (handler-case (conc:join-thread th :timeout 5)
               (conc:thread-failed (c) c))))
      (say (format nil "destroy-thread, then join-thread -> ~a" (condition-text c))
           (format nil "  cause ~s, unwind-protect cleanup ~s, alive ~s"
                   (conc:thread-failed-cause c) cleanup (conc:thread-alive-p th))
           (format nil "  interrupt-thread on the dead thread -> ~s"
                   (conc:interrupt-thread th (lambda () nil))))
      (check (conc:thread-failed-cause c) nil "destroyed: no cause")
      (check cleanup :ran "cleanups run on destroy")
      (check (conc:thread-alive-p th) nil "dead after destroy"))))

;;; 8. Special bindings in new threads ----------------------------------------

(defvar *tenant* :global "A special that request threads read.")

(defun tenant-in-thread (&rest args)
  (conc:join-thread (apply #'conc:make-thread (lambda () *tenant*) args)))

(defun demo-bindings ()
  (let* ((caller (let ((*tenant* :caller)) (tenant-in-thread)))
         (defaults (let ((conc:*default-special-bindings* '((*tenant* . :default))))
                     (tenant-in-thread)))
         (initial (let ((conc:*default-special-bindings* '((*tenant* . :default))))
                    (tenant-in-thread :initial-bindings '((*tenant* . :acme)))))
         (setf-in-thread (conc:join-thread
                          (conc:make-thread (lambda () (setf *tenant* :changed) *tenant*)
                                            :initial-bindings '((*tenant* . :acme))))))
    (say "(defvar *tenant* :global); a new thread reads *tenant*:"
         (format nil "  caller's (let ((*tenant* :caller))) is not inherited -> ~s" caller)
         (format nil "  *default-special-bindings* ((*tenant* . :default))  -> ~s" defaults)
         (format nil "  :initial-bindings ((*tenant* . :acme)) wins         -> ~s" initial)
         (format nil "  setf in a thread with its own binding -> ~s; global still ~s"
                 setf-in-thread *tenant*))
    (check caller :global "caller binding not inherited")
    (check defaults :default "default bindings")
    (check initial :acme "initial bindings win")
    (check setf-in-thread :changed "thread setf")
    (check *tenant* :global "global untouched")))

;;; 9. A weak intern table shared by threads --------------------------------------

(defstruct route "A parsed route. Equal texts share one object." text)

(defun intern-route (text table lock)
  "→ the one ROUTE for TEXT while anybody uses it"
  (conc:with-lock (lock)
    (or (gethash text table)
        (setf (gethash text table) (make-route :text (copy-seq text))))))

(defun intern-many (n table lock)
  "Intern N routes and keep none."
  (dotimes (i n) (intern-route (format nil "/tmp/~d" i) table lock)))

(defun cons-until (predicate seconds)
  "Make garbage until PREDICATE is true. → whether it became true in time"
  (loop with end = (+ (get-internal-real-time) (* seconds internal-time-units-per-second))
        for junk = (loop repeat 100 collect (make-array 10000 :initial-element 0))
        thereis (and junk (funcall predicate) t)
        while (< (get-internal-real-time) end)))

(defun demo-weak-table ()
  (let* ((table (conc:make-weak-hash-table :test 'equal :weakness :value))
         (lock (conc:make-lock :name "routes"))
         (kept (intern-route "/users/:id" table lock))
         (from-threads (join-all (start-workers
                                  8 (lambda (i)
                                      (declare (ignore i))
                                      (intern-route "/users/:id" table lock)))))
         (shared (every (lambda (route) (eq route kept)) from-threads)))
    (say "(make-weak-hash-table :test 'equal :weakness :value), a lock around it:"
         (format nil "  8 threads intern \"/users/:id\"; all got the same object: ~s" shared))
    (check shared t "one object per route")
    (intern-many 1000 table lock)
    (let* ((collected (cons-until (lambda () (< (hash-table-count table) 100)) 30))
           (still-there (eq kept (gethash "/users/:id" table))))
      (say "  1000 more routes that nobody keeps, then some garbage:"
           (format nil "    most of them left the table: ~s" collected)
           (format nil "    the route in use is still there: ~s" still-there))
      (check collected t "unused entries collected")
      (check still-there t "used entry kept"))
    (check (route-text kept) "/users/:id" "route text")
    (let ((table (handler-bind ((type-error
                                  (lambda (c)
                                    (say "" (format nil ":weakness :key with :test 'equal -> ~a for ~s"
                                                    'type-error (type-error-datum c))
                                         "  weak keys are compared by identity; restart store-value 'eq")
                                    (store-value 'eq c))))
                   (conc:make-weak-hash-table :test 'equal :weakness :key))))
      (say (format nil "  -> a table with test ~s" (hash-table-test table)))
      (check (hash-table-test table) 'eq "store-value fixes the test"))))

;;; Driver --------------------------------------------------------------------

;;; 10. Stack exhaustion --------------------------------------------------------

(defun deep (n)
  (declare (optimize (debug 2)) (notinline deep))
  (1+ (deep (1+ n))))

(defun demo-stack-guard ()
  (let ((results
          (conc:join-thread
           (conc:make-thread
            (lambda ()
              (loop for request in '(:small :too-deep :small :too-deep :small)
                    collect (handler-case
                                (conc:call-with-stack-guard
                                 (lambda () (if (eq request :too-deep) (deep 0) :answered)))
                              (storage-condition () :overflow-handled))))
            :name "server")
           :timeout 60)))
    (say "One server thread, five requests; two recurse until the stack runs out."
         "(handler-case (call-with-stack-guard #'handle) (storage-condition () …)):"
         (format nil "  ~{~(~a~)~^, ~}" results)
         "The thread answers after each overflow. On ABCL 1.9.3 it could be lost without the guard.")
    (check results '(:answered :overflow-handled :answered :overflow-handled :answered)
           "stack guard")
    (check (multiple-value-list (conc:call-with-stack-guard (lambda () (values 1 2)))) '(1 2)
           "all values")))

(defun run-demos ()
  "Run every section. → T when every check matched and no section stopped."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "concurrency-protocol 0.4.0 (~a ~a, ~a): threads, locks, semaphores, condition variables, weak tables, stack guard~%"
       (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (section "1. Which Lisp, which paths" (demo-implementation))
  (section "2. Threads: all join values, a failed thread's cause, join timeouts" (demo-threads))
  (section "3. Mutual exclusion: a lost-update counter and with-lock" (demo-mutual-exclusion))
  (section "4. with-lock :timeout with the retry and use-value restarts" (demo-lock-timeout))
  (section "5. A semaphore bounds concurrency" (demo-semaphore))
  (section "6. A bounded producer/consumer queue on condition variables" (demo-queue))
  (section "7. interrupt-thread and destroy-thread" (demo-interrupt-destroy))
  (section "8. Special bindings in new threads" (demo-bindings))
  (section "9. A weak intern table shared by threads" (demo-weak-table))
  (section "10. A handler that exhausts the stack" (demo-stack-guard))
  (banner "Summary")
  (out "  ~d checks, ~d mismatches, ~d sections stopped~@[ (~{~a~^; ~})~]~%"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (finish-output)
  (and (zerop *mismatches*) (null *failed-sections*)))
