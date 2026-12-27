(in-package #:harness-demos-task-groups)

;;; event-protocol 0.5.0: cancel tokens and task groups (event-protocol#32).

(defparameter +long+ 1.0)
(defparameter +short+ 0.01)

(defvar *checks* 0)
(defvar *mismatches* '())

(defun out (fmt &rest args)
  (apply #'format t fmt args)
  (finish-output))

(defun section (title)
  (out "~%~78,,,'=A~%== ~A~%~78,,,'=A~%" "" title ""))

(defun check (label ok)
  "Count a check; print and remember a mismatch."
  (incf *checks*)
  (unless ok
    (push label *mismatches*)
    (out "  !! MISMATCH: ~A~%" label))
  ok)

(defun now () (get-internal-real-time))

(defun since (start)
  (float (/ (- (get-internal-real-time) start) internal-time-units-per-second)))

(defun backends ()
  (list (cons "libuv" (event-backend-libuv:make-libuv-backend))
        (cons "libev" (event-backend-libev:make-libev-backend))))

(defmacro with-loop ((backend) &body body)
  "Run BODY with a fresh loop of BACKEND bound; close it afterwards."
  (let ((b (gensym "B")))
    `(let* ((,b ,backend)
            (ev:*event-backend* ,b)
            (ev:*event-loop* (ev:make-event-loop ,b)))
       (unwind-protect (progn ,@body)
         (ev:close-event-loop ,b ev:*event-loop*)))))

(defun message-of (c)
  "C's text: an EVENT-ERROR's message (its report adds backend / loop / handle)."
  (if (and (typep c 'ev:event-error) (not (typep c 'evp:task-group-error)))
      (or (ev:event-error-message c) (princ-to-string c))
      (substitute #\Space #\Newline (princ-to-string c))))

(defun describe-condition (c)
  (format nil "~(~A~): ~A" (type-of c) (message-of c)))

(defun settled-state (promise)
  "Attach to PROMISE; a function returning :PENDING, :RESOLVED or :REJECTED."
  (let ((state :pending))
    (bb:attach-errback promise (lambda (c) (declare (ignore c)) (setf state :rejected)))
    (bb:attach promise (lambda (&rest vs) (declare (ignore vs)) (setf state :resolved)))
    (lambda () state)))

(define-condition boom (error)
  ((text :initarg :text :reader boom-text))
  (:report (lambda (c s) (format s "~A" (boom-text c)))))

;;; --------------------------------------------------------------------------
;;; 1. Tokens without a loop

(defun demo-tokens ()
  (section "1. Cancel tokens: reasons, ON-CANCEL, CHECK-CANCEL, :PARENT")
  (out "A token needs no loop until it has a deadline. Everything here runs on~%~
        plain function calls.~%~%")
  ;; 1a. callbacks and the reason
  (let* ((tok (ev:make-cancel-token))
         (seen '())
         (r1 (ev:on-cancel tok (lambda (r) (push (list :f1 (message-of r)) seen))))
         (r2 (ev:on-cancel tok (lambda (r) (push (list :f2 (message-of r)) seen))))
         (r3 (ev:on-cancel tok (lambda (r) (push (list :f3 (message-of r)) seen)))))
    (declare (ignore r1 r3))
    (ev:remove-on-cancel tok r2)
    (out "a) on-cancel f1, f2, f3; remove-on-cancel f2; canceled-p ~A~%"
         (ev:cancel-token-canceled-p tok))
    (ev:request-cancel tok (make-condition 'ev:event-canceled :message "user pressed stop"))
    (out "   request-cancel with \"user pressed stop\": callbacks ran ~{~A~^, ~}~%"
         (mapcar (lambda (e) (format nil "~(~A~) (~A)" (first e) (second e))) (reverse seen)))
    (check "callbacks in registration order, removed one skipped"
           (equal (mapcar #'first (reverse seen)) '(:f1 :f3)))
    (ev:request-cancel tok (make-condition 'ev:event-canceled :message "second reason"))
    (out "   a second request-cancel: reason is still ~S, callbacks ran ~D time~:P in all~%"
         (message-of (ev:cancel-token-reason tok)) (length seen))
    (check "first reason kept" (string= (message-of (ev:cancel-token-reason tok)) "user pressed stop"))
    (let* ((late '())
           (reg (ev:on-cancel tok (lambda (r) (push (message-of r) late)))))
      (out "   on-cancel on a canceled token runs at once: ran ~S, registration ~S~%" late reg)
      (check "late on-cancel runs now" (and (equal late '("user pressed stop")) (null reg)))))
  ;; 1b. default reason, check-cancel
  (let ((tok (ev:make-cancel-token)))
    (out "~%b) check-cancel before cancel: ~S~%" (ev:check-cancel tok))
    (ev:request-cancel tok)
    (let ((caught nil) (seen-by-bind nil))
      (handler-case
          (handler-bind ((ev:event-error
                           (lambda (c) (setf seen-by-bind (type-of c)))))
            (ev:check-cancel tok))
        (ev:event-canceled (c) (setf caught c)))
      (out "   after (request-cancel tok) with no reason: check-cancel signals ~A~%"
           (describe-condition caught))
      (out "   a handler-bind on EVENT-ERROR saw it first (~(~A~)); handler-case on EVENT-CANCELED caught it~%"
           seen-by-bind)
      (check "check-cancel signals the default event-canceled"
             (and (typep caught 'ev:event-canceled) (eq seen-by-bind 'ev:event-canceled))))
    (out "   check-cancel of NIL (no token): ~S~%" (ev:check-cancel nil)))
  ;; 1c. a callback that signals
  (let ((tok (ev:make-cancel-token)) (ran '()))
    (ev:on-cancel tok (lambda (r) (declare (ignore r)) (push :f1 ran) (error 'boom :text "f1 broke")))
    (ev:on-cancel tok (lambda (r) (declare (ignore r)) (push :f2 ran)))
    (let ((err (handler-case (progn (ev:request-cancel tok) nil)
                 (error (e) e))))
      (out "~%c) f1 signals \"f1 broke\": f2 still ran (~{~(~A~)~^, ~}); request-cancel then signals ~S;~%~
            ~3Tthe token is canceled: ~A~%"
           (reverse ran) (princ-to-string err) (ev:cancel-token-canceled-p tok))
      (check "every callback runs, the error reaches the caller"
             (and (equal (reverse ran) '(:f1 :f2)) (typep err 'boom) (ev:cancel-token-canceled-p tok)))))
  ;; 1d. parents
  (let* ((parent (ev:make-cancel-token))
         (c1 (ev:make-cancel-token :parent parent))
         (c2 (ev:make-cancel-token :parent parent))
         (c3 (ev:make-cancel-token :parent parent))
         (grandchild (ev:make-cancel-token :parent c2)))
    (ev:request-cancel c1)
    (out "~%d) parent with children c1, c2, c3 and c2's child g~%")
    (out "   cancel c1: c1 ~A, parent ~A, c2 ~A~%"
         (ev:cancel-token-canceled-p c1) (ev:cancel-token-canceled-p parent)
         (ev:cancel-token-canceled-p c2))
    (check "child cancel leaves parent" (not (ev:cancel-token-canceled-p parent)))
    (ev:close-cancel-token c3)
    (let ((reason (make-condition 'ev:event-canceled :message "shutdown")))
      (ev:request-cancel parent reason)
      (out "   close-cancel-token c3, then cancel parent with \"shutdown\":~%")
      (out "     c2 ~A (same reason object: ~A), g ~A (same: ~A), c3 ~A (closed: unlinked)~%"
           (ev:cancel-token-canceled-p c2) (eq (ev:cancel-token-reason c2) reason)
           (ev:cancel-token-canceled-p grandchild) (eq (ev:cancel-token-reason grandchild) reason)
           (ev:cancel-token-canceled-p c3))
      (check "parent reason flows to children and grandchildren"
             (and (eq (ev:cancel-token-reason c2) reason)
                  (eq (ev:cancel-token-reason grandchild) reason)
                  (not (ev:cancel-token-canceled-p c3))))))
  ;; 1e. no loop for a deadline
  (let ((err (handler-case (progn (ev:cancel-after (ev:make-cancel-token) 1 :backend nil :loop nil) nil)
               (error (e) e))))
    (out "~%e) cancel-after with no loop bound: ~A~%" (describe-condition err))
    (check "cancel-after needs a loop" (typep err 'ev:event-error))))

;;; --------------------------------------------------------------------------
;;; 2. Deadlines and :TOKEN on promises (per backend)

(defun demo-deadlines (name backend)
  (out "~%-- ~A --~%" name)
  ;; 2a. :timeout on a token, through AWAIT's work
  (with-loop (backend)
    (let* ((tok (ev:make-cancel-token :timeout 0.05))
           (start (now))
           (err (handler-case (progn (evp:await (evp:sleep-promise ev:*event-loop* +long+ :token tok)) nil)
                  (error (e) e)))
           (took (since start)))
      (out "a) (make-cancel-token :timeout 0.05), a 1 s sleep-promise with :token:~%~
            ~3T~A after ~,3F s; event-timeout-seconds ~A; an event-canceled too: ~A~%"
           (describe-condition err) took (ev:event-timeout-seconds err) (typep err 'ev:event-canceled))
      (check (format nil "~A token :timeout" name)
             (and (typep err 'ev:event-timeout) (< 0.04 took 0.5)))))
  ;; 2b. cancel-after re-arms; a child inherits the deadline
  (with-loop (backend)
    (let* ((tok (ev:make-cancel-token))
           (child (ev:make-cancel-token :parent tok))
           (start (now)))
      (ev:cancel-after tok 0.5)
      (ev:cancel-after tok 0.03)
      (let* ((err (handler-case (progn (evp:await (evp:sleep-promise ev:*event-loop* +long+ :token child)) nil)
                    (error (e) e)))
             (took (since start)))
        (out "b) cancel-after 0.5 s, then cancel-after 0.03 s (replaces it); the sleep holds a child token:~%~
              ~3T~A after ~,3F s; child's reason is the parent's: ~A~%"
             (describe-condition err) took (eq (ev:cancel-token-reason child) (ev:cancel-token-reason tok)))
        (check (format nil "~A cancel-after re-arm + parent deadline" name)
               (and (typep err 'ev:event-timeout) (< took 0.4)
                    (eq (ev:cancel-token-reason child) (ev:cancel-token-reason tok)))))))
  ;; 2c. sleep-promise canceled by a timer callback
  (with-loop (backend)
    (let* ((tok (ev:make-cancel-token))
           (start (now))
           (p (evp:sleep-promise ev:*event-loop* +long+ :token tok)))
      (ev:sleep* backend ev:*event-loop* 0.02
                 :callback (lambda () (ev:request-cancel tok (make-condition 'ev:event-canceled :message "timer said stop"))))
      (let* ((err (handler-case (progn (evp:await p) nil) (error (e) e)))
             (took (since start)))
        (out "c) sleep-promise 1 s :token, canceled from a 0.02 s timer: ~A after ~,3F s~%"
             (describe-condition err) took)
        (check (format nil "~A sleep :token" name) (and (typep err 'ev:event-canceled) (< took 0.5))))))
  ;; 2d. defer-promise canceled before the loop runs
  (with-loop (backend)
    (let* ((tok (ev:make-cancel-token))
           (ran nil)
           (p (evp:defer-promise ev:*event-loop* (lambda () (setf ran t) :ran) :token tok)))
      (ev:request-cancel tok)
      (let ((err (handler-case (progn (evp:await p) nil) (error (e) e))))
        ;; run the loop once more so a deferred call that was not canceled would run
        (evp:await (evp:sleep-promise ev:*event-loop* 0.02))
        (out "d) defer-promise :token, canceled before the loop runs: ~A; the function ran: ~A~%"
             (describe-condition err) ran)
        (check (format nil "~A defer :token" name) (and (typep err 'ev:event-canceled) (not ran))))))
  ;; 2e. submit-promise: the promise rejects, the thunk runs on
  (with-loop (backend)
    (let* ((tok (ev:make-cancel-token :timeout 0.02))
           (done-at nil)
           (start (now))
           (p (evp:submit-promise ev:*event-loop*
                                  (lambda () (sleep 0.2) (setf done-at (since start)) :done)
                                  :token tok))
           (err (handler-case (progn (evp:await p) nil) (error (e) e)))
           (took (since start)))
      (out "e) submit-promise (a 0.2 s thunk on the pool) :token with a 0.02 s deadline:~%~
            ~3T~A after ~,3F s; thunk finished then: ~A~%"
           (describe-condition err) took (and done-at t))
      (sleep 0.3)
      (out "~3T0.3 s later the thunk has finished (at ~,2F s): cancellation is cooperative~%"
           done-at)
      (check (format nil "~A submit :token" name)
             (and (typep err 'ev:event-timeout) (< took 0.15) done-at (> done-at 0.15)))))
  ;; 2f. await :token leaves the promise alone
  (with-loop (backend)
    (let* ((tok (ev:make-cancel-token :timeout 0.03))
           (p (evp:sleep-promise ev:*event-loop* +long+))
           (state (settled-state p))
           (start (now))
           (err (handler-case (progn (evp:await p :token tok) nil) (error (e) e)))
           (took (since start))
           (still (funcall state)))
      (out "f) (await p :token tok), tok with a 0.03 s deadline, p a 1 s sleep without a token:~%~
            ~3T~A after ~,3F s; p is still ~(~A~) (pass the token to the work too)~%"
           (describe-condition err) took still)
      (evp:cancel-promise p)
      (check (format nil "~A await :token" name)
             (and (typep err 'ev:event-timeout) (< took 0.5) (eq still :pending)))))
  ;; 2g. a token canceled before the promise is made
  (with-loop (backend)
    (let* ((tok (ev:request-cancel (ev:make-cancel-token)
                                   (make-condition 'ev:event-canceled :message "already off")))
           (p (evp:sleep-promise ev:*event-loop* +long+ :token tok))
           (state (funcall (settled-state p))))
      (out "g) sleep-promise with a token canceled beforehand: ~(~A~) before the loop runs; await: ~A~%"
           state
           (handler-case (progn (evp:await p) "no error") (error (e) (describe-condition e))))
      (check (format nil "~A pre-canceled token" name) (eq state :rejected)))))

;;; --------------------------------------------------------------------------
;;; 3. Task groups against asyncio.TaskGroup

(defstruct tlog (completed '()) (canceled '()))

(defun track (log name promise)
  "PROMISE, noting NAME in LOG as completed or canceled (the Python `track`)."
  (bb:catcher
   (bb:attach promise (lambda (&rest vs)
                        (push name (tlog-completed log))
                        (values-list vs)))
   (ev:event-canceled (e) (push name (tlog-canceled log)) (error e))
   (error (e) (error e))))

(defun sleep-then (tok seconds value)
  (bb:attach (evp:sleep-promise ev:*event-loop* seconds :token tok) (lambda () value)))

(defun sleep-then-fail (tok seconds text)
  (bb:attach (evp:sleep-promise ev:*event-loop* seconds :token tok)
             (lambda () (error 'boom :text text))))

(defun child (log name fn)
  (lambda (tok) (track log name (funcall fn tok))))

(defun errors-of (c)
  (mapcar (lambda (e)
            (if (typep e 'evp:task-group-error)
                (format nil "(group ~{~A~^ ~})" (errors-of e))
                (princ-to-string e)))
          (evp:task-group-errors c)))

(defun fmt-set (names)
  (format nil "{~{~A~^,~}}" (sort (copy-list names) #'string<)))

(defun summary (outcome log &key results errors)
  (with-output-to-string (s)
    (format s "~(~A~)" outcome)
    (when (eq outcome :ok)
      (format s " (~{~(~A~)~^ ~})" results))
    (when errors (format s " [~{~A~^; ~}]" errors))
    (format s " completed=~A canceled=~A" (fmt-set (tlog-completed log)) (fmt-set (tlog-canceled log)))))

(defun run-scenario (fn)
  "FN of a log, running a WITH-TASK-GROUP; (values summary seconds condition)."
  (let ((log (make-tlog)) (start (now)) (condition nil) s)
    (handler-case (setf s (summary :ok log :results (funcall fn log)))
      (evp:task-group-error (e) (setf condition e s (summary :group-error log :errors (errors-of e))))
      (ev:event-timeout (e) (setf condition e s (summary :timeout log)))
      (ev:event-canceled (e) (setf condition e s (summary :canceled log))))
    (values s (since start) condition)))

(defun tg-all-ok (log)
  (evp:with-task-group (g)
    (evp:spawn-task g (child log "a" (lambda (tok) (sleep-then tok 0.03 "a"))))
    (evp:spawn-task g (child log "b" (lambda (tok) (sleep-then tok 0.01 "b"))))
    (evp:spawn-task g (child log "c" (lambda (tok) (sleep-then tok 0.02 "c"))))))

(defun tg-first-failure (log)
  (evp:with-task-group (g)
    (evp:spawn-task g (child log "slow1" (lambda (tok) (sleep-then tok +long+ "slow1"))))
    (evp:spawn-task g (child log "bad" (lambda (tok) (sleep-then-fail tok +short+ "boom"))))
    (evp:spawn-task g (child log "slow2" (lambda (tok) (sleep-then tok +long+ "slow2"))))))

(defun tg-same-tick (log)
  (evp:with-task-group (g)
    (evp:spawn-task g (child log "x" (lambda (tok) (declare (ignore tok)) (error 'boom :text "x failed"))))
    (evp:spawn-task g (child log "y" (lambda (tok) (declare (ignore tok)) (error 'boom :text "y failed"))))
    (evp:spawn-task g (child log "slow" (lambda (tok) (sleep-then tok +long+ "slow"))))))

(defun tg-one-canceled (log)
  (let (b)
    (evp:with-task-group (g)
      (evp:spawn-task g (child log "a" (lambda (tok) (sleep-then tok 0.03 "a"))))
      (setf b (evp:spawn-task g (child log "b" (lambda (tok) (sleep-then tok +long+ "b")))))
      (evp:spawn-task g (child log "c" (lambda (tok)
                                         (bb:attach (evp:sleep-promise ev:*event-loop* +short+ :token tok)
                                                    (lambda () (evp:cancel-promise b) "c"))))))))

(defun tg-nested (log)
  (evp:with-task-group (g)
    (evp:spawn-task g (child log "outer-slow" (lambda (tok) (sleep-then tok +long+ "outer-slow"))))
    (evp:spawn-task g (child log "inner"
                             (lambda (tok)
                               (evp:task-group
                                (lambda (g2)
                                  (evp:spawn-task g2 (child log "inner-bad" (lambda (tok) (sleep-then-fail tok +short+ "inner boom"))))
                                  (evp:spawn-task g2 (child log "inner-slow" (lambda (tok) (sleep-then tok +long+ "inner-slow")))))
                                :token tok))))))

(defun tg-group-timeout (log)
  (evp:with-task-group (g :timeout 0.05)
    (evp:spawn-task g (child log "s1" (lambda (tok) (sleep-then tok +long+ "s1"))))
    (evp:spawn-task g (child log "s2" (lambda (tok) (sleep-then tok +long+ "s2"))))))

(defvar *thread-note* nil)

(defun tg-thread-cancel (log)
  (let* ((tok (ev:make-cancel-token))
         (backend ev:*event-backend*)
         (loop ev:*event-loop*)
         (loop-thread (bt:current-thread))
         (canceler (bt:make-thread
                    (lambda ()
                      (sleep 0.05)
                      (ev:wake-call backend loop
                                    (lambda ()
                                      (setf *thread-note* (eq (bt:current-thread) loop-thread))
                                      (ev:request-cancel
                                       tok (make-condition 'ev:event-canceled
                                                           :message "stopped from another thread")))))
                    :name "canceler")))
    (unwind-protect
         (evp:with-task-group (g :token tok)
           (evp:spawn-task g (child log "s1" (lambda (tok) (sleep-then tok +long+ "s1"))))
           (evp:spawn-task g (child log "s2" (lambda (tok) (sleep-then tok +long+ "s2")))))
      (bt:join-thread canceler))))

(defvar *closed-notes* nil)

(defun tg-closed (log)
  (let ((notes '()) (group nil) (result nil))
    (handler-case
        (evp:with-task-group (g)
          (setf group g)
          (evp:spawn-task g (child log "spawner"
                                   (lambda (tok)
                                     (ev:on-cancel tok (lambda (r)
                                                         (declare (ignore r))
                                                         (handler-case
                                                             (progn (evp:spawn-task g (lambda (tok) (sleep-then tok +short+ "late")))
                                                                    (push "spawned" notes))
                                                           (evp:task-group-closed (e)
                                                             (push "closed-while-canceling" notes)
                                                             (push (format nil "while canceling: ~A" (describe-condition e))
                                                                   *closed-notes*)))))
                                     (sleep-then tok +long+ "spawner"))))
          (evp:spawn-task g (child log "bad" (lambda (tok) (sleep-then-fail tok +short+ "boom")))))
      (evp:task-group-error (e) (setf result e)))
    (push (format nil "state after the group: ~(~S~)" (evp:task-group-state group)) *closed-notes*)
    (handler-case (progn (evp:spawn-task group (lambda (tok) (declare (ignore tok)) :after))
                         (push "spawned-after-done" notes))
      (evp:task-group-closed (e)
        (push "closed-when-done" notes)
        (push (format nil "when done: ~A" (describe-condition e)) *closed-notes*)))
    (values result (reverse notes))))

(defun run-closed ()
  (let ((log (make-tlog)) (start (now)))
    (multiple-value-bind (err notes) (tg-closed log)
      (values (format nil "~A notes=~{~A~^,~}"
                      (summary :group-error log :errors (errors-of err)) notes)
              (since start) err))))

(defun run-ignores-token ()
  (let* ((log (make-tlog)) (start (now)) (finished nil) s)
    (handler-case
        (evp:with-task-group (g)
          (evp:spawn-task g (child log "worker"
                                   (lambda (tok)
                                     (bb:attach (evp:submit-promise ev:*event-loop*
                                                                    (lambda () (sleep 0.3) (setf finished (since start)))
                                                                    :token tok)
                                                (lambda (v) (declare (ignore v)) "worker")))))
          (evp:spawn-task g (child log "bad" (lambda (tok) (sleep-then-fail tok +short+ "boom")))))
      (evp:task-group-error (e) (setf s (summary :group-error log :errors (errors-of e)))))
    (let ((returned (since start))
          (done-at-return (and finished t)))
      (sleep 0.4)
      (values (format nil "~A work-done-at-return=~:[no~;yes~] work-done-later=~:[no~;yes~]"
                      s done-at-return finished)
              returned nil))))

(defparameter +scenarios+
  '(("all-ok" . tg-all-ok)
    ("first-failure" . tg-first-failure)
    ("same-tick-failures" . tg-same-tick)
    ("one-canceled" . tg-one-canceled)
    ("nested" . tg-nested)
    ("group-timeout" . tg-group-timeout)
    ("thread-cancel" . tg-thread-cancel)
    ("closed" . :closed)
    ("ignores-token" . :ignores-token)))

(defun python-lines ()
  "Run the asyncio twin; (values alist-of (name summary time) header source)."
  (let* ((dir (asdf:system-relative-pathname "harness-demos-task-groups" "python/"))
         (script (merge-pathnames "taskgroup_twin.py" dir))
         (text (handler-case
                   (uiop:run-program (list "uv" "run" "--no-project" "--python" "3.12" "python"
                                           (uiop:native-namestring script))
                                     :output :string :error-output nil)
                 (error () nil)))
         (source "live run of python/taskgroup_twin.py"))
    (unless text
      (setf text (uiop:read-file-string (merge-pathnames "python-output.txt" dir))
            source "python/python-output.txt (uv run failed)"))
    (let ((lines (remove "" (uiop:split-string text :separator '(#\Newline)) :test #'string=)))
      (values (mapcar (lambda (l) (uiop:split-string l :separator '(#\Tab))) (rest lines))
              (first lines) source))))

(defun lisp-scenario (key)
  (case key
    (:closed (run-closed))
    (:ignores-token (run-ignores-token))
    (t (run-scenario (symbol-function key)))))

(defun defer-order (backend)
  (with-loop (backend)
    (let ((order '()))
      (dolist (tag '("a" "b" "c"))
        (let ((tag tag)) (ev:defer backend ev:*event-loop* (lambda () (push tag order)))))
      (ev:run backend ev:*event-loop*)
      (format nil "~{~A~^ ~}" (reverse order)))))

(defun spawn-order (backend)
  (with-loop (backend)
    (let ((order '()))
      (evp:with-task-group (g)
        (dolist (tag '("x" "y" "z"))
          (let ((tag tag)) (evp:spawn-task g (lambda (tok) (declare (ignore tok)) (push tag order) tag)))))
      (format nil "~{~A~^ ~}" (reverse order)))))

(defun demo-task-groups (backends)
  (section "3. Task groups side by side with asyncio.TaskGroup")
  (multiple-value-bind (py header source) (python-lines)
    (out "Python side: ~A (~A).~%" header source)
    (out "Each scenario runs on a fresh loop per backend. A summary is the outcome, the~%~
          children's values in spawn order (ok) or the failures (group-error), and which~%~
          tracked children completed or were canceled. Times are not compared.~%")
    (out "Children sleep ~A s (long) or ~A s (short) on their token.~%" +long+ +short+)
    (flet ((row (who summary time verdict)
             (out "  ~7A ~A~@[  ~A~]~@[  ~A~]~%" who summary time verdict)))
      ;; defer / call_soon order first (libuv#42)
      (let ((py-order (second (assoc "call-soon-order" py :test #'string=))))
        (out "~%call-soon-order: three DEFERs (a, b, c), then RUN; Python loop.call_soon~%")
        (row "asyncio" py-order nil nil)
        (loop for (name . b) in backends
              for got = (defer-order b)
              do (row name got nil (if (string= got py-order) "same"
                                         (format nil "DIFFERS (event-backend-~A#~D)" name
                                                 (if (string= name "libuv") 42 31))))))
      (out "~%spawn-order: three SPAWN-TASKs (x, y, z); the order the children start~%")
      (loop for (name . b) in backends
            for got = (spawn-order b)
            do (row name got nil (if (string= got "x y z") "same as create_task" "DIFFERS"))
               (check (format nil "~A spawn order" name) (string= got "x y z")))
      (dolist (entry +scenarios+)
        (destructuring-bind (name . key) entry
          (let ((py-row (assoc name py :test #'string=)))
            (out "~%~A~%" name)
            (row "asyncio" (second py-row) (third py-row) nil)
            (loop for (bname . b) in backends
                  do (let ((*thread-note* nil) (*closed-notes* '()))
                       (multiple-value-bind (s time condition)
                           (with-loop (b) (lisp-scenario key))
                         (let ((same (string= s (second py-row))))
                           (row bname s (format nil "~,2Fs" time) (if same "same" "DIFFERS"))
                           (check (format nil "~A ~A matches asyncio" bname name) same))
                         (when condition
                           (out "          condition: ~A~%"
                                (substitute #\Space #\Newline (describe-condition condition))))
                         (when (typep condition 'ev:event-timeout)
                           (out "          event-timeout-seconds: ~A~%" (ev:event-timeout-seconds condition)))
                         (when *thread-note*
                           (out "          request-cancel ran on the loop thread (through wake-call): ~A~%" *thread-note*))
                         (dolist (n (reverse *closed-notes*))
                           (out "          ~A~%" n))))))))))
  (out "~%Lisp has no equivalent of an un-awaited coroutine: a group body is a plain~%~
        function, so `closed` spawns from the canceled child's ON-CANCEL callback, where~%~
        Python spawns from its CancelledError handler.~%"))

;;; --------------------------------------------------------------------------
;;; 4. Cancelling real work: an HTTP request

(defvar *client* nil)

(defun http-get-promise (url &key token)
  "Promise of an HTTP-RESPONSE for URL through SEND-ASYNC on the bound loop.
   With TOKEN, ON-CANCEL calls CANCEL-REQUEST (the bridge http-protocol#73
   would make built in). The second value is a cell: (:settled . what)."
  (let ((cell (list :pending)) promise)
    (setf promise
          (bb:with-promise (resolve reject)
            (let ((handle (hp:send-async hp:*http-backend* *client*
                                         (hp:make-http-request :url url :timeout 10)
                                         :callback (lambda (r)
                                                     (setf (car cell) (list :response (hp:response-status r)))
                                                     (unless (bb:promise-finished-p promise) (resolve r)))
                                         :error-callback (lambda (c)
                                                           (setf (car cell) (list :error (princ-to-string c)))
                                                           (unless (bb:promise-finished-p promise) (reject c))))))
              (when token
                (ev:on-cancel token (lambda (reason)
                                      (hp:cancel-request hp:*http-backend* handle)
                                      (unless (bb:promise-finished-p promise) (reject reason))))))))
    (values promise cell)))

(defun origin-line (record)
  (let ((r (cdr record)))
    (format nil "~A; ~:[~;client hung up at ~:*~,2F s; ~]~:[~;answered at ~:*~,2F s; ~]closed at ~,2F s"
            (getf r :request) (getf r :hung-up) (getf r :answered) (or (getf r :closed) -1))))

(defun demo-http (backends)
  (section "4. Cancelling real work: an HTTP request on a slow loopback origin")
  (out "The origin (127.0.0.1, a raw socket server) answers 2 s after it reads the~%~
        request, and watches the socket while it waits. Each request runs in a task~%~
        group with :timeout 0.2 through http-backend-async SEND-ASYNC on the bound loop.~%~
        Two ways to write the child (since 0.11.0 http-protocol also takes :token itself):~%~
        a) it returns the request's promise and ignores its token;~%~
        b) it bridges by hand: ON-CANCEL on its token calls CANCEL-REQUEST.~%")
  (setf hp:*http-backend* (hba:make-async-backend)
        *client* (hp:make-http-client hp:*http-backend*))
  (multiple-value-bind (port thread listener) (start-origin :delay 2.0)
    (declare (ignore thread))
    (unwind-protect
         (loop for (name . b) in backends
               do (out "~%-- ~A --~%" name)
                  (dolist (mode '(:ignore :bridge))
                    (setf *origin-log* '())
                    (with-loop (b)
                      (let* ((url (format nil "http://127.0.0.1:~D/slow/~(~A~)" port mode))
                             (start (now))
                             (cell nil)
                             (err (handler-case
                                      (progn
                                        (evp:with-task-group (g :timeout 0.2)
                                          (evp:spawn-task g (lambda (tok)
                                                              (multiple-value-bind (p c)
                                                                  (http-get-promise url :token (and (eq mode :bridge) tok))
                                                                (setf cell c)
                                                                p))))
                                        nil)
                                    (error (e) e)))
                             (took (since start)))
                        (out "~A) ~A~%" (if (eq mode :ignore) "a" "b")
                             (if (eq mode :ignore) "token ignored" "ON-CANCEL -> CANCEL-REQUEST"))
                        (out "   group: ~A after ~,2F s~%" (describe-condition err) took)
                        ;; keep the loop running so a request still in flight can finish
                        (evp:await (evp:sleep-promise ev:*event-loop* 2.3))
                        (out "   the request's own callback, 2.3 s later: ~(~S~)~%" (car cell))
                        (let ((records (wait-for-closed 1)))
                          (dolist (r records)
                            (out "   origin: ~A~%" (origin-line r)))
                          (let ((r (cdr (first records))))
                            (if (eq mode :ignore)
                                (check (format nil "~A http: ignored token, request ran on" name)
                                       (and (typep err 'ev:event-timeout) (getf r :answered)
                                            (eq (first (car cell)) :response)))
                                (check (format nil "~A http: bridge hangs up at the deadline" name)
                                       (and (typep err 'ev:event-timeout) (getf r :hung-up)
                                            (< (getf r :hung-up) 0.6)
                                            (eq (car cell) :pending))))))))))
      (stop-origin listener)))
  (out "~%With the bridge the socket closes at the deadline and the origin sees it;~%~
        without it the group gives up at 0.2 s but the request runs to its answer.~%"))

;;; ---------------------------------------------------------------------------
;;; 5. A worker thread blocked in a read (event-protocol 0.10.0, #53)

(defun read-one-byte (stream tok notes)
  "What a worker does: block in a read that TOK can end. The byte, or TOK's
reason signaled by CHECK-CANCEL. NOTES: (thread that ran the way out . what
REMOVE-ON-CANCEL said)."
  (let* ((registration (ev:on-cancel tok (lambda (reason)
                                           (declare (ignore reason))
                                           (setf (car notes) (bt:current-thread))
                                           (ios:deadline-stream-shutdown stream))))
         (byte (read-byte stream nil :end-of-file)))
    (setf (cdr notes) (ev:remove-on-cancel tok registration))
    (ev:check-cancel tok)
    byte))

(defun demo-worker-case (name backend listener mode)
  (let* ((stream (ios:socket-connect "127.0.0.1" (ios:socket-listener-port listener)))
         (peer (ios:socket-accept listener :timeout 5))
         (notes (list nil)) (start (now)) (took nil) (result nil))
    (unwind-protect
         (with-loop (backend)
           (let ((tok (ev:make-cancel-token :timeout 0.2)) (worker nil))
             (when (eq mode :canceled-before) (ev:request-cancel tok))
             (setf worker (bt:make-thread
                           (lambda ()
                             (setf result (handler-case (read-one-byte stream tok notes)
                                            (ev:event-canceled (c) c))
                                   took (since start)))
                           :name "blocked reader"))
             (when (eq mode :answers)
               (write-byte 42 peer)
               (finish-output peer))
             (ev:run backend ev:*event-loop*)
             (bt:join-thread worker)
             (let ((ran-on (cond ((null (car notes)) "nobody")
                                 ((eq (car notes) worker) "the worker")
                                 ((eq (car notes) (bt:current-thread)) "the loop's thread")
                                 (t "another thread"))))
               (out "~A~%" (ecase mode
                             (:silent "a) the server stays silent")
                             (:answers "b) the server answers at once")
                             (:canceled-before "c) the token is canceled before the worker registers")))
               (out "   worker: ~A after ~,1F s~%"
                    (if (typep result 'condition) (describe-condition result) result) took)
               (out "   shutdown run by ~A; remove-on-cancel ~A~%" ran-on (cdr notes))
               (check (format nil "~A worker: ~(~A~)" name mode)
                      (ecase mode
                        (:silent (and (typep result 'ev:event-timeout) (< 0.15 took 1.0)
                                      (string= ran-on "the loop's thread") (null (cdr notes))))
                        (:answers (and (eql result 42) (string= ran-on "nobody")
                                       (eq t (cdr notes))))
                        (:canceled-before (and (typep result 'ev:event-canceled) (< took 0.15)
                                               (string= ran-on "the worker")
                                               (null (cdr notes)))))))))
      (close stream :abort t)
      (close peer :abort t))))

(defun demo-cancel-scope (name backend listener call)
  "CALL, of a connected stream, blocks a worker thread inside WITH-IO-CANCEL; a
timer on the loop's thread cancels the token."
  (let* ((stream (ios:socket-connect "127.0.0.1" (ios:socket-listener-port listener)))
         (peer (ios:socket-accept listener :timeout 5))
         (start (now)) (took nil) (result nil))
    (unwind-protect
         (with-loop (backend)
           (let* ((tok (ev:make-cancel-token))
                  (worker (bt:make-thread
                           (lambda ()
                             (setf result (handler-case
                                              (ios:with-io-cancel (tok)
                                                (ecase call
                                                  (:read (read-byte stream))
                                                  (:accept (ios:socket-accept listener))))
                                            (ev:event-canceled (c) c))
                                   took (since start)))
                           :name "blocked worker")))
             (ev:sleep* backend ev:*event-loop* 0.2 :callback (lambda () (ev:request-cancel tok)))
             (ev:run backend ev:*event-loop*)
             (bt:join-thread worker)
             (write-byte 42 peer)
             (finish-output peer)
             (let ((after (ecase call
                            (:read (read-byte stream))
                            (:accept (and (ios:open-listener-p listener) :open)))))
               (out "   ~(~A~): ~A after ~,1F s; then ~A~%" call
                    (if (typep result 'condition) (describe-condition result) result) took
                    (ecase call
                      (:read (format nil "the same stream reads ~A" after))
                      (:accept (format nil "the listener is ~(~A~)" after))))
               (check (format nil "~A with-io-cancel: ~(~A~)" name call)
                      (and (typep result 'ev:event-canceled) (< 0.15 took 1.0)
                           (member after '(42 :open)) t)))))
      (close stream :abort t)
      (close peer :abort t))))

(defun demo-worker (backends)
  (section "5. A worker thread blocked in a read gets out through the token")
  (out "A loopback server accepts. A worker thread blocks in READ-BYTE with no timeout.~%~
        It has registered DEADLINE-STREAM-SHUTDOWN with ON-CANCEL from its own thread;~%~
        it knows the token and no loop. The token's deadline is 0.2 s.~%~
        d) uses WITH-IO-CANCEL instead (io-socket 0.18.0): no callback, and the stream~%~
        or listener stays usable.~%")
  (ios:with-listener (listener "127.0.0.1" 0)
    (loop for (name . b) in backends
          do (out "~%-- ~A --~%" name)
             (dolist (mode '(:silent :answers :canceled-before))
               (demo-worker-case name b listener mode))
             (out "d) inside WITH-IO-CANCEL, canceled by a timer on the loop at 0.2 s~%")
             (dolist (call '(:read :accept))
               (demo-cancel-scope name b listener call)))))

;;; --------------------------------------------------------------------------

(defun run-demos ()
  (setf *checks* 0 *mismatches* '())
  (out "event-protocol ~A, event-backend-libuv ~A, event-backend-libev ~A, http-backend-async ~A (~A ~A)~%"
       (asdf:component-version (asdf:find-system "event-protocol"))
       (asdf:component-version (asdf:find-system "event-backend-libuv"))
       (asdf:component-version (asdf:find-system "event-backend-libev"))
       (asdf:component-version (asdf:find-system "http-backend-async"))
       (lisp-implementation-type) (lisp-implementation-version))
  (let ((backends (backends)))
    (demo-tokens)
    (section "2. Deadlines and :TOKEN on sleep / defer / submit / await")
    (loop for (name . b) in backends do (demo-deadlines name b))
    (demo-task-groups backends)
    (demo-http backends)
    (demo-worker backends))
  (section "Summary")
  (out "~D checks, ~D mismatches~%" *checks* (length *mismatches*))
  (dolist (m (reverse *mismatches*)) (out "  - ~A~%" m))
  (values))
