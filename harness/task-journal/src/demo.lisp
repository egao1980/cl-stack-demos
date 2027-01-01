;;;; task-protocol 0.10.0 (egao1980/task-protocol#38): the in-memory journal
;;;; with several appending threads, the cost of an append, and
;;;; DELETE-TASK-EVENTS-BEFORE.

(in-package #:harness-demos-task-journal)

;;; Output and checks

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")

(defun out (control &rest args)
  (format t "~?~%" control args))

(defun banner (title)
  (out "~%== ~a" title))

(defun check (actual expected label)
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (equal actual expected)
    (incf *mismatches*)
    (out "  MISMATCH ~a: got ~s, expected ~s" label actual expected))
  actual)

(defun step-event (task-id name key)
  (make-instance 'task:step-completed
                 :task-id task-id :name name :idempotency-key key :result key))

(defun append-steps (journal task-id n prefix)
  (dotimes (i n)
    (task:append-event journal
                       (step-event task-id "work" (format nil "~a-~d" prefix i)))))

(defun seqs (journal task-id)
  (mapcar #'task:event-seq (task:journal-events journal task-id)))

(defun run-threads (n fn)
  "Run (FN I) for I below N, each on its own thread, and join them."
  (let ((threads (loop for i below n
                       collect (let ((i i))
                                 (conc:make-thread (lambda () (funcall fn i)))))))
    (mapc #'conc:join-thread threads)))

(defun iota (n start)
  (loop for i from start below (+ start n) collect i))

;;; 1. Several appending threads

(defun demo-threads ()
  (banner "1. Four threads append to one journal; every event is there")
  (let ((journal (task:make-in-memory-journal)))
    (run-threads 4 (lambda (i)
                     (append-steps journal "job" 300 (format nil "w~d" i))))
    (let* ((events (task:journal-events journal "job"))
           (keys (remove-duplicates (mapcar #'task:step-idempotency-key events)
                                    :test #'equal))
           (numbered (equal (seqs journal "job") (iota 1200 1))))
      (out "  appended 4 x 300, in the journal: ~d events, ~d distinct keys"
           (check (length events) 1200 "events kept")
           (check (length keys) 1200 "distinct keys"))
      (out "  numbered 1 to 1200 in journal order: ~:[no~;yes~]"
           (check numbered t "seqs"))
      (out "  (task-protocol 0.9.1 kept 543 to 744 of the 1200, with no error)"))))

;;; 2. The cost of an append

(defun append-time (n)
  "Internal time units for N appends to one task of a fresh journal, best of 3."
  (loop repeat 3
        minimize (let ((journal (task:make-in-memory-journal))
                       (start (get-internal-real-time)))
                   (append-steps journal "job" n "k")
                   (- (get-internal-real-time) start))))

(defun demo-cost ()
  (banner "2. An append costs the same on a long history")
  (let* ((unit (ceiling internal-time-units-per-second 1000))
         (small (max unit (append-time 20000)))
         (large (append-time 200000)))
    ;; Times differ from run to run, so only the check is printed exactly.
    (out "  20000 appends and 200000 appends to one task, best of 3 each")
    (out "  ten times the events in under 40 times the time: ~:[no~;yes~]"
         (check (< large (* 40 small)) t "linear append"))
    (out "  (measured on Windows x64, SBCL 2.6.11: 8 ms and 104 ms;")
    (out "   task-protocol 0.9.1: 1089 ms for the 20000)")))

;;; 3. Dropping the events before a snapshot

(defun demo-drop (title journal busy)
  (banner title)
  (append-steps journal "job" 5 "k")
  (append-steps journal "other" 2 "k")
  (let* ((snapshot (task:append-event
                    journal (step-event "job" "snapshot" "state-after-5")))
         (at (task:event-seq snapshot)))
    (out "  5 events, then the caller's own snapshot event: seqs ~s"
         (check (seqs journal "job") '(1 2 3 4 5 6) "before"))
    (out "  (delete-task-events-before journal \"job\" ~d) -> ~d removed"
         at (check (task:delete-task-events-before journal "job" at) 5 "removed"))
    (out "  left: seqs ~s, the first is ~s"
         (check (seqs journal "job") '(6) "after")
         (task:step-name (first (task:journal-events journal "job"))))
    (out "  again: ~d removed; the other task still has seqs ~s"
         (check (task:delete-task-events-before journal "job" at) 0 "idempotent")
         (check (seqs journal "other") '(1 2) "other task"))
    (append-steps journal "job" 2 "later")
    (out "  two more events continue the numbering: seqs ~s"
         (check (seqs journal "job") '(6 7 8) "numbering")))
  ;; Beside appends: three threads append, one keeps dropping the older half.
  (let ((removed 0))
    (run-threads 4 (lambda (i)
                     (if (< i 3)
                         (append-steps busy "job" 300 (format nil "w~d" i))
                         (dotimes (k 200)
                           (let ((now (seqs busy "job")))
                             (when now
                               (incf removed
                                     (task:delete-task-events-before
                                      busy "job"
                                      (nth (floor (length now) 2) now)))))))))
    (let ((left (seqs busy "job")))
      (out "  beside 3 x 300 appends: removed + left = ~d, left is the newest run up to 900: ~:[no~;yes~]"
           (check (+ removed (length left)) 900 "removed + left")
           (check (equal left (iota (length left) (- 901 (length left))))
                  t "newest run")))))

;;; 4. A wrong SEQ

(defun demo-wrong-seq ()
  (banner "4. A SEQ that is not an integer is refused (failure path)")
  (let ((journal (task:make-in-memory-journal)))
    (append-steps journal "job" 4 "k")
    (let ((refused (handler-case
                       (task:delete-task-events-before journal "job" "3")
                     (type-error (e)
                       (list (type-of e) (type-error-datum e)
                             (type-error-expected-type e))))))
      (out "  seq \"3\": ~s, datum ~s, expected ~s"
           (check (first refused) 'simple-type-error "condition")
           (second refused) (third refused))
      (out "  nothing was removed: seqs ~s"
           (check (seqs journal "job") '(1 2 3 4) "unchanged")))
    (let ((removed (handler-bind ((type-error
                                    (lambda (e)
                                      (declare (ignore e))
                                      (store-value 3))))
                     (task:delete-task-events-before journal "job" "3"))))
      (out "  answered with store-value 3: ~d removed, seqs ~s"
           (check removed 2 "store-value")
           (check (seqs journal "job") '(3 4) "after store-value")))))

;;; Driver

(defun run-demos ()
  "Run every section. → T when every check matched."
  (setf *checks* 0
        *mismatches* 0)
  (out "task-protocol ~a (~a ~a)"
       (asdf:component-version (asdf:find-system "task-protocol"))
       (lisp-implementation-type) (lisp-implementation-version))
  (demo-threads)
  (demo-cost)
  (demo-drop "3. Snapshot and concurrent appends in memory"
             (task:make-in-memory-journal) (task:make-in-memory-journal))
  (demo-wrong-seq)
  (sql-protocol:with-connection (c :driver :sqlite3 :database-name ":memory:")
    (demo-drop "5. Snapshot and concurrent appends on SQLite"
               (task-backend-sql:make-sql-task-journal :connection c)
               (task-backend-sql:make-sql-task-journal :connection c :table "busy")))
  (out "~%~d checks, ~d mismatches" *checks* *mismatches*)
  (zerop *mismatches*))
