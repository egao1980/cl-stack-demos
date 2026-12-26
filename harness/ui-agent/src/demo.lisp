;;;; ui-protocol 0.17.1 agent access (slice UA) on the headless backend.
;;;;
;;;; An agent reads the mounted tree of a running program as plain data and
;;;; drives it by key path, under a policy. Every value printed comes from the
;;;; run; the self-checks compare it with what the brief says
;;;; (cl-stack docs/capabilities/ui.md, "Agent access").

(in-package #:harness-demos-ui-agent)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (let ((*print-pretty* nil))
    (apply #'format t control args)))

(defun banner (title)
  (out "~2&== ~a ==~%" title))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner, with every log record printed; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (with-printed-log () ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun show (form-text value)
  "Print a call and its value. Returns VALUE."
  (out "~a~%  => ~s~%" form-text value)
  value)

(defun show-tree (run &rest args)
  (princ (ui:ui-tree-text (apply #'ui:ui-tree :run run args)))
  (finish-output))

(defmacro with-run ((var name program &rest keys) &body body)
  "A headless run under NAME of PROGRAM, a program or the name of one of the
gallery's, stopped at the end."
  `(let ((,var (headless:make-headless-ui (let ((program ,program))
                                            (if (keywordp program)
                                                (gallery:gallery-program program)
                                                program))
                                          :name ,name ,@keys)))
     (unwind-protect (progn ,@body)
       (when (ui:ui-run-live-p ,var) (ui:ui-stop ,var)))))

(defun refusal (thunk)
  "Call THUNK; -> the UI-NOT-ACTIONABLE it signals (unwinding), or NIL."
  (handler-case (progn (funcall thunk) nil)
    (ui:ui-not-actionable (c) c)))

(defun refusal-line (c)
  (out "  ui-not-actionable: reason ~s, action ~s, key path ~s~%"
       (ui:ui-error-reason c) (ui:ui-error-action c) (ui:ui-error-key-path c)))

;;; A log backend that prints each record ----------------------------------------

(defclass printing-log (log:log-backend) ())

(defmethod log:backend-log ((b printing-log) level logger-name message &key fields layout format)
  (declare (ignore logger-name layout format))
  (out "  log ~s ~s ~s~%" level message fields))

(defmacro with-printed-log (() &body body)
  `(let ((log:*log-backend* (make-instance 'printing-log))
         (log:*log-async* nil)
         (log:*log-level* :info)
         (log:*log-filters* nil))
     ,@body))

;;; 1. Runs and the agent tree ---------------------------------------------------

(defun demo-read ()
  (with-run (run "profile" :form :agent-access :act)
    (let ((entry (find "profile" (ui:ui-runs) :key (lambda (e) (getf e :name)) :test #'equal)))
      (out "(ui-runs) lists it:~%  ~s~%" entry)
      (check (getf entry :access) :act "access level")
      (check (getf entry :title) "Form" "title"))
    (check (ui:find-ui-run "profile") run "find-ui-run" :test #'eq)
    (out "~%(ui-tree-text (ui-tree :run \"profile\")):~%")
    (show-tree "profile")
    (out "~%One node as data:~%  ~s~%"
         (ui:ui-tree :run "profile" :root '("main" "profile" "color")))
    (check (show "(ui-find :run \"profile\" :role :textbox)"
                 (ui:ui-find :run "profile" :role :textbox))
           '(("main" "profile" "name")) "textboxes")
    (check (show "(ui-find :run \"profile\" :name '(:contains \"news\"))"
                 (ui:ui-find :run "profile" :name '(:contains "news")))
           '(("main" "profile" "news")) "name contains")
    (out "~%Depth 1 leaves the form closed:~%")
    (show-tree "profile" :depth 1)))

;;; 2. Acting: fill and submit a form by key path -------------------------------

(defun demo-act ()
  (with-run (run "profile" :form :agent-access :act)
    (flet ((act (path action &rest keys)
             (let ((result (apply #'ui:ui-act path action :run run keys)))
               (out "(ui-act '~s ~s~{ ~s~})~%  => ~s~%" path action keys result)
               result)))
      (act '("main" "profile" "name") :change :value "Ada")
      (act '("main" "profile" "age") :change :value "36")
      (act '("main" "profile" "news") :change :value t)
      (act '("main" "profile" "color") :change :value "green")
      (out "~%:submit reads the fields from the mirror:~%")
      (check (act '("main" "profile") :submit)
             '(:ops 1 :changed (("main" "status")) :closed nil) "submit result")
      (out "~%The agent re-reads only what the commit touched:~%")
      (show-tree run :root '("main" "status"))
      (check (getf (ui:ui-tree :run run :root '("main" "status")) :name)
             "Saved Ada, 36, on, green" "status text")
      (out "~%The whole tree now (state follows the echoes):~%")
      (show-tree run)
      (out "~%:focus is a command, not a message:~%")
      (check (act '("main" "profile" "name") :focus)
             '(:ops 0 :changed nil :closed nil) "focus result"))))

;;; 3. Native modals are nodes: dialog, file chooser, alert --------------------

(defun demo-modals ()
  (with-run (run "windows" :windows :agent-access :act)
    (flet ((act (path action &rest keys)
             (let ((result (apply #'ui:ui-act path action :run run keys)))
               (out "(ui-act '~s ~s~{ ~s~})~%  => ~s~%" path action keys result)
               result)))
      (act '("main" "bar" "file" "about") :click)
      (show-tree run :root '("main" "about-dialog"))
      (check (getf (act '("main" "about-dialog" "close") :click) :closed)
             '(("main" "about-dialog")) "dialog closed")
      (out "~%")
      (act '("main" "bar" "file" "open") :click)
      (out "  ~s~%" (ui:ui-tree :run run :root '("main" "chooser")))
      (act '("main" "chooser") :choose :value '("/tmp/a.lisp" "/tmp/b.asd"))
      (out "~%")
      (act '("tray" "tray-menu" "quit") :click)
      (out "  ~s~%" (ui:ui-tree :run run :root '("main" "confirm")))
      (act '("main" "confirm") :dismiss :value "No")
      (out "~%")
      (show-tree run :root '("main" "status"))
      (check (ui:ui-find :run run :role :alert) '() "no alert left")
      (check (search "files=2 answer=NO" (getf (ui:ui-tree :run run :root '("main" "status")) :name))
             nil "status" :test (lambda (a e) (declare (ignore e)) (and a t))))))

;;; 4. A failure path: UI-NOT-ACTIONABLE and its restarts ------------------------

(defun demo-not-actionable ()
  (with-run (run "counter" :counter :agent-access :act)
    (show-tree run)
    (out "~%Clicking the disabled \"-\":~%")
    (let ((c (refusal (lambda () (ui:ui-act '("main" "dec") :click :run run)))))
      (refusal-line c)
      (out "  report: ~a~%" c)
      (check (ui:ui-error-reason c) :disabled "disabled"))
    (out "~%The other reasons:~%")
    (dolist (case '((("main" "nope") :click :missing)
                    (("main" "count") :click :no-handler)
                    (("main" "inc") :explode :no-handler)))
      (destructuring-bind (path action reason) case
        (let ((c (refusal (lambda () (ui:ui-act path action :run run)))))
          (refusal-line c)
          (check (ui:ui-error-reason c) reason "reason"))))
    (out "~%A handler picks USE-VALUE with another key path (\"+\" instead):~%")
    (let ((seen '()))
      (check (show "(handler-bind ((ui-not-actionable … (use-value '(\"main\" \"inc\")))) (ui-act '(\"main\" \"dec\") :click))"
                   (handler-bind ((ui:ui-not-actionable
                                    (lambda (c)
                                      (setf seen (mapcar #'restart-name (compute-restarts c)))
                                      (use-value '("main" "inc") c))))
                     (ui:ui-act '("main" "dec") :click :run run)))
             '(:ops 2 :changed (("main" "count") ("main" "dec")) :closed nil) "use-value result")
      (out "  restarts offered: ~s~%"
           (remove-if-not (lambda (n) (member n '(ui:skip-action use-value))) seen)))
    (out "~%SKIP-ACTION gives up on that one action:~%")
    (check (show "(… (invoke-restart 'ui:skip-action) …  (ui-act '(\"main\" \"nope\") :click))"
                 (handler-bind ((ui:ui-not-actionable
                                  (lambda (c) (invoke-restart (find-restart 'ui:skip-action c)))))
                   (ui:ui-act '("main" "nope") :click :run run)))
           nil "skip-action")
    (show-tree run)))

;;; 5. Access: levels, a policy, approval, the log ------------------------------

(defun demo-policy ()
  (out "The default is read-only:~%")
  (with-run (run "counter" :counter)
    (check (show "(ui-run-agent-access run)" (ui:ui-run-agent-access run)) :read "default access")
    (show-tree run)
    (with-printed-log ()
      (let ((c (refusal (lambda () (ui:ui-act '("main" "inc") :click :run run)))))
        (refusal-line c)
        (check (ui:ui-error-reason c) :denied "read-only refuses")
        (out "  why (policy-explain):~%~{    ~a~%~}"
             (split-lines (policy:policy-explain (ui:ui-error-decision c)))))))
  (out "~%:none refuses reading too:~%")
  (with-run (run "counter" :counter :agent-access :none)
    (let ((c (refusal (lambda () (ui:ui-tree :run run)))))
      (refusal-line c)
      (check (ui:ui-error-action c) :read "read refused")))
  (out "~%A policy: reading is free, \"+\" asks, \"-\" is forbidden:~%")
  (let ((rules '((permit :id "read" :action "read")
                 (ask :id "ask-before-inc" :action "click" :resource "main/inc")
                 (forbid :id "never-dec" :action "click" :resource "main/dec"))))
    (out "~{  ~s~%~}" rules)
    (with-run (run "counter" :counter
                   :agent-access (policy:make-policy :name "counter-agent" :rules rules))
      (check (getf (find "counter" (ui:ui-runs) :key (lambda (e) (getf e :name)) :test #'equal)
                   :access)
             :policy "access shown as :policy")
      (with-printed-log ()
        (out "~%Nobody answers the question: refused.~%")
        (let ((c (refusal (lambda () (ui:ui-act '("main" "inc") :click :run run)))))
          (refusal-line c)
          (check (policy:decision-effect (ui:ui-error-decision c)) :ask "the :ask decision"))
        (out "~%A harness approves (the agent is \"claude\"):~%")
        (let ((ui:*ui-agent* "claude"))
          (check (handler-bind ((ui:ui-action-needs-approval
                                  (lambda (c)
                                    (out "  ui-action-needs-approval: ~s on ~s (an error? ~s)~%"
                                         (ui:ui-error-action c) (ui:ui-error-key-path c)
                                         (typep c 'error))
                                    (invoke-restart (find-restart 'ui:approve c)))))
                   (ui:ui-act '("main" "inc") :click :run run))
                 '(:ops 2 :changed (("main" "count") ("main" "dec")) :closed nil) "approved click"))
        (out "~%A harness denies:~%")
        (let ((c (refusal (lambda ()
                            (handler-bind ((ui:ui-action-needs-approval
                                             (lambda (c) (invoke-restart (find-restart 'ui:deny c)))))
                              (ui:ui-act '("main" "inc") :click :run run))))))
          (refusal-line c))
        (out "~%\"-\" is enabled now, and forbidden:~%")
        (let ((c (refusal (lambda () (ui:ui-act '("main" "dec") :click :run run)))))
          (refusal-line c)
          (out "  why (policy-explain):~%~{    ~a~%~}"
               (split-lines (policy:policy-explain (ui:ui-error-decision c))))
          (check (ui:ui-error-reason c) :denied "forbidden")))
      (show-tree run :root '("main" "count"))
      (check (getf (ui:ui-tree :run run :root '("main" "count")) :name) "Count: 1" "one click landed"))))

(defun split-lines (text)
  (loop with start = 0
        for end = (position #\Newline text :start start)
        for line = (subseq text start end)
        when (plusp (length line)) collect line
        while end
        do (setf start (1+ end))))

;;; 6. Waiting on the virtual clock, watching commits ---------------------------

(defun wait-until (predicate &key (timeout 5))
  "Poll PREDICATE (watchers run on another thread). -> its value, or NIL."
  (loop with deadline = (+ (get-internal-real-time) (* timeout internal-time-units-per-second))
        for value = (funcall predicate)
        when value return value
        when (> (get-internal-real-time) deadline) return nil
        do (sleep 0.01)))

(defun demo-wait-and-watch ()
  (with-run (run "clock" :clock)
    (let* ((backend (ui:ui-run-backend run))
           (lock (bt:make-lock))
           (commits '())
           (threads '())
           (token (ui:ui-watch (lambda (commit)
                                 (bt:with-lock-held (lock)
                                   (push commit commits)
                                   (pushnew (bt:current-thread) threads)))
                               :run run)))
      (show-tree run)
      (out "~%The clock is virtual: ~s. Waiting for the ticks text to read \"3\":~%"
           (ui:backend-clock backend))
      (check (show "(ui-wait-for '(:role :text :name \"3\") :run run :timeout 10)"
                   (ui:ui-wait-for '(:role :text :name "3") :run run :timeout 10))
             '(("main" "ticks")) "wait-for match")
      (check (show "(backend-clock backend)" (ui:backend-clock backend)) 3 "clock after the wait" :test #'=)
      (out "~%Something that never appears times out, on the same clock:~%")
      (handler-case (ui:ui-wait-for '(:name "never") :run run :timeout 2.5)
        (ui:ui-wait-timeout (c)
          (out "  ui-wait-timeout: spec ~s, seconds ~s~%" (ui:ui-error-spec c) (ui:ui-error-seconds c))
          (check (ui:backend-clock backend) 5.5 "clock after the timeout" :test #'=)))
      (out "  clock: ~s~%" (ui:backend-clock backend))
      (check (and (wait-until (lambda () (bt:with-lock-held (lock) (>= (length commits) 5)))) t)
             t "five commits watched")
      (out "~%The watcher saw each commit, off the UI thread:~%")
      (bt:with-lock-held (lock)
        (dolist (commit (reverse commits)) (out "  ~s~%" commit))
        (check (member (bt:current-thread) threads) nil "not the UI thread"))
      (check (show "(ui-unwatch token)" (ui:ui-unwatch token)) t "unwatch")
      (check (show "(ui-unwatch token)" (ui:ui-unwatch token)) nil "unwatch twice"))))

(defclass key-screen () ()
  (:documentation "A screen with a recovery key. The model is the text of the last badge."))

(defparameter *recovery-key* "tango-9431"
  "What no agent may read, wherever the screen shows it.")

(defmethod ui:ui-init ((program key-screen))
  "not shown yet")

(defmethod ui:ui-update ((program key-screen) model message)
  (if (stringp message) message model))

(defmethod ui:ui-view ((program key-screen) model)
  (ui:window
   (list (ui:badge model :key "last"
                   ;; public until it shows the key
                         :a11y (when (search *recovery-key* model) '(:secret t)))
         (ui:badge *recovery-key* :key "key" :a11y '(:secret t :label "Recovery key"))
         (ui:code-block (format nil "restore --key ~a" *recovery-key*)
                        :key "command" :a11y '(:secret t))
         (ui:table (list (list "laptop" *recovery-key*)) (list (canvas:column "Device" #'first) (canvas:column "Key" #'second))
                   :key "devices" :a11y '(:secret t))
         (ui:button (format nil "Copy ~a" *recovery-key*)
                    :key "copy" :on-click "copied" :a11y '(:secret t))
         ;; asked until it is answered
         (when (equal model "not shown yet")
           (ui:alert (format nil "Write down ~a" *recovery-key*)
                     :title "Recovery" :key "ask"
                     :buttons '(("Done" . "written down") ("Later" . "put off"))
                     :a11y '(:secret t))))
   :key "main" :title "Recovery"))

(defun demo-secrets ()
  (with-run (run "recovery" (make-instance 'key-screen) :agent-access :act)
    (flet ((tells-p (value) (and (search *recovery-key* (prin1-to-string value)) t)))
      (out "The program shows a recovery key in five nodes, each marked :a11y (:secret t):~%")
      (show-tree run)
      (check (tells-p (ui:ui-tree :run run)) nil "no key in the tree")
      (check (tells-p (ui:ui-tree-text (ui:ui-tree :run run))) nil "no key in the text")
      (out "~%The program's own :label is the public name; without one the name is :redacted:~%")
      (check (show "(ui-find :name \"Recovery key\")" (ui:ui-find :run run :name "Recovery key"))
             '(("main" "key")) "found by its label")
      (check (show "(ui-find :name '(:contains \"tango\"))"
                   (ui:ui-find :run run :name '(:contains "tango")))
             '() "the key is not found")
      (check (show "(ui-find :name '(:contains \"no such\"))"
                   (ui:ui-find :run run :name '(:contains "no such")))
             '() "the same answer as for a wrong guess")
      (check (tells-p (show "(ui-node-props '(\"main\" \"devices\"))"
                            (ui:ui-node-props '("main" "devices") :run run)))
             nil "no key in the props")
      (out "~%A marked alert tells its button labels, so the agent can choose; not its title or message:~%")
      (let ((alert (ui:ui-tree :run run :root '("main" "ask"))))
        (out "  ~s~%" alert)
        (check (list (getf alert :options) (getf alert :name) (getf alert :text))
               '(("Done" "Later") :redacted :redacted) "the labels and nothing else"))
      (check (getf (show "(ui-act '(\"main\" \"ask\") :dismiss :value \"Later\")"
                         (ui:ui-act '("main" "ask") :dismiss :value "Later" :run run))
                   :closed)
             '(("main" "ask")) "the answer closed the alert")
      (out "~%Path, role and actions stay, so the agent still uses the button by its path:~%")
      (check (getf (show "(ui-act '(\"main\" \"copy\") :click)"
                         (ui:ui-act '("main" "copy") :click :run run))
                   :changed)
             '(("main" "last")) "the click changed the badge")
      (check (show "(ui-tree :root '(\"main\" \"last\"))"
                   (getf (ui:ui-tree :run run :root '("main" "last")) :name))
             "copied" "a public badge has its text")
      (out "~%The program puts the key in that badge and marks it in the same step:~%")
      (ui:ui-send (format nil "last used: ~a" *recovery-key*) run)
      (ui:ui-run-step run)
      (check (show "(ui-tree :root '(\"main\" \"last\"))"
                   (getf (ui:ui-tree :run run :root '("main" "last")) :name))
             :redacted "hidden from the first commit that has it"))))

;;; 8. The caret: read it, set it, insert at it --------------------------------

(defclass note-screen () ()
  (:documentation "A note and a passphrase. The model is (note . passphrase)."))

(defmethod ui:ui-init ((program note-screen))
  (cons "Meet at the harbour" "tango-9431"))

(defmethod ui:ui-update ((program note-screen) model message)
  (destructuring-bind (what text) message
    (ecase what
      (:note (cons text (cdr model)))
      (:passphrase (cons (car model) text)))))

(defmethod ui:ui-view ((program note-screen) model)
  (ui:window
   (list (ui:text-input "note" :key "note" :label "Note" :value (car model) :on-change '(:note))
         (ui:text-input "passphrase" :key "passphrase" :label "Passphrase" :value (cdr model)
                                     :on-change '(:passphrase) :a11y '(:secret t)))
   :key "main" :title "Notes"))

(defun demo-caret ()
  ;; No display backend reports a caret yet, so the headless one plays the display and
  ;; UI-FIRE the person at it.
  (with-run (run "notes" (make-instance 'note-screen)
                 :agent-access :act
                 :backend (make-instance 'headless:headless-backend
                                         :capabilities '(:text-selection t)))
    (flet ((note () (ui:ui-node-state '("main" "note") :run run))
           (act (key action value &rest options)
             (apply #'ui:ui-act (list "main" key) action :value value :run run options))
           (text () (car (ui:ui-model run))))
      (out "The person selects a word; the agent reads which one:~%")
      (headless:ui-fire run '("main" "note") :select-text 8 11)
      (show-tree run)
      (destructuring-bind (&key value selection &allow-other-keys)
          (ui:ui-tree :run run :root '("main" "note"))
        (check (show "the selected text" (apply #'subseq value (sort (copy-list selection) #'<)))
               "the" "the word"))
      (out "~%It writes in place of it, then places the caret and writes there:~%")
      (act "note" :insert-text "our")
      (check (show "the note" (text)) "Meet at our harbour" "in place of the selection")
      (act "note" :select-text '(0 0))
      (act "note" :insert-text "1. ")
      (check (show "the note" (text)) "1. Meet at our harbour" "at the caret")
      (check (show "(ui-node-state '(\"main\" \"note\"))" (note)) '(:caret 3) "behind the insert")

      (out "~%The person types between the agent's read and its insert. No letter is lost:~%")
      (headless:ui-fire run '("main" "note") :insert-text "(!) ")
      (act "note" :insert-text "soon: ")
      (check (show "the note" (text)) "1. (!) soon: Meet at our harbour" "both edits are there")

      (out "~%An agent that wants to know of it says what it read; it is told, and reads again:~%")
      (let ((read (text)))
        (headless:ui-fire run '("main" "note") :insert-text "now ")
        (ui:ui-run-step run)
        (handler-bind ((ui:ui-stale-change
                         (lambda (c)
                           (check (show "ui-stale-change, the text now" (ui:ui-stale-change-current c))
                                  (text) "what is there now")
                           (invoke-restart 'ui:use-current))))
          (act "note" :select-text (list 0 (length read)) :saw read)))
      (check (getf (note) :selection) nil "nothing was selected")

      (out "~%A place the text does not have is refused, not moved to one near it:~%")
      (let ((c (refusal (lambda () (act "note" :select-text '(0 999))))))
        (refusal-line c)
        (check (ui:ui-error-reason c) :outside-text "outside the text"))

      (out "~%The passphrase tells no place, and takes no selection. An insert goes in and tells nothing:~%")
      (let ((node (ui:ui-tree :run run :root '("main" "passphrase"))))
        (out "  ~s~%" node)
        (check (list (getf node :caret) (getf node :selection) (getf node :value))
               '(nil nil :redacted) "no caret, no selection, no value"))
      (let ((c (refusal (lambda () (act "passphrase" :select-text '(0 1))))))
        (refusal-line c)
        (check (ui:ui-error-reason c) :no-handler "not an action of a secret field"))
      (act "passphrase" :insert-text "-x")
      (check (cdr (ui:ui-model run)) "tango-9431-x" "the program has it")

      (out "~%A backend that does not say where the caret is has no such action:~%"))
    (with-run (other "notes elsewhere" (make-instance 'note-screen) :agent-access :act)
      (check (show "(ui-node-state '(\"main\" \"note\"))"
                   (ui:ui-node-state '("main" "note") :run other))
             nil "no made-up place")
      (let ((c (refusal (lambda () (ui:ui-act '("main" "note") :insert-text :value "x" :run other)))))
        (refusal-line c)
        (check (ui:ui-error-reason c) :no-handler "refused")))))

;;; Entry point -----------------------------------------------------------------

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-protocol ~a (ui-protocol/headless, ui-protocol/gallery), policy-protocol ~a, log-protocol ~a~%(~a ~a)~%"
       (system-version "ui-protocol") (system-version "policy-protocol")
       (system-version "log-protocol")
       (lisp-implementation-type) (lisp-implementation-version))
  (section "1. Runs and the agent tree (form)"
    (demo-read))
  (section "2. Acting: fill and submit a form by key path"
    (demo-act))
  (section "3. Native modals are nodes: dialog, file chooser, alert (windows)"
    (demo-modals))
  (section "4. A failure path: UI-NOT-ACTIONABLE, USE-VALUE and SKIP-ACTION (counter)"
    (demo-not-actionable))
  (section "5. Access: read-only by default, a policy, approval, the log (counter)"
    (demo-policy))
  (section "6. UI-WAIT-FOR on the virtual clock, UI-WATCH (clock)"
    (demo-wait-and-watch))
  (section "7. What a secret node tells (a recovery key)"
    (demo-secrets))
  (section "8. The caret of a text field: read, set, insert (a note)"
    (demo-caret))
  (banner "Summary")
  (out "~d checks, ~d mismatches, sections stopped: ~s~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (finish-output)
  (and (zerop *mismatches*) (null *failed-sections*)))
