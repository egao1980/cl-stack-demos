(in-package #:harness-demos-ui-app)

;;;; One session at the desk, as data, and what plays it on a run of any
;;;; backend: every step is a UI-ACT by key path, the same call for a person's
;;;; script, an MCP client and a model.

;;; Bookkeeping --------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun banner (title)
  (out "~%=== ~a ===~%" title))

(defun check (ok label)
  "Count one self-check; print it only when it fails. Returns OK."
  (incf *checks*)
  (unless ok
    (incf *mismatches*)
    (out "  MISMATCH: ~a~%" label))
  ok)

(defun condition-line (condition)
  "CONDITION as one line."
  (substitute #\Space #\Newline (princ-to-string condition)))

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "  SECTION STOPPED: ~a~%" (condition-line c))
         nil))))

(defun wait-until (predicate &key (timeout 10))
  "Poll PREDICATE every 20 ms. -> its true value, or NIL after TIMEOUT seconds."
  (loop with deadline = (+ (get-internal-real-time)
                           (* timeout internal-time-units-per-second))
        for value = (funcall predicate)
        when value return value
        when (> (get-internal-real-time) deadline) return nil
        do (sleep 0.02)))

;;; Every agent action is logged through log-protocol. The transcript prints
;;; what it wants itself, so the records are dropped here.

(defclass quiet-log (log:log-backend) ())

(defmethod log:backend-log ((b quiet-log) level logger-name message &key fields layout format)
  (declare (ignore level logger-name message fields layout format))
  nil)

(defmacro with-quiet-log (() &body body)
  `(let ((log:*log-backend* (make-instance 'quiet-log))
         (log:*log-async* nil))
     ,@body))

;;; Where the recordings go --------------------------------------------------

(defun recording-file (name)
  "The file NAME under the project's recordings/ directory."
  (let ((file (merge-pathnames name (asdf:system-relative-pathname
                                     "harness-demos-ui-app" "recordings/"))))
    (ensure-directories-exist file)
    file))

(defun write-text-file (file text)
  (with-open-file (stream file :direction :output :if-exists :supersede
                               :external-format :utf-8)
    (write-string text stream))
  file)

(defun write-octets-file (file octets)
  (with-open-file (stream file :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
    (write-sequence octets stream))
  file)

;;; The session --------------------------------------------------------------

(defparameter *session*
  '(("Open ticket #2" :open 2)
    ("Assign it to Cy" ("desk" "ticket" "assignee") :change "Cy")
    ("Resolve it" ("desk" "ticket" "actions" "resolve") :click)
    ("Show the open tickets only" ("desk" "bar" "filter") :change "open")
    ("Type a new ticket" ("desk" "new" "title") :change "Projector lamp is dim")
    ("Add it" ("desk" "new" "add") :click)
    ("Raise its priority" ("desk" "ticket" "priority") :change "high")
    ("Show all tickets" ("desk" "bar" "filter") :change "all")
    ("Ask for the board" ("desk" "bar" "layout") :change "board")
    ("Open ticket #6" :open 6)
    ("Ask to delete it" ("desk" "ticket" "actions" "delete") :click)
    ("Confirm the delete" :confirm))
  "What a person does at the desk. A step is (label key-path action [value]), or
one of two that say what is wanted and leave the control to what the run's
rules chose for this view: (label :open ticket-id) and (label :confirm).")

(defun tree-text (run)
  (ui:ui-tree-text (ui:ui-tree :run run)))

(defun ticket-lines (run)
  "The rows of the tickets table as an agent reads them, one line each."
  (mapcar (lambda (row) (format nil "~{~a~^ | ~}" (rest row)))
          (getf (ui:ui-tree :run run :root '("desk" "tickets")) :rows)))

(defun desk-text (run)
  "What an agent reads of RUN: the tree's outline, then the table's rows."
  (format nil "~a~{  row: ~a~%~}" (tree-text run) (ticket-lines run)))

(defun chosen (run key-path)
  "The name of the alternative the run's rules chose at KEY-PATH, or NIL."
  (getf (find key-path (ui:ui-choices :run run)
              :key (lambda (choice) (getf choice :path)) :test #'equal)
        :chosen))

(defun open-ticket (run id)
  "Open ticket ID in the form: its row of the table, or its button on the board."
  (if (eq (chosen run '("desk" "tickets")) :board)
      (ui:ui-act (find (format nil "t~d" id)
                       (ui:ui-find :run run :role :button :within '("desk" "tickets"))
                       :key (lambda (key-path) (first (last key-path)))
                       :test #'equal)
                 :click :run run)
      (ui:ui-act '("desk" "tickets") :activate
                 :value (first (find (princ-to-string id)
                                     (getf (ui:ui-tree :run run :root '("desk" "tickets")) :rows)
                                     :key #'second :test #'equal))
                 :run run)))

(defun confirm-delete (run)
  "Answer the delete question: in the dialog, or in the card of the page."
  (if (eq (chosen run '("desk" "confirm")) :dialog)
      (ui:ui-act '("desk" "confirm") :dismiss :value "Delete" :run run)
      (ui:ui-act '("desk" "confirm" "answers" "delete") :click :run run)))

(defun tell-facts (run facts)
  "Say of RUN's display what its backend is like: FACTS is a plist of view
facts for *DESK-VIEW-RULES* (:surface, :width, :dialogs)."
  (ui:ui-call (lambda ()
                (loop for (name value) on facts by #'cddr
                      do (ui:ui-set-view-fact run :display name value)))
              :run run :wait t))

(defun choices-line (run)
  (format nil "~{~a~^, ~}"
          (mapcar (lambda (choice)
                    (format nil "~a = ~(~a~)" (first (last (getf choice :path)))
                            (getf choice :chosen)))
                  (ui:ui-choices :run run))))

(defun act (run step)
  "Take STEP on RUN. -> what UI-ACT returns."
  (destructuring-bind (label what &optional action (value nil value-p)) step
    (declare (ignore label))
    (cond ((eq what :open) (open-ticket run action))
          ((eq what :confirm) (confirm-delete run))
          (value-p (ui:ui-act what action :value value :run run))
          (t (ui:ui-act what action :run run)))))

(defun make-twin ()
  "The desk on the headless backend: what every other backend is compared with."
  (apply #'headless:make-headless-ui (make-desk) :agent-access :act (desk-run-options)))

(defun play-session (run &key (steps *session*) facts frame (settle 5))
  "Tell RUN and a headless twin FACTS, then take STEPS on both. After the mount
and after each step RUN's DESK-TEXT must read as the twin's (a run with a loop
of its own is given SETTLE seconds), then FRAME, a function of (index label), is
called. -> (values equal-states states)."
  (let ((twin (make-twin))
        (equal-states 0)
        (states 0))
    (unwind-protect
         (flet ((state (index label)
                  (incf states)
                  (let ((expected (desk-text twin)))
                    (when (check (wait-until (lambda () (equal (desk-text run) expected))
                                             :timeout settle)
                                 (format nil "~a: the tree reads as the headless twin's" label))
                      (incf equal-states)))
                  (when frame (funcall frame index label))))
           (tell-facts run facts)
           (tell-facts twin facts)
           (out "  facts: ~:[none~;~:*~{~(~a~) ~s~^, ~}~]; chosen: ~a~%" facts (choices-line run))
           (state 0 "The desk as it opens")
           (loop for step in steps
                 for index from 1
                 do (act run step)
                    (act twin step)
                    (state index (first step)))
           (out "  chosen at the end: ~a~%" (choices-line run)))
      (ui:ui-stop twin))
    (values equal-states states)))
