;;;; ui-protocol 0.4.0 (slice UD) on the headless backend: views of a run that
;;;; go away and come back. Everything runs on the backend's virtual clock, in
;;;; one process, with no network and no display. A webview tab or a remote
;;;; window is a view of the same kind; HEADLESS-VIEW is the scripted one.
;;;;
;;;; Every value printed comes from the run; CHECK compares it with what the
;;;; brief (cl-stack docs/capabilities/ui.md, "UD contract") says.

(in-package #:harness-demos-ui-offline)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args)
  (terpri))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  MISMATCH ~A:~%    got      ~S~%    expected ~S" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends the section and is counted."
  `(progn
     (out "~%== ~A ==" ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "  SECTION STOPPED: ~A: ~A" (type-of c) c)))))

(defun show (form-text value)
  "Print a call and its value. Returns VALUE."
  (out "~A~%  => ~S" form-text value)
  value)

;;; The program: a small desk ---------------------------------------------------
;;;
;;; The model is a plist: :COUNT, :ARCHIVED (the draft row is gone and the mode
;;; button's handler changes), :ASKING (an alert is open: a request pending on
;;; the views), :LINKS (the view events, newest first) and :ANSWER.

(defclass desk () ())

(defmethod ui:ui-init ((program desk))
  (list :count 0 :archived nil :asking nil :links '() :answer nil))

(defun with-key (model key value)
  (let ((copy (copy-list model)))
    (setf (getf copy key) value)
    copy))

(defmethod ui:ui-update ((program desk) model message)
  (let ((head (if (consp message) (first message) message)))
    (case head
      (:inc (with-key model :count (1+ (getf model :count))))
      (:archive (with-key model :archived t))
      (:restore (with-key model :archived nil))
      (:publish (with-key model :count (+ 100 (getf model :count))))
      (:ask (with-key model :asking t))
      ;; (:answer "Yes") from a view, or (:answer :cancelled :detached) when
      ;; the last view was given up on.
      (:answer (with-key (with-key model :asking nil) :answer (rest message)))
      ;; (:link kind view class), from the VIEW-EVENT subscription.
      (:link (with-key model :links (cons (rest message) (getf model :links))))
      (t model))))

(defmethod ui:ui-view ((program desk) model)
  (let ((archived (getf model :archived)))
    (ui:window
     (remove nil
             (list (ui:text (format nil "Count: ~D" (getf model :count)) :key "count")
                   (ui:button "+" :key "inc" :on-click :inc)
                   (ui:button (if archived "Restore" "Archive") :key "mode"
                              :on-click (if archived :restore :archive))
                   (unless archived
                     (ui:button "Publish draft" :key "publish" :on-click :publish))
                   (ui:button "Delete draft" :key "delete" :on-click :delete)
                   (when (getf model :asking)
                     (ui:alert "Save changes?" :key "ask"
                                               :buttons '(("Yes" . :yes) ("No" . :no))
                                               :on-close :answer))))
     :key "main" :title "Desk" :on-close :closed)))

(defmethod ui:ui-subscriptions ((program desk) model)
  (declare (ignore model))
  (list (ui:view-event :link)))

(defmacro with-desk ((var &rest keys) &body body)
  "A headless run of the desk, stopped at the end."
  `(let ((,var (headless:make-headless-ui (make-instance 'desk) ,@keys)))
     (unwind-protect (progn ,@body)
       (ui:ui-stop ,var))))

(defun local-click (run key)
  "A click at the run's own display (not a view), and the batch that handles it."
  (headless:ui-fire run (list "main" key) :click)
  (headless:ui-step run))

(defun show-frames (view)
  (dolist (frame (headless:headless-view-frames view :clear t))
    (destructuring-bind (kind ops commit) frame
      (out "  frame ~S, commit ~D, ~D op~:P~@[: ~S~]" kind commit (length ops)
           (and (eq kind :ops) ops)))))

;;; 1. A view attaches: ids, classes, links, numbered commits -------------------

(defun demo-attach ()
  (with-desk (run)
    (check (show "(ui-run-commit run)   ; the first mount" (ui:ui-run-commit run)) 1 "first commit")
    (check (ui:ui-views run) '() "no view yet: the run is a 0.3.0 run")
    (let ((view (headless:make-headless-view run :class :compact)))
      (headless:ui-step run)
      (check (show "(ui-views run)" (ui:ui-views run))
             '((:id 1 :class :compact :link :connected)) "views")
      (out "The view was sent the whole tree at commit 1:")
      (show-frames view)
      (check (show "(ui-model run) :links   ; the VIEW-EVENT subscription, as messages"
                   (getf (ui:ui-model run) :links))
             '((:attach 1 :compact)) "attach message")
      (out "A click in the view is an event with an id and the commit it was made against:")
      (check (show "(headless-view-fire view '(\"main\" \"inc\") :click)"
                   (headless:headless-view-fire view '("main" "inc") :click))
             '(:id 1 :status :applied) "connected fire")
      (headless:ui-step run)
      (out "The commit reaches the connected view as ops:")
      (show-frames view)
      (check (headless:headless-view-commit view) (ui:ui-run-commit run) "view is current")
      (check (equal (headless:headless-view-snapshot view) (headless:ui-snapshot run)) t
             "the view's tree is the run's")
      (multiple-value-bind (tree commit) (ui:ui-tree :run run :root '("main" "count"))
        (out "(ui-tree :root '(\"main\" \"count\")) => name ~S, second value (the commit) ~D"
             (getf tree :name) commit)
        (check commit (ui:ui-run-commit run) "ui-tree's commit")))))

;;; 2. Away and back: the outbox, a result per event, at most once --------------

(defun demo-away-and-back ()
  (with-desk (run :offline-rules '((:block :event :click :key-path ("main" "delete"))))
    (let ((view (headless:make-headless-view run)))
      (headless:ui-step run)
      (headless:headless-view-frames view :clear t)
      (out "Offline rules, asked of the run (logic-protocol rules; the strictest match wins):")
      (dolist (case '((("main" "inc") :click :queue)
                      (("main" "inc") :focus :drop)
                      (("main" "delete") :click :block)))
        (destructuring-bind (path event expected) case
          (check (show (format nil "(ui-offline-rule run :full '~S ~S)" path event)
                       (ui:ui-offline-rule run :full path event))
                 expected "offline rule")))
      (out "~%The link drops. The view keeps its tree and stays usable:")
      (check (show "(headless-view-drop view)" (headless:headless-view-drop view)) :away "drop")
      (check (show "fire + (inc)" (headless:headless-view-fire view '("main" "inc") :click))
             '(:id 1 :status :queued) "queued 1")
      (check (show "fire Publish draft" (headless:headless-view-fire view '("main" "publish") :click))
             '(:id 2 :status :queued) "queued 2")
      (check (show "fire Archive" (headless:headless-view-fire view '("main" "mode") :click))
             '(:id 3 :status :queued) "queued 3")
      (check (show "fire + again" (headless:headless-view-fire view '("main" "inc") :click))
             '(:id 4 :status :queued) "queued 4")
      (check (show "focus + (meaningless later)" (headless:headless-view-fire view '("main" "inc") :focus))
             '(:status :dropped) "dropped")
      (check (show "fire Delete draft (blocked while away)"
                   (headless:headless-view-fire view '("main" "delete") :click))
             '(:status :blocked) "blocked")
      (out "The outbox holds ~D events, ids ~S, each made against commit ~S."
           (length (headless:headless-view-outbox view))
           (mapcar (lambda (e) (getf e :id)) (headless:headless-view-outbox view))
           (remove-duplicates (mapcar (lambda (e) (getf e :commit)) (headless:headless-view-outbox view))))
      (out "~%Meanwhile someone at the run's own display archives the desk:")
      (local-click run "mode")
      (out "  the run is at commit ~D; \"Publish draft\" is gone and the mode button now restores."
           (ui:ui-run-commit run))
      (check (headless:headless-view-commit view) 1 "the away view is behind")
      (out "~%The link comes back: the view says which commit it has, gets what it")
      (out "missed, then sends its outbox in order. Every event gets a result:")
      (let ((results (headless:headless-view-return view)))
        (dolist (r results) (out "  ~S" r))
        (check results
               '((:id 1 :status :applied)
                 (:id 2 :status :refused :reason :gone)
                 (:id 3 :status :refused :reason :stale)
                 (:id 4 :status :applied))
               "outbox results"))
      (show-frames view)
      (headless:ui-step run)
      (check (show "(getf (ui-model run) :count)   ; both + clicks, no publish"
                   (getf (ui:ui-model run) :count))
             2 "count after outbox")
      (check (getf (ui:ui-model run) :archived) t "the stale Archive click did not restore")
      (out "~%A retried send is not applied twice: the run remembers the result by id.")
      (check (show "(headless-view-resend view 1)" (headless:headless-view-resend view 1))
             '(:id 1 :status :applied) "resend applied")
      (check (show "(headless-view-resend view 2)" (headless:headless-view-resend view 2))
             '(:id 2 :status :refused :reason :gone) "resend refused")
      (check (headless:ui-step run) 0 "a resend queues no message")
      (check (getf (ui:ui-model run) :count) 2 "count unchanged by the resend")
      (headless:headless-view-frames view :clear t)
      (check (equal (headless:headless-view-snapshot view) (headless:ui-snapshot run)) t
             "the returned view shows the run's tree")
      (out "The view's tree equals the run's again (commit ~D)." (headless:headless-view-commit view))
      (check (reverse (getf (ui:ui-model run) :links))
             '((:attach 1 :full) (:away 1 :full) (:back 1 :full)) "link messages")
      (show "link messages the program got" (reverse (getf (ui:ui-model run) :links))))))

;;; 3. Resync by commit: the ops since, or the whole tree -----------------------

(defun demo-resync ()
  (with-desk (run :commit-history 2)
    (dotimes (i 4) (local-click run "inc"))
    (out "Four commits later the run is at commit ~D and keeps the ops of the last 2."
         (ui:ui-run-commit run))
    (multiple-value-bind (kind ops current) (ui:ui-resync run 3)
      (out "(ui-resync run 3) => ~S ~S ~D" kind ops current)
      (check (list kind (length ops) current) '(:ops 2 5) "ops since 3"))
    (multiple-value-bind (kind ops current) (ui:ui-resync run 5)
      (out "(ui-resync run 5) => ~S ~S ~D   ; nothing missed" kind ops current)
      (check (list kind ops current) '(:ops () 5) "current view"))
    (multiple-value-bind (kind ops current) (ui:ui-resync run 1)
      (out "(ui-resync run 1) => ~S, ~D ops that build the whole tree, ~D   ; too far behind"
           kind (length ops) current)
      (check (list kind current) '(:tree 5) "whole tree")
      (check (count :create ops :key #'first) 6 "one :create per mounted node"))
    (out "~%A view that was away for longer than the history gets the tree, and ends current:")
    (let ((view (headless:make-headless-view run)))
      (headless:headless-view-frames view :clear t)
      (headless:headless-view-drop view)
      (dotimes (i 3) (local-click run "inc"))
      (headless:headless-view-return view)
      (show-frames view)
      (check (headless:headless-view-commit view) (ui:ui-run-commit run) "current after the tree")
      (check (equal (headless:headless-view-snapshot view) (headless:ui-snapshot run)) t
             "tree resync gives the run's tree"))))

;;; 4. Given up after the away period: detach and cancel ------------------------

(defun demo-away-timeout ()
  (with-desk (run :away-timeout 30)
    (let ((view (headless:make-headless-view run :id "tab-7" :class :compact)))
      (ui:ui-send :ask run)
      (headless:ui-step run)
      (out "The run asks \"Save changes?\" (an alert: a request pending on the view).")
      (headless:headless-view-drop view)
      (headless:ui-advance run 29)
      (check (show "after 29 s away: (ui-view-link run \"tab-7\")" (ui:ui-view-link run "tab-7"))
             :away "still away")
      (check (getf (ui:ui-model run) :asking) t "the request is not cancelled yet")
      (headless:ui-advance run 2)
      (check (show "after 31 s away: (headless-view-link view)" (headless:headless-view-link view))
             :detached "given up")
      (check (show "(ui-views run)" (ui:ui-views run)) '() "no views")
      (let ((model (ui:ui-model run)))
        (check (show "the program got, in order" (reverse (getf model :links)))
               '((:attach "tab-7" :compact) (:away "tab-7" :compact) (:detach "tab-7" :compact))
               "detach report")
        (check (show "and the alert's cancel form: (:answer ...)" (getf model :answer))
               '(:cancelled :detached) "cancel form")
        (check (getf model :asking) nil "the model stopped waiting"))
      (out "~%The view's process does not know. What it sends now is refused, not lost silently:")
      (check (show "(ui-deliver run \"tab-7\" (list '(:id 9 :commit 2 :handle 3 :event :click)))"
                   (ui:ui-deliver run "tab-7" (list '(:id 9 :commit 2 :handle 3 :event :click))))
             '((:id 9 :status :refused :reason :detached)) "detached refusal")
      (check (ui:ui-run-live-p run) t "a run outlives its views"))))

;;; 5. A failure path: UI-UNKNOWN-VIEW and USE-VALUE ----------------------------

(defun demo-unknown-view ()
  (with-desk (run)
    (let ((view (headless:make-headless-view run :id "phone")))
      (declare (ignorable view))
      (out "A typo in a view id signals a condition; a handler supplies the right id:")
      (let ((result
              (handler-bind ((ui:ui-unknown-view
                               (lambda (c)
                                 (out "  ~A: ~A" (type-of c) c)
                                 (out "  (ui-error-view c) => ~S; restarts: ~{~A~^, ~}"
                                      (ui:ui-error-view c)
                                      (mapcar #'restart-name (compute-restarts c)))
                                 (use-value "phone" c))))
                (ui:ui-view-away run "phnoe"))))
        (check (show "(ui-view-away run \"phnoe\") with USE-VALUE \"phone\"" result) :away "use-value")
        (check (ui:ui-view-link run "phone") :away "the right view went away"))
      (out "Unhandled, it is an error the caller sees:")
      (let ((c (handler-case (progn (ui:ui-detach-view run 42) nil)
                 (ui:ui-unknown-view (c) c))))
        (check (and c (ui:ui-error-view c)) 42 "unhandled unknown view")
        (out "  ~A" c)))))

;;; 6. Rules are data: a program's own refusal ----------------------------------

(defun demo-rules ()
  (out "The default event rules, (ui-event-rules), are logic-protocol rules:")
  (let ((*package* (find-package '#:ui-protocol))
        (*print-right-margin* 110))
    (dolist (rule (ui:ui-event-rules)) (out "  ~S" rule)))
  (let ((rules (append (ui:ui-event-rules)
                       '((rule (:refused ?e 5 :frozen) :- (:event ?e ?v ?h :click ?c))))))
    (out "~%A run with one more rule, rank 5 (the lowest rank wins): every click is :frozen.")
    (with-desk (run :event-rules rules)
      (let ((view (headless:make-headless-view run)))
        (headless:ui-step run)
        (check (show "(headless-view-fire view '(\"main\" \"inc\") :click)"
                     (headless:headless-view-fire view '("main" "inc") :click))
               '(:id 1 :status :refused :reason :frozen) "program rule")
        (check (headless:ui-step run) 0 "nothing was queued")
        (check (getf (ui:ui-model run) :count) 0 "count untouched")))))

;;; Entry point -----------------------------------------------------------------

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed
(the process exits 1 otherwise when run non-interactively by the README line)."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-protocol ~A (ui-protocol/headless), logic-protocol ~A, logic-backend-datalog ~A"
       (system-version "ui-protocol") (system-version "logic-protocol")
       (system-version "logic-backend-datalog"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  (section "1. A view attaches: ids, classes, links, numbered commits" (demo-attach))
  (section "2. Away and back: the outbox, a result per event, at most once" (demo-away-and-back))
  (section "3. Resync by commit: the ops since, or the whole tree" (demo-resync))
  (section "4. Given up after the away period: detach and cancel" (demo-away-timeout))
  (section "5. A failure path: UI-UNKNOWN-VIEW and USE-VALUE" (demo-unknown-view))
  (section "6. Rules are data: a program's own refusal" (demo-rules))
  (out "~%~D self-checks, ~D mismatch~:*~[es~;~:;es~], ~D section~:P stopped~@[: ~{~A~^; ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
