;;;; Deleting scratch records by id in collab-protocol 0.4.0
;;;; (egao1980/collab-protocol#12): a board message by cursor, a task by id,
;;;; a reservation by repo and version, on the in-memory store. The clock is
;;;; driven by hand, so the output is the same on every run. RUN-DEMOS returns
;;;; NIL when a check fails or a section stops on an error.

(in-package #:harness-demos-collab-delete)

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")
(defvar *now* 1000 "The demo clock, in seconds.")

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

(defun fresh-store ()
  "A memory store on the hand-driven clock, lease 300 s."
  (setf *now* 1000)
  (c:make-memory-store :clock (lambda () *now*) :lease 300))

(defun texts (messages)
  (mapcar #'c:message-text messages))

;;; 1. Board messages ----------------------------------------------------------

(defun demo-messages ()
  (section "1. Board: delete a message by cursor"
    (let ((store (fresh-store)))
      (dolist (text '("lane-a starts" "smoke test, please ignore" "lane-a done"))
        (c:post-message store :everyone :notice text))
      (out "  board: ~s, cursor ~d~%" (texts (c:read-messages store)) (c:board-cursor store))
      (out "  delete-message 2 → ~s~%" (check (c:delete-message store 2) t "delete 2"))
      (out "  board: ~s~%" (check (texts (c:read-messages store))
                                  '("lane-a starts" "lane-a done") "read after delete"))
      (out "  cursor stays at ~d; :after 2 still works: ~s~%"
           (check (c:board-cursor store) 3 "cursor stays")
           (check (texts (c:read-messages store :after 2)) '("lane-a done") "after 2"))
      (out "  again → ~s (nothing there)~%" (check (c:delete-message store 2) nil "delete again"))
      (out "  next post gets cursor ~d (never reused)~%"
           (check (c:message-cursor (c:post-message store :everyone :notice "next")) 4
                  "next cursor"))
      ;; A bad cursor is a TYPE-ERROR.
      (out "  delete-message 0 → ~a~%"
           (check (handler-case (progn (c:delete-message store 0) :no-error)
                    (type-error () :type-error))
                  :type-error "bad cursor")))))

;;; 2. Tasks ---------------------------------------------------------------------

(defun demo-tasks ()
  (section "2. Work queue: delete a task by id"
    (let ((store (fresh-store)))
      (c:post-task store "scratch: try the runner" "lane-a")
      (c:post-task store "run the suite on linux" "lane-a")
      (out "  tasks: ~{#~d~^, ~}~%" (mapcar #'c:task-id (c:list-tasks store)))
      (out "  delete-task 1 → ~s~%" (check (c:delete-task store 1) t "delete task 1"))
      (out "  oldest open task now: #~d~%"
           (check (c:task-id (c:take-task store "lane-b")) 2 "take next"))
      (out "  next task id: #~d (never reused)~%"
           (check (c:task-id (c:post-task store "another" "lane-a")) 3 "next id"))
      ;; Failure path: taking the deleted task by id signals TASK-NOT-FOUND.
      (handler-case (progn (c:take-task store "lane-b" :id 1)
                           (check :no-error :task-not-found "take deleted"))
        (c:task-not-found (e)
          (check :task-not-found :task-not-found "take deleted")
          (out "  take-task :id 1 → ~(~a~): ~a~%" (type-of e) e))))))

;;; 3. Reservations --------------------------------------------------------------

(defun demo-reservations ()
  (section "3. Reservations: delete one whoever holds it"
    (let ((store (fresh-store)))
      (c:reserve-version store "json-protocol" "0.9.0" "smoke-lane")
      (out "  smoke-lane holds json-protocol 0.9.0~%")
      (out "  delete-reservation (no lane given) → ~s~%"
           (check (c:delete-reservation store "json-protocol" "0.9.0") t "delete res"))
      (out "  lane-a reserves 0.9.0 at once: held by ~a~%"
           (check (c:reservation-lane (c:reserve-version store "json-protocol" "0.9.0" "lane-a"))
                  "lane-a" "free again"))
      (c:mark-published store "json-protocol" "0.8.0" :lane "lane-a")
      (out "  delete-reservation of published 0.8.0 → ~s (not an unpublish)~%"
           (check (c:delete-reservation store "json-protocol" "0.8.0") nil "published")))))

;;; 4. Publish notices -----------------------------------------------------------

(defun demo-publish-notice ()
  (section "4. Deleting a publish notice keeps the published mark"
    (let* ((store (fresh-store))
           (notice (c:mark-published store "http-protocol" "1.2.0" :lane "lane-a")))
      (out "  notice #~d: ~a~%" (c:message-cursor notice) (c:message-text notice))
      (out "  delete-message ~d → ~s~%" (c:message-cursor notice)
           (check (c:delete-message store (c:message-cursor notice)) t "delete notice"))
      (out "  version-published-p → ~s~%"
           (check (and (c:version-published-p store "http-protocol" "1.2.0") t) t "still published"))
      (out "  mark-published again → ~s, board cursor ~d (nothing posted)~%"
           (check (c:mark-published store "http-protocol" "1.2.0" :lane "lane-b") nil "again")
           (check (c:board-cursor store) 1 "no new post"))
      ;; Failure path with a restart: reserving the published version signals
      ;; VERSION-PUBLISHED; USE-VALUE reserves another version instead.
      (let ((r (handler-bind ((c:version-published
                                (lambda (e)
                                  (out "  reserve 1.2.0 → ~(~a~): ~a~%" (type-of e) e)
                                  (out "  restart use-value \"1.3.0\"~%")
                                  (invoke-restart 'use-value "1.3.0"))))
                 (c:reserve-version store "http-protocol" "1.2.0" "lane-b"))))
        (out "  lane-b holds ~a~%" (check (c:reservation-version r) "1.3.0" "use-value"))))))

(defun run-demos ()
  "Run every section. → T when every check matched and no section failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (demo-messages)
  (demo-tasks)
  (demo-reservations)
  (demo-publish-notice)
  (banner "Summary")
  (out "  ~d checks, ~d mismatches, ~d failed sections~{ (~a)~}~%"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
