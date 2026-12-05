;;;; Sections 1 to 10: cl-stack-executors 0.2.0, the core system.
;;;; Real threads; sleeps give measurable work, gates make "running" and
;;;; "queued" deterministic.

(in-package #:harness-demos-executors)

(defun sleeper (seconds value &optional recorder name t0)
  "Thunk: sleep SECONDS, return VALUE. With RECORDER, record
(NAME start end thread) relative to T0."
  (lambda ()
    (let ((start (and t0 (elapsed t0))))
      (sleep seconds)
      (when recorder
        (record recorder (list name start (elapsed t0) (thread-name))))
      value)))

(defun state-row (label future)
  (out "  ~16a state ~10s done-p ~3a cancelled-p ~a~%"
       label (ex:future-state future)
       (if (ex:future-done-p future) "T" "NIL")
       (if (ex:future-cancelled-p future) "T" "NIL")))

;;; 1 ----------------------------------------------------------------------------

(defun demo-parallel ()
  (section "1. Real threads: 8 jobs of 0.2 s on a 4-worker pool, then inline"
    (out "Each job records when it started and on which thread, sleeps 0.2 s and~%~
          returns i*i. EXECUTOR-SUBMIT returns a future; FUTURE-VALUE waits for it.~%~%")
    (let ((rec (make-recorder)) (t0 (clock)) wall values)
      (with-pool (pool :workers 4 :name "pool")
        (let ((futures (loop for i below 8
                             collect (let ((i i))
                                       (ex:executor-submit
                                        pool (lambda ()
                                               (record rec (list i (elapsed t0) (thread-name)))
                                               (sleep 0.2)
                                               (* i i)))))))
          (check (every #'ex:future-p futures) t "submit returns futures")
          (setf values (mapcar #'ex:future-value futures)
                wall (elapsed t0))))
      (dolist (r (sort (recorded rec) #'< :key #'first))
        (destructuring-bind (i start thread) r
          (out "  job ~d  started at ~,2f s on ~a~%" i start thread)))
      (let ((waves (remove-duplicates (mapcar (lambda (r) (tenths (second r))) (recorded rec))
                                      :test #'string=)))
        (out "~%  values ~a~%  start waves ~a, wall ~,2f s (serial would be 1.6 s)~%"
             values waves wall)
        (check values '(0 1 4 9 16 25 36 49) "pool values")
        (check (length waves) 2 "two waves of 4")
        (check (< 0.35 wall 0.6) t "wall about 0.4 s")))
    (out "~%The inline executor runs each task on the caller's thread, inside~%~
          EXECUTOR-SUBMIT. The future it returns is already final.~%")
    (let* ((inline (ex:make-inline-executor))
           (threads '())
           (t0 (clock))
           (futures (loop for i below 8
                          collect (let ((i i))
                                    (ex:executor-submit inline
                                                        (lambda ()
                                                          (push (thread-name) threads)
                                                          (sleep 0.2)
                                                          (* i i))))))
           (wall (elapsed t0)))
      (out "  states right after submit ~s~%" (remove-duplicates (mapcar #'ex:future-state futures)))
      (out "  threads ~s, wall ~,2f s~%" (remove-duplicates threads :test #'equal) wall)
      (out "  values ~a~%" (mapcar #'ex:future-value futures))
      (check (mapcar #'ex:future-state futures) (make-list 8 :initial-element :done) "inline done")
      (check (remove-duplicates threads :test #'equal) (list (thread-name)) "inline on caller")
      (check (< 1.5 wall 1.9) t "inline is serial"))))

;;; 2 ----------------------------------------------------------------------------

(defun demo-states ()
  (section "2. Future states: :pending :running :done :failed :cancelled"
    (out "One worker. Task A blocks on a gate, so B and C wait in the queue.~%~%")
    (let ((gate (make-gate)))
      (with-pool (pool :workers 1 :name "solo")
        (let* ((a (ex:executor-submit pool (lambda () (gate-wait gate) (values 1 2 3))))
               (b (ex:executor-submit pool (lambda () (error 'boom :tag "B"))))
               (c (ex:executor-submit pool (lambda () :never))))
          (gate-await-arrivals gate 1)
          (out "A started, B and C queued (EXECUTOR-LENGTH ~d):~%" (ex:executor-length pool))
          (state-row "A" a) (state-row "B" b) (state-row "C" c)
          (check (mapcar #'ex:future-state (list a b c)) '(:running :pending :pending) "before")
          (out "~%(FUTURE-CANCEL C) => ~s; then the gate opens and A and B finish.~%"
               (ex:future-cancel c))
          (gate-open! gate)
          (out "  (FUTURE-VALUE A) => ~s  (all of A's values)~%"
               (multiple-value-list (ex:future-value a)))
          (out "  (FUTURE-CONDITION B) => ~a  (~s)~%"
               (ex:future-condition b) (type-of (ex:future-condition b)))
          (state-row "A" a) (state-row "B" b) (state-row "C" c)
          (check (mapcar #'ex:future-state (list a b c)) '(:done :failed :cancelled) "after")
          (check (ex:future-condition a) nil "a done future has no condition"))))))

;;; 3 ----------------------------------------------------------------------------

(defun demo-errors ()
  (section "3. A task's error is stored, then re-signalled as the same object"
    (let ((err (make-condition 'boom :tag "task-7")))
      (with-pool (pool :workers 2 :name "pool")
        (let ((f (ex:executor-submit pool (lambda () (error err)))))
          (out "The task signals a BOOM made before it was submitted. EXECUTOR-SUBMIT~%~
                did not signal; the worker stored the condition.~%")
          (let ((got (handler-case (ex:future-value f)
                       (boom (c) c))))
            (out "  (FUTURE-VALUE f) signalled ~a~%" got)
            (out "  (EQ signalled original) => ~s~%" (eq got err))
            (out "  (EQ (FUTURE-CONDITION f) original) => ~s~%" (eq (ex:future-condition f) err))
            (check (eq got err) t "same object")
            (check (eq (ex:future-condition f) err) t "future-condition same object"))
          (let ((restarts '()) (outer (compute-restarts)))
            (out "~%The same wait with a HANDLER-BIND that picks USE-VALUE:~%")
            (let ((v (handler-bind ((boom (lambda (c)
                                            (setf restarts (mapcar #'restart-name
                                                                   (set-difference (compute-restarts c) outer)))
                                            (invoke-restart 'use-value :recovered))))
                       (ex:future-value f))))
              (out "  restarts offered ~s~%  (FUTURE-VALUE f) => ~s~%" restarts v)
              (check v :recovered "use-value on a failed future")))
          (out "  the future stays :FAILED after the restart: ~s~%" (ex:future-state f)))))
    (out "~%Inline executor: the error is stored in the future too, not signalled~%~
          by EXECUTOR-SUBMIT.~%")
    (let* ((inline (ex:make-inline-executor))
           (f (handler-case (ex:executor-submit inline (lambda () (error 'boom :tag "inline")))
                (error (c) (out "  !! submit signalled ~a~%" c) nil))))
      (when f
        (out "  (EXECUTOR-SUBMIT inline <error>) => future in state ~s, condition ~a~%"
             (ex:future-state f) (ex:future-condition f))
        (check (ex:future-state f) :failed "inline failed")))
    (out "~%Only ERROR is caught. A WARNING inside the task reaches the caller's~%~
          handlers (inline, same thread), and the task still finishes:~%")
    (let* ((seen nil)
           (f (handler-bind ((warning (lambda (w)
                                        (setf seen (princ-to-string w))
                                        (muffle-warning w))))
                (ex:executor-submit (ex:make-inline-executor)
                                    (lambda () (warn "disk almost full") :written)))))
      (out "  caller's handler saw ~s; future ~s with value ~s~%"
           seen (ex:future-state f) (ex:future-value f))
      (check (list seen (ex:future-value f)) '("disk almost full" :written) "warning passes"))))

;;; 4 ----------------------------------------------------------------------------

(defun demo-timeouts ()
  (section "4. FUTURE-TIMEOUT and its restarts: KEEP-WAITING, GIVE-UP, USE-VALUE"
    (out "Each case waits with :TIMEOUT 0.1 on a fresh task that sleeps 0.5 s.~%~%")
    (with-pool (pool :workers 4 :name "pool")
      (flet ((slow () (ex:executor-submit pool (sleeper 0.5 :slow))))
        ;; a: no restart taken
        (let* ((f (slow))
               (c (handler-case (ex:future-value f :timeout 0.1)
                    (ex:future-timeout (c) c))))
          (out "a. HANDLER-CASE: ~s~%   message ~s~%   seconds ~s, (EQ future f) ~s, f is still ~s~%"
               (type-of c) (ex:executor-error-message c)
               (ex:future-timeout-seconds c) (eq (ex:future-timeout-future c) f)
               (ex:future-state f))
          (check (ex:future-state f) :running "timeout leaves the future alone"))
        ;; b: keep waiting 0.1 at a time
        (let ((f (slow)) (signals 0) (t0 (clock)))
          (let ((v (handler-bind ((ex:future-timeout
                                    (lambda (c) (declare (ignore c))
                                      (incf signals)
                                      (invoke-restart 'ex:keep-waiting 0.1))))
                     (ex:future-value f :timeout 0.1))))
            (out "b. KEEP-WAITING 0.1 each time: ~d signals, value ~s after ~,2f s~%"
                 signals v (elapsed t0))
            (check v :slow "keep-waiting value")
            (check (<= 3 signals 5) t "about 4 signals")))
        ;; c: keep waiting with no limit
        (let ((f (slow)) (signals 0))
          (let ((v (handler-bind ((ex:future-timeout
                                    (lambda (c) (declare (ignore c))
                                      (incf signals)
                                      (invoke-restart 'ex:keep-waiting nil))))
                     (ex:future-value f :timeout 0.1))))
            (out "c. KEEP-WAITING NIL (no limit): ~d signal, value ~s~%" signals v)
            (check (list signals v) '(1 :slow) "keep-waiting nil")))
        ;; d: give up
        (let* ((f (slow))
               (t0 (clock))
               (v (handler-bind ((ex:future-timeout
                                   (lambda (c) (declare (ignore c)) (invoke-restart 'ex:give-up))))
                    (ex:future-value f :timeout 0.1))))
          (out "d. GIVE-UP: returns ~s after ~,2f s; f is ~s; a later (FUTURE-VALUE f) => ~s~%"
               v (elapsed t0) (ex:future-state f) (ex:future-value f))
          (check v nil "give-up returns nil"))
        ;; e: use-value
        (let* ((f (slow))
               (v (handler-bind ((ex:future-timeout
                                   (lambda (c) (declare (ignore c))
                                     (invoke-restart 'use-value :fallback))))
                    (ex:future-value f :timeout 0.1))))
          (out "e. USE-VALUE :FALLBACK: returns ~s~%" v)
          (check v :fallback "use-value on timeout"))
        ;; f: future-condition times out the same way
        (let* ((f (slow))
               (v (handler-bind ((ex:future-timeout
                                   (lambda (c) (declare (ignore c)) (invoke-restart 'ex:give-up))))
                    (ex:future-condition f :timeout 0.1))))
          (out "f. FUTURE-CONDITION :TIMEOUT 0.1 + GIVE-UP: ~s; after the task: ~s~%"
               v (ex:future-condition f))
          (check v nil "future-condition give-up"))
        ;; g: :timeout 0
        (let ((f (slow)))
          (out "g. :TIMEOUT 0 on a running task signals at once: ~s~%"
               (handler-case (ex:future-value f :timeout 0)
                 (ex:future-timeout (c) (type-of c))))
          (ex:future-value f)
          (out "   and on the finished task returns its value: ~s~%"
               (ex:future-value f :timeout 0)))
        ;; h: bad timeout
        (out "h. :TIMEOUT -1 => ~s~%"
             (handler-case (ex:future-value (slow) :timeout -1)
               (type-error (c) (type-of c))))))))

;;; 5 ----------------------------------------------------------------------------

(defun demo-cancel ()
  (section "5. Cancelling queued work"
    (out "One worker, blocked on a gate. Q1 Q2 Q3 queue behind it; each records~%~
          that it ran.~%~%")
    (let ((gate (make-gate)) (ran (make-recorder)))
      (with-pool (pool :workers 1 :name "solo")
        (let* ((running (ex:executor-submit pool (lambda () (gate-wait gate) :first)))
               (qs (loop for name in '(q1 q2 q3)
                         collect (let ((name name))
                                   (ex:executor-submit pool (lambda () (record ran name) name))))))
          (gate-await-arrivals gate 1)
          (destructuring-bind (q1 q2 q3) qs
            (declare (ignore q1 q3))
            (out "  queued: EXECUTOR-LENGTH ~d~%" (ex:executor-length pool))
            (out "  (FUTURE-CANCEL Q2)      => ~s~%" (ex:future-cancel q2))
            (out "  (FUTURE-CANCEL Q2) again => ~s (already cancelled)~%" (ex:future-cancel q2))
            (out "  (FUTURE-CANCEL running) => ~s (running tasks are never interrupted)~%"
                 (ex:future-cancel running))
            (out "  EXECUTOR-LENGTH ~d (a cancelled future counts until a worker skips it)~%"
                 (ex:executor-length pool))
            (check (ex:future-cancel running) nil "cannot cancel running")
            (let ((c (handler-case (ex:future-value q2)
                       (ex:future-cancelled (c) c))))
              (out "  (FUTURE-VALUE Q2) signals ~s, (EQ future Q2) ~s~%"
                   (type-of c) (eq (ex:future-cancelled-future c) q2)))
            (out "  (FUTURE-CONDITION Q2) signals ~s too~%"
                 (handler-case (ex:future-condition q2)
                   (ex:future-cancelled (c) (type-of c))))
            (out "  with USE-VALUE :SKIPPED => ~s~%"
                 (handler-bind ((ex:future-cancelled
                                  (lambda (c) (declare (ignore c))
                                    (invoke-restart 'use-value :skipped))))
                   (ex:future-value q2)))
            (gate-open! gate)
            (out "~%Gate open: running => ~s, Q1 and Q3 => ~s~%"
                 (ex:future-value running)
                 (mapcar (lambda (f) (ex:future-value f :timeout 5))
                         (remove q2 qs)))
            (out "  tasks that ran ~s~%" (recorded ran))
            (check (recorded ran) '(q1 q3) "q2 never ran")
            (out "  (FUTURE-CANCEL running) after it finished => ~s, state ~s~%"
                 (ex:future-cancel running) (ex:future-state running))))))))

;;; 6 ----------------------------------------------------------------------------

(defun demo-callbacks ()
  (section "6. Done callbacks"
    (let ((gate (make-gate)) (seen (make-recorder)) (main (thread-name)))
      (with-pool (pool :workers 1 :name "solo")
        (let* ((f (ex:executor-submit pool (lambda () (gate-wait gate) 5)))
               (q (ex:executor-submit pool (lambda () 6))))
          (gate-await-arrivals gate 1)
          (dolist (n '(1 2 3))
            (let ((n n))
              (ex:future-add-done-callback
               f (lambda (fut) (record seen (list :before n (thread-name) (ex:future-value fut)))))))
          (ex:future-add-done-callback
           q (lambda (fut) (record seen (list :cancel (thread-name) (ex:future-state fut)))))
          (out "Three callbacks on F (running), one on Q (queued). Cancel Q:~%")
          (ex:future-cancel q)
          (out "  ~s~%" (recorded seen))
          (gate-open! gate)
          (ex:future-value f)
          (sleep 0.05)                  ; the callbacks run after FUTURE-VALUE wakes
          (out "Gate open; F's callbacks ran in order, on the worker:~%")
          (dolist (r (rest (recorded seen))) (out "  ~s~%" r))
          (check (mapcar #'second (rest (recorded seen))) '(1 2 3) "registration order")
          (check (remove-duplicates (mapcar #'third (rest (recorded seen))) :test #'equal)
                 '("solo-1") "on the worker")
          (let ((r (ex:future-add-done-callback
                    f (lambda (fut) (record seen (list :after (thread-name) (ex:future-value fut)))))))
            (out "Added after F finished: runs at once on ~s: ~s~%  returns F: ~s~%"
                 main (car (last (recorded seen))) (eq r f))
            (check (second (car (last (recorded seen)))) main "after: caller thread"))
          (let ((warned nil))
            (handler-bind ((warning (lambda (w)
                                      (setf warned (princ-to-string w))
                                      (muffle-warning w))))
              (ex:future-add-done-callback f (lambda (fut) (declare (ignore fut))
                                               (error "callback bug"))))
            (out "A callback that signals an error is WARNed and ignored:~%  cl-stack-executors: done callback <the lambda> ~a~%"
                 (and warned (subseq warned (or (search "failed:" warned) 0))))
            (check (and warned (search "callback bug" warned) t) t "callback error warned")))))))

;;; 7 ----------------------------------------------------------------------------

(defun named-jobs (pool rec t0)
  "Submit a 0.3, b 0.1, c 0.4, d 0.2 s; return the futures in submit order."
  (loop for (name s) in '((a 0.3) (b 0.1) (c 0.4) (d 0.2))
        collect (ex:executor-submit pool (sleeper s name rec name t0))))

(defun demo-as-completed ()
  (section "7. AS-COMPLETED: completion order against submit order"
    (with-pool (pool :workers 4 :name "pool")
      (let* ((t0 (clock))
             (fs (named-jobs pool nil t0))
             (order '()))
        (ex:as-completed (lambda (f) (push (list (ex:future-value f) (elapsed t0)) order)) fs)
        (setf order (reverse order))
        (out "submit order     ~s (sleeping 0.3 0.1 0.4 0.2 s)~%" (mapcar #'ex:future-value fs))
        (out "as-completed     ~s~%" (mapcar #'first order))
        (out "delivered at     ~{~,2f~^ ~} s~%" (mapcar #'second order))
        (check (mapcar #'first order) '(b d a c) "completion order"))
      (let* ((fs (named-jobs pool nil (clock)))
             (calls 0))
        (ex:as-completed (lambda (f) (declare (ignore f)) (incf calls))
                         (append fs fs (list (first fs))))
        (out "~%Nine entries naming four futures: FUNCTION ran ~d times (duplicates dropped)~%" calls)
        (check calls 4 "dedup")
        (let ((calls 0))
          (ex:as-completed (lambda (f) (declare (ignore f)) (incf calls)) fs)
          (out "All four already finished: delivered at once, ~d calls~%" calls)))
      (out "~%:TIMEOUT 0.15 for the whole call; the handler picks a restart:~%")
      (dolist (restart '(ex:give-up use-value ex:keep-waiting))
        (let* ((t0 (clock))
               (fs (named-jobs pool nil t0))
               (got '())
               (first-pending nil)
               (result (handler-bind ((ex:future-timeout
                                        (lambda (c)
                                          (setf first-pending (ex:future-timeout-future c))
                                          (case restart
                                            (ex:give-up (invoke-restart 'ex:give-up))
                                            (use-value (invoke-restart 'use-value :partial))
                                            (t (invoke-restart 'ex:keep-waiting nil))))))
                         (ex:as-completed (lambda (f) (push (ex:future-value f) got)) fs
                                          :timeout 0.15))))
          (mapc #'ex:future-value fs)
          (out "  ~13a delivered ~s, returned ~s (the condition named ~s)~%"
               restart (reverse got) result (ex:future-value first-pending)))))))

;;; 8 ----------------------------------------------------------------------------

(defun counts (done not-done)
  (list (length done) (length not-done)))

(defun demo-wait-all ()
  (section "8. WAIT-ALL: return-when modes and a timeout that never signals"
    (with-pool (pool :workers 4 :name "pool")
      (let* ((t0 (clock))
             (fs (list (ex:executor-submit pool (sleeper 0.1 1))
                       (ex:executor-submit pool (sleeper 0.3 2))
                       (ex:executor-submit pool (sleeper 0.2 3)))))
        (multiple-value-bind (done not-done) (ex:wait-all fs)
          (out ":all-completed     done/not-done ~s after ~,2f s~%" (counts done not-done) (elapsed t0))
          (check (counts done not-done) '(3 0) "all")))
      (let* ((t0 (clock))
             (fast (ex:executor-submit pool (sleeper 0.1 :fast)))
             (slow (ex:executor-submit pool (sleeper 0.5 :slow))))
        (multiple-value-bind (done not-done)
            (ex:wait-all (list fast slow) :return-when :first-completed)
          (out ":first-completed   done/not-done ~s after ~,2f s, done = ~s~%"
               (counts done not-done) (elapsed t0) (mapcar #'ex:future-value done))
          (check (counts done not-done) '(1 1) "first-completed")))
      (let* ((t0 (clock))
             (bad (ex:executor-submit pool (lambda () (sleep 0.1) (error 'boom :tag "w"))))
             (ok (ex:executor-submit pool (sleeper 0.6 :ok))))
        (multiple-value-bind (done not-done)
            (ex:wait-all (list bad ok) :return-when :first-exception)
          (out ":first-exception   done/not-done ~s after ~,2f s, done = ~s~%"
               (counts done not-done) (elapsed t0) (mapcar #'ex:future-state done))
          (check (counts done not-done) '(1 1) "first-exception")))
      (let* ((t0 (clock))
             (fs (list (ex:executor-submit pool (sleeper 0.1 1))
                       (ex:executor-submit pool (sleeper 0.2 2)))))
        (multiple-value-bind (done not-done)
            (ex:wait-all fs :return-when :first-exception)
          (out ":first-exception, no failure: done/not-done ~s after ~,2f s (waits for all)~%"
               (counts done not-done) (elapsed t0))))
      (let* ((t0 (clock))
             (s (ex:executor-submit pool (sleeper 0.6 :late))))
        (multiple-value-bind (done not-done) (ex:wait-all (list s) :timeout 0.1)
          (out ":timeout 0.1       done/not-done ~s after ~,2f s, no condition~%"
               (counts done not-done) (elapsed t0))
          (check (counts done not-done) '(0 1) "timeout"))
        (multiple-value-bind (done not-done) (ex:wait-all (list s s s))
          (out "the same future three times: done/not-done ~s~%" (counts done not-done))
          (check (counts done not-done) '(1 0) "dedup"))))))

;;; 9 ----------------------------------------------------------------------------

(defun demo-pmap ()
  (section "9. PMAP: input order, one deadline, the first failure cancels the rest"
    (with-pool (pool :workers 4 :name "pool")
      (let* ((rec (make-recorder)) (t0 (clock))
             (delays '(0.3 0.2 0.1 0.0))
             (r (ex:pmap pool (lambda (s) (sleep s) (record rec s) s) delays)))
        (out "delays           ~s~%" delays)
        (out "finished in      ~s~%" (recorded rec))
        (out "PMAP result      ~s after ~,2f s (input order)~%" r (elapsed t0))
        (check r delays "pmap order"))
      (let* ((t0 (clock))
             (r (ex:pmap (ex:make-inline-executor) (lambda (s) (sleep s) s) '(0.3 0.2 0.1 0.0))))
        (out "same on inline   ~s after ~,2f s (serial)~%" r (elapsed t0)))
      (out "PMAP over NIL    ~s~%" (ex:pmap pool #'identity '())))
    (out "~%One worker, items 1..6; item 3 signals BOOM, the others sleep 0.1 s.~%")
    (flet ((run (handlers)
             (let ((ran (make-recorder)) (err nil))
               (with-pool (pool :workers 1 :name "solo")
                 (let ((r (handler-case
                              (funcall handlers
                                       (lambda ()
                                         (ex:pmap pool
                                                  (lambda (x)
                                                    (record ran x)
                                                    (when (= x 3)
                                                      (error (setf err (make-condition 'boom :tag "item 3"))))
                                                    (sleep 0.1)
                                                    x)
                                                  '(1 2 3 4 5 6))))
                            (boom (c) (list :signalled c (eq c err))))))
                   (list r (recorded ran)))))))
      (destructuring-bind (r ran) (run #'funcall)
        (out "  no handler: ~a; (EQ task's condition) ~s~%  items that ran ~s; 5 and 6 were cancelled~%"
             (second r) (third r) ran)
        (check ran '(1 2 3 4) "ran 1-4"))
      (destructuring-bind (r ran)
          (run (lambda (thunk)
                 (handler-bind ((boom (lambda (c) (declare (ignore c))
                                        (invoke-restart 'use-value :replaced)))
                                (ex:future-cancelled (lambda (c) (declare (ignore c))
                                                       (invoke-restart 'use-value :cancelled))))
                   (funcall thunk))))
        (out "  USE-VALUE :REPLACED on BOOM, USE-VALUE :CANCELLED on FUTURE-CANCELLED:~%    => ~s, ran ~s~%"
             r ran)
        (check r '(1 2 :replaced 4 :cancelled :cancelled) "use-value map")))
    (out "~%Two workers, delays (0.1 0.1 0.5 0.5), :TIMEOUT 0.3 for the whole call:~%")
    (dolist (restart '(ex:give-up use-value ex:keep-waiting))
      (with-pool (pool :workers 2 :name "pool")
        (let* ((t0 (clock)) (signals 0)
               (r (handler-bind ((ex:future-timeout
                                   (lambda (c) (declare (ignore c))
                                     (incf signals)
                                     (case restart
                                       (ex:give-up (invoke-restart 'ex:give-up))
                                       (use-value (invoke-restart 'use-value :late))
                                       (t (invoke-restart 'ex:keep-waiting nil))))))
                    (ex:pmap pool (lambda (s) (sleep s) s) '(0.1 0.1 0.5 0.5) :timeout 0.3))))
          (out "  ~13a => ~s after ~,2f s, ~d signal~:p~%" restart r (elapsed t0) signals))))))

;;; 10 ---------------------------------------------------------------------------

(defun demo-shutdown ()
  (section "10. EXECUTOR-SHUTDOWN: drain, :CANCEL-FUTURES, :WAIT NIL, submit after"
    (let* ((ran (make-recorder))
           (pool (ex:make-thread-pool :workers 1 :name "solo"))
           (fs (loop for i below 4
                     collect (let ((i i))
                               (ex:executor-submit pool (lambda () (sleep 0.05) (record ran i))))))
           (t0 (clock)))
      (ex:executor-shutdown pool)
      (out "drain (default): 4 queued jobs of 0.05 s; shutdown returned after ~,2f s~%" (elapsed t0))
      (out "  ran ~s, states ~s, running-p ~s~%"
           (recorded ran) (mapcar #'ex:future-state fs) (ex:executor-running-p pool))
      (check (recorded ran) '(0 1 2 3) "drain ran all")
      (out "  submit after shutdown: ~a~%"
           (handler-case (progn (ex:executor-submit pool (lambda () 1)) "accepted")
             (ex:executor-shutdown-error (c)
               (format nil "~s (~a)" (type-of c) (ex:executor-error-message c)))))
      (ex:executor-shutdown pool)
      (out "  a second shutdown is a no-op~%"))
    (let* ((gate (make-gate))
           (pool (ex:make-thread-pool :workers 1 :name "solo"))
           (first (ex:executor-submit pool (lambda () (gate-wait gate) (sleep 0.2) :first)))
           (callbacks (make-recorder))
           (rest (loop repeat 3 collect (ex:executor-submit pool (lambda () :rest)))))
      (dolist (f rest)
        (ex:future-add-done-callback f (lambda (f) (record callbacks (ex:future-state f)))))
      (gate-await-arrivals gate 1)
      (gate-open! gate)
      (let ((t0 (clock)))
        (ex:executor-shutdown pool :cancel-futures t)
        (out "~%:cancel-futures t: one running (0.2 s), three queued; returned after ~,2f s~%"
             (elapsed t0)))
      (out "  running => ~s; queued ~s; their callbacks saw ~s~%"
           (ex:future-value first) (mapcar #'ex:future-state rest) (recorded callbacks))
      (check (mapcar #'ex:future-state rest) '(:cancelled :cancelled :cancelled) "cancel-futures"))
    (let* ((pool (ex:make-thread-pool :workers 2 :name "pool"))
           (f (ex:executor-submit pool (sleeper 0.3 :done-later)))
           (t0 (clock)))
      (sleep 0.02)
      (ex:executor-shutdown pool :wait nil)
      (out "~%:wait nil: returned after ~,2f s with the task ~s~%" (elapsed t0) (ex:future-state f))
      (ex:executor-shutdown pool :wait t)
      (out "  a later :wait t joined the workers after ~,2f s; task ~s => ~s~%"
           (elapsed t0) (ex:future-state f) (ex:future-value f)))
    (let ((inline (ex:make-inline-executor)))
      (ex:executor-shutdown inline)
      (out "~%inline executor after shutdown: ~s~%"
           (handler-case (ex:executor-submit inline (lambda () 1))
             (ex:executor-shutdown-error (c) (type-of c)))))
    (with-pool (pool :workers 1 :name "solo")
      (let* ((runner (ex:executor-runner pool))
             (f (funcall runner (lambda () :via-runner))))
        (out "EXECUTOR-RUNNER (event-protocol's :executor shape) returns the future: ~s => ~s~%"
             (type-of f) (ex:future-value f))))))
