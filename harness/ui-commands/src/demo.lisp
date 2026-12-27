;;;; Prints the script and what is behind it, with self-checks.

(in-package #:harness-demos-ui-commands)

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *stopped* '() "Titles of sections that stopped on an error.")

(defun out (control &rest arguments)
  (apply #'format t control arguments)
  (finish-output))

(defun check (actual expected label)
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (equal actual expected)
    (incf *mismatches*)
    (out "  MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (out "~%== ~a ==~%" ,title)
     (handler-case (progn ,@body)
       (error (e)
         (push ,title *stopped*)
         (out "  SECTION STOPPED: ~a: ~a~%" (type-of e) e)))))

(defun show-screen (rows)
  (let* ((last (position-if (lambda (row) (plusp (length row))) rows :from-end t))
         (rows (subseq rows 0 (if last (1+ last) 0)))
         (width (reduce #'max rows :key #'length :initial-value 0)))
    (out "    +~a+~%" (make-string width :initial-element #\-))
    (dolist (row rows)
      (out "    |~va|~%" width row))
    (out "    +~a+~%" (make-string width :initial-element #\-))))

;;; The log lines of the agent's calls are collected: one section prints them.

(defclass kept-log (log:log-backend)
  ((lines :initform '() :accessor kept-lines)))

(defmethod log:backend-log ((backend kept-log) level logger-name message
                            &key fields layout format)
  (declare (ignore level logger-name layout format))
  (push (format nil "~a~{ ~(~a~)=~(~s~)~}" message fields) (kept-lines backend)))

;;; Sections ------------------------------------------------------------------------

(defun model (run) (ui:ui-model run))

(defun titles (run) (mapcar #'first (reverse (model-notes (model run)))))

(defun demo-script ()
  (let* ((run (start-notes))
         (told '())
         (questions '()))
    (unwind-protect
         (progn
           (play-script run (lambda (label answer)
                              (out "~%  ~a~%" label)
                              (when answer
                                (push answer told)
                                (out "    the agent is told: ~s~%" answer))
                              (push (titles run) questions)
                              (show-screen (uit:ui-tui-screen run))))
           (check (reverse told)
                  '(:ran :asked (:unavailable "The command is not available now") :asked)
                  "what the agent was told")
           (check (titles run) '() "the notes at the end")
           (check (remove-duplicates (reverse questions) :test #'equal :from-end t)
                  '(() ("Call Zoe") ("Call Zoe" "Buy tea")
                    ("Call Zoe" "Buy tea" "Water the plants"))
                  "the notes on the way"))
      (ui:ui-stop run))))

(defun demo-agent-list ()
  (let ((run (start-notes)))
    (unwind-protect
         (flet ((names ()
                  (loop for command in (cmd:ui-commands :run run)
                        collect (list (getf command :name) (getf command :availability)))))
           (out "  (ui-commands :run run)~%")
           (dolist (command (cmd:ui-commands :run run))
             (out "    ~s~%" command))
           (check (names) '(("add-note" :permit) ("lock-notes" :permit) ("unlock-notes" :permit))
                  "purge-notes is forbidden while there is no note")
           (agent-runs run "add-note Milk")
           (out "  after a note:   ~s~%" (names))
           (agent-runs run "lock-notes")
           (out "  after the lock: ~s~%" (names))
           (check (names) '(("unlock-notes" :permit)) "the locked notes"))
      (ui:ui-stop run))))

(defun demo-refusals ()
  (let ((run (start-notes)))
    (unwind-protect
         (loop for (invocation reason) in '(("add-note" :incomplete)
                                            ("add-note \"\"" :invalid)
                                            ("unlock-notes 4711" :secret-argument)
                                            ("add-note #.(run-shell)" :unreadable)
                                            ("format-disk" :unknown-command))
               for told = (agent-runs run invocation)
               do (out "  ~28a ~s~%" invocation told)
                  (check (if (consp told) (first told) told) reason invocation))
      (ui:ui-stop run))))

(defun demo-access ()
  "An access policy of the run that asks: a condition with restarts in the caller's thread."
  (let ((run (start-notes :agent-access
                          (policy:make-policy
                           :name "careful"
                           :rules '((permit :id "read" :action "read")
                                    (ask :id "writes" :action "command" :when (effect "write")))))))
    (unwind-protect
         (flet ((run-with (restart)
                  (let ((ui:*ui-agent* "Bo"))
                    (handler-case
                        (handler-bind ((ui:ui-action-needs-approval
                                         (lambda (condition)
                                           (out "  signalled: ~a~%    restart taken: ~(~a~)~%"
                                                condition restart)
                                           (invoke-restart (find-restart restart condition)))))
                          (cmd:ui-run-command "add-note \"Bread\"" :run run))
                      (cmd:ui-command-refused (condition)
                        (list (type-of condition) (cmd:ui-command-refused-reason condition)))))))
           (out "    => ~s~%" (check (run-with 'ui:deny) '(cmd:ui-command-refused :not-allowed)
                                     "denied"))
           (check (titles run) '() "nothing ran")
           (out "    => ~s~%" (check (run-with 'ui:approve) '(:status :ran) "approved"))
           (check (titles run) '("Bread") "it ran once"))
      (ui:ui-stop run))))

(defun demo-questions ()
  (let* ((run (start-notes))
         (program (ui:ui-run-program run)))
    (unwind-protect
         (flet ((asked () (cmd:availability-questions program)))
           (let ((before (asked)))
             (open-palette run)
             (let ((opened (asked)))
               (out "  asked for the first screen: ~d, to open the palette: ~d more~%"
                    before (- opened before))
               (type-text run "no such command, thirty letters")
               (out "  ~d letters typed, a commit each: ~d more~%"
                    (length "no such command, thirty letters") (- (asked) opened))
               (check (asked) opened "typing asks nothing"))
             (press run :escape)
             (let ((closed (asked)))
               (agent-runs run "add-note Milk")
               (out "  a note added, which one rule reads: ~d more~%" (- (asked) closed)))))
      (ui:ui-stop run))))

(defun demo-log (backend)
  (dolist (line (reverse (kept-lines backend)))
    (when (search "command" line)
      (out "  ~a~%" line)))
  (check (count-if (lambda (line) (or (search "4711" line) (search "Milk" line)))
                   (kept-lines backend))
         0 "no argument is in the log"))

(defun demo-filling ()
  (let ((run (start-notes))
        (told '()))
    (unwind-protect
         (progn
           (play-filling run (lambda (label answer)
                               (out "~%  ~a~%" label)
                               (when answer
                                 (push answer told)
                                 (out "    the agent is told: ~s~%" answer))
                               (show-screen (uit:ui-tui-screen run))))
           (check (mapcar (lambda (answer) (if (consp answer) (first answer) answer)) (reverse told))
                  '(:filling-in :filling-in :filling-in :done :done)
                  "what the agent was told")
           (check (count-if (lambda (answer) (search "Zo" (prin1-to-string answer))) told)
                  0 "the agent is not told what was typed")
           (check (titles run) '("Call Zoe") "only the person's note was sent"))
      (ui:ui-stop run))))

;;; Entry ---------------------------------------------------------------------------

(defun version (system) (asdf:component-version (asdf:find-system system)))

(defun run-demos ()
  "Run every section -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *stopped* '())
  (let* ((*package* (find-package '#:harness-demos-ui-commands))
         (*print-pretty* nil)
         (backend (make-instance 'kept-log))
         (log:*log-backend* backend)
         (log:*log-async* nil))
    (out "ui-protocol ~a, command-protocol ~a, ui-backend-tui ~a (~a ~a). No console is used.~%"
         (version "ui-protocol") (version "command-protocol") (version "ui-backend-tui")
         (lisp-implementation-type) (lisp-implementation-version))
    (section "1. A palette from the keyboard, and an agent that runs one command and asks for another"
      (demo-script))
    (section "2. What the agent may run or ask for follows the rules"
      (demo-agent-list))
    (section "3. Refusals: a reason, a text, and no value"
      (demo-refusals))
    (section "4. A failure path: the access policy asks (UI-ACTION-NEEDS-APPROVAL), deny and approve"
      (demo-access))
    (section "5. A rule is asked again only when a fact it reads changed"
      (demo-questions))
    (section "6. The log of the agent's calls"
      (demo-log backend))
    (section "7. A person is filling in a form and the agent tries to close it"
      (demo-filling))
    (out "~%~d checks, ~d mismatches, sections stopped: ~s~%" *checks* *mismatches*
         (reverse *stopped*))
    (and (zerop *mismatches*) (null *stopped*))))

(defun main ()
  "RUN-DEMOS, then exit: 0 when it returned true, 1 otherwise."
  (uiop:quit (if (run-demos) 0 1)))
