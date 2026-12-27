;;;; ui-backend-tui 0.7.0: a ui-protocol program in a terminal, drawn in cells
;;;; through tui-protocol. Brief: cl-stack docs/capabilities/ui.md, "Terminal
;;;; backend rules (U6)".
;;;;
;;;; Nothing here needs a console: section 3 runs a real tui-protocol loop on the
;;;; in-memory terminal of tui-backend-terminal, the others drive a run with no loop
;;;; (UI-TUI-INPUT, UI-RUN-STEP, UI-TUI-SCREEN).

(in-package #:harness-demos-ui-tui)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun banner (title)
  (out "~%== ~a ==~%" title))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (e)
         (push ,title *failed-sections*)
         (out "  SECTION STOPPED: ~a: ~a~%" (type-of e) e)))))

(defun show (form-text value)
  "Print a call and its value. Returns VALUE."
  (out "  ~a~%    => ~s~%" form-text value)
  value)

(defun show-screen (rows &optional (indent "    "))
  "Print a text capture inside a frame, so trailing blanks and empty rows show."
  (let ((width (reduce #'max rows :key #'length :initial-value 0)))
    (out "~a+~a+~%" indent (make-string width :initial-element #\-))
    (dolist (row rows)
      (out "~a|~a~a|~%" indent row
           (make-string (- width (length row)) :initial-element #\Space)))
    (out "~a+~a+~%" indent (make-string width :initial-element #\-))))

(defun trim-screen (rows)
  "ROWS without the empty rows between the last content row and the status row."
  (let ((last (position-if (lambda (row) (plusp (length row))) rows :from-end t)))
    (subseq rows 0 (if last (1+ last) 0))))

(defun wait-until (predicate &key (timeout 10))
  "Poll PREDICATE every 10 ms. -> its true value, or NIL after TIMEOUT seconds."
  (loop with deadline = (+ (get-internal-real-time)
                           (* timeout internal-time-units-per-second))
        for value = (funcall predicate)
        when value return value
        when (> (get-internal-real-time) deadline) return nil
        do (sleep 0.01)))

;;; Every agent action is logged through log-protocol (harness/ui-agent prints
;;; the records); here two runs take each step, so the records are dropped.

(defclass quiet-log (log:log-backend) ())

(defmethod log:backend-log ((b quiet-log) level logger-name message &key fields layout format)
  (declare (ignore level logger-name message fields layout format))
  nil)

(defmacro with-quiet-log (() &body body)
  `(let ((log:*log-backend* (make-instance 'quiet-log))
         (log:*log-async* nil))
     ,@body))

;;; Runs with no loop -----------------------------------------------------------

(defun use-placeholder (condition)
  (invoke-restart (find-restart 'ui:use-placeholder condition)))

(defun start (program &rest options &key (cols 72) (rows 20) &allow-other-keys)
  "A started run of PROGRAM on a terminal backend with a virtual clock, on this
thread, the first batch run. The other OPTIONS are MAKE-UI-RUN's."
  (let* ((backend (uit:make-ui-tui-backend :cols cols :rows rows :clock :virtual))
         (run (apply #'ui:make-ui-run program backend
                     (loop for (k v) on options by #'cddr
                           unless (member k '(:cols :rows)) append (list k v)))))
    (ui:ui-run-start run)
    (ui:ui-run-step run)
    run))

(defun key (name &key text modifiers)
  (tui:make-key-message :key name :text text :modifiers modifiers :action :press))

(defun press (run name &rest options)
  "A key press as user input, then the batch. -> the events the run took."
  (prog1 (uit:ui-tui-input run (apply #'key name options))
    (ui:ui-run-step run)))

(defun char-press (run char)
  "CHAR typed on the keyboard, as tui-protocol's decoder reports it."
  (press run
         (cond ((char= char #\Space) :space)
               ((alpha-char-p char) (intern (string (char-upcase char)) :keyword))
               (t :unidentified))
         :text (string char)
         :modifiers (if (upper-case-p char) '(:shift) '())))

(defun type-text (run string)
  (loop for char across string
        append (char-press run char)))

(defun tree-text (run)
  (ui:ui-tree-text (ui:ui-tree :run run)))

;;; 1. The gallery in the terminal ------------------------------------------------

(defun advance (run seconds)
  "Let SECONDS pass on RUN's virtual clock, each due timer and its batch in order."
  (let* ((backend (ui:ui-run-backend run))
         (target (+ (ui:backend-clock backend) seconds)))
    (loop while (ui:backend-wait backend run (- target (ui:backend-clock backend)))
          do (ui:ui-run-step run))))

(defun script-step (run step headless-p)
  "One step of a gallery agent script on RUN."
  (destructuring-bind (op &rest arguments) step
    (ecase op
      (:act
       (destructuring-bind (key-path action &optional (value nil value-p)) arguments
         ;; a script may act on a node that is disabled at that point: skipped
         (handler-bind ((ui:ui-not-actionable
                          (lambda (c) (invoke-restart (find-restart 'ui:skip-action c)))))
           (if value-p
               (ui:ui-act key-path action :value value :run run)
               (ui:ui-act key-path action :run run)))))
      (:fire
       (destructuring-bind (key-path event &rest payload) arguments
         (apply #'ui:ui-dispatch run (if key-path (ui:ui-handle run key-path) 0) event payload)
         (ui:ui-run-step run)))
      (:advance
       (if headless-p
           (headless:ui-advance run (first arguments))
           (advance run (first arguments)))))))

(defun same-state-p (run twin)
  "The terminal backend's own tree, the commit number and the agent tree of RUN
equal the headless TWIN's."
  (and (equal (uit:ui-tui-snapshot run) (headless:ui-snapshot twin))
       (eql (ui:ui-run-commit run) (ui:ui-run-commit twin))
       (equal (tree-text run) (tree-text twin))))

(defun twin-backend ()
  "A headless backend that can and cannot do what a terminal can and cannot: it says
where the caret of a text field is, and draws no chart and no drawing."
  (make-instance 'headless:headless-backend
                 :refuse '(ui:chart ui:drawing-view)
                 :capabilities (list* :text-selection t
                                      (ui:backend-capabilities
                                       (make-instance 'headless:headless-backend)))))

(defun show-program (name)
  "The gallery program NAME on the terminal backend and on a headless twin.
-> (values all-equal equal-commits commits)."
  (let* ((placeholders 0)
         (run (handler-bind ((ui:ui-unsupported-node
                               (lambda (c) (incf placeholders) (use-placeholder c))))
                (start (gallery:gallery-program name) :agent-access :act)))
         (twin (handler-bind ((ui:ui-unsupported-node #'use-placeholder))
                 (headless:make-headless-ui
                  (gallery:gallery-program name)
                  :agent-access :act
                  :backend (twin-backend))))
         (script (gallery:gallery-agent-script name))
         (commits 1)
         (equal-commits (if (same-state-p run twin) 1 0)))
    (out "~%-- ~(~a~): ~d script step~:p~[~:;, ~:*~d node~:p with no terminal form shown as a placeholder~] --~%"
         name (length script) placeholders)
    (out "  the screen after the first commit, (ui-tui-screen run), 72 x 20:~%")
    (show-screen (trim-screen (uit:ui-tui-screen run)))
    (handler-bind ((ui:ui-unsupported-node #'use-placeholder))
      (dolist (step script)
        (script-step run step nil)
        (script-step twin step t)
        (incf commits)
        (when (same-state-p run twin) (incf equal-commits))))
    (when script
      (out "  the screen after the script:~%")
      (show-screen (trim-screen (uit:ui-tui-screen run))))
    (out "  ~d of ~d states equal the headless twin (native tree, commit number, agent tree)~%"
         equal-commits commits)
    (values (= equal-commits commits) equal-commits commits)))

(defun demo-gallery ()
  "-> true when every state of every program equalled the twin's."
  (with-quiet-log ()
    (let ((programs 0) (programs-ok 0) (commits 0) (commits-ok 0))
      (dolist (name (append (gallery:gallery-names) '(:vocabulary :selection)))
        (multiple-value-bind (ok equal total) (show-program name)
          (incf programs)
          (when ok (incf programs-ok))
          (incf commits total)
          (incf commits-ok equal)))
      (out "~%gallery in the terminal: ~d of ~d programs, ~d of ~d states equal the headless twin~%"
           programs-ok programs commits-ok commits)
      (check programs-ok programs "every gallery program")
      (= programs-ok programs))))

;;; 2. Keys and an agent on one run -------------------------------------------------

(defclass sign-up () ()
  (:documentation "A name field, a checkbox and a button. The model is a plist."))

(defmethod ui:ui-init ((program sign-up))
  (values (list :name "" :news nil :sent nil) nil))

(defmethod ui:ui-update ((program sign-up) model message)
  (let ((model (copy-list model)))
    (when (consp message)
      (case (first message)
        (:name (setf (getf model :name) (second message)))
        (:news (setf (getf model :news) (second message)))))
    (when (eq message :send)
      (setf (getf model :sent) t))
    (values model nil)))

(defmethod ui:ui-view ((program sign-up) model)
  (ui:window
   (list (ui:text-input "name" :key "name" :label "Name" :value (getf model :name)
                               :on-change :name)
         (ui:checkbox "news" :key "news" :label "Send me news" :checked (getf model :news)
                             :on-change :news)
         (ui:button "Send" :key "send" :on-click :send
                           :enabled (plusp (length (getf model :name))))
         (ui:text (if (getf model :sent)
                      (format nil "Sent: ~a~:[~;, with news~]" (getf model :name) (getf model :news))
                      "Not sent yet")
                  :key "status"))
   :key "main" :title "Sign up"))

(defun demo-keys-and-agent ()
  (with-quiet-log ()
    (let ((run (start (make-instance 'sign-up) :cols 40 :rows 8 :agent-access :act
                                                :name "sign-up")))
      (out "A program of one window on a 40 x 8 terminal, no loop: the caller's thread steps it.~%")
      (show-screen (uit:ui-tui-screen run))
      (out "~%The user's side: key messages in, node events out (no raw keys reach the program).~%")
      (check (show "(ui-tui-focus run)" (uit:ui-tui-focus run)) '("main" "name") "first focus")
      (show "(ui-tui-focus-order run)   ; Send is disabled, so it is not in the order"
            (uit:ui-tui-focus-order run))
      (show "type \"Ada\"" (type-text run "Ada"))
      (show "press Tab" (press run :tab))
      (check (show "press Space on the checkbox" (char-press run #\Space))
             '((("main" "news") :change t)) "space checks")
      (show "(ui-tui-focus-order run)   ; the name is not empty: Send joined"
            (uit:ui-tui-focus-order run))
      (show-screen (uit:ui-tui-screen run))
      (out "~%The agent's side, on the same run: the tree, an action by key path, text captures.~%")
      (out "~{    ~a~%~}" (uiop:split-string (string-right-trim '(#\Newline) (tree-text run))
                                             :separator '(#\Newline)))
      (check (show "(ui-act '(\"main\" \"send\") :click)"
                   (ui:ui-act '("main" "send") :click :run run))
             '(:ops 1 :changed (("main" "status")) :closed nil) "ui-act report")
      (check (show "(backend-capabilities backend)"
                   (ui:backend-capabilities (ui:ui-run-backend run)))
             '(:multiple-windows t :tray t :capture :text :tooltip t :context-menu t
               :popover t :drag-and-drop nil :text-selection t) "capabilities")
      (check (show "(ui-capture '(\"main\" \"status\"))   ; a node: the rows of its rectangle"
                   (ui:ui-capture '("main" "status") :run run))
             '("Sent: Ada, with news") "capture of a node")
      (show "(ui-tui-rect run '(\"main\" \"status\"))   ; x y width height, in cells"
            (uit:ui-tui-rect run '("main" "status")))
      (out "  (ui-capture '(\"main\"))   ; a window: the screen~%")
      (let ((capture (ui:ui-capture '("main") :run run)))
        (show-screen capture)
        (check capture (uit:ui-tui-screen run) "a window's capture is the screen"))
      (out "~%A key is rebound with one more fact in the rule data (logic-protocol, Datalog):~%")
      (let* ((rules (append (uit:ui-tui-rules)
                            (list '(logic:rule (:binding :button "F2" :click)))))
             (backend (uit:make-ui-tui-backend :cols 40 :rows 8 :clock :virtual :rules rules))
             (other (ui:make-ui-run (make-instance 'sign-up) backend)))
        (ui:ui-run-start other)
        (ui:ui-run-step other)
        (out "  ~d default rules and facts; one added: (rule (:binding :button \"F2\" :click))~%"
             (length (uit:ui-tui-rules)))
        (type-text other "Bob")
        (press other :tab)
        (press other :tab)
        (show "(ui-tui-focus other)" (uit:ui-tui-focus other))
        (check (show "press F2 on the focused button" (press other :f2))
               '((("main" "send") :click)) "rebound key")
        (ui:ui-stop other))
      (ui:ui-stop run))))

;;; 3. A real loop on the in-memory terminal ----------------------------------------

(defun demo-loop ()
  (with-quiet-log ()
    (let* ((host (uit:make-ui-tui-program (make-instance 'sign-up)
                                          :agent-access :act :name "sign-up-loop"))
           (tui (tt:make-headless-tui host :cols 40 :rows 8 :mouse t
                                           :terminal-backend
                                           (make-instance 'terminal-backend-lisp:lisp-backend))))
      (unwind-protect
           (flet ((on-screen (string)
                    (and (wait-until (lambda () (find-if (lambda (row) (search string row))
                                                         (tt:tui-screen tui))))
                         t)))
             (out "The same program hosted in a tui-protocol loop (make-ui-tui-program), on the~%")
             (out "emulator of tui-backend-terminal: bytes out through the renderer, keys in through~%")
             (out "the decoder. The loop's thread is the UI thread; this thread only watches.~%")
             (check (on-screen "Not sent yet") t "first frame on the emulator")
             (let ((run (uit:ui-tui-program-run host)))
               (check (show "UI thread is another thread"
                            (not (eq (ui:ui-run-ui-thread run) (bt:current-thread))))
                      t "loop thread")
               (tt:tui-type tui "Eve")
               (check (show "(tui-type tui \"Eve\") reaches the screen" (on-screen "Name: Eve"))
                      t "typed text")
               (check (show "(ui-act '(\"main\" \"send\") :click) from this thread"
                            (ui:ui-act '("main" "send") :click :run run))
                      '(:ops 1 :changed (("main" "status")) :closed nil) "ui-act from another thread")
               (check (on-screen "Sent: Eve") t "the action reaches the screen")
               (out "  the emulator's screen, (tui-screen tui):~%")
               (show-screen (mapcar (lambda (row) (string-right-trim " " row)) (tt:tui-screen tui)))
               (out "  UI-TUI-SCREEN from this thread is refused:~%")
               (handler-case (uit:ui-tui-screen run)
                 (ui:ui-wrong-thread (c)
                   (check (show "condition, operation"
                                (list (type-of c) (ui:ui-error-operation c)))
                          '(ui:ui-wrong-thread uit:ui-tui-screen) "wrong thread")))
               (ui:ui-stop run)
               (check (show "(ui-stop run): the run ends and the loop with it"
                            (and (wait-until (lambda () (not (tt:tui-running-p tui)))) t))
                      t "loop ended")
               (show "(ui-run-state run)" (ui:ui-run-state run))))
        (let ((run (uit:ui-tui-program-run host)))
          (when (and run (ui:ui-run-live-p run))
            (ui:ui-stop run)))
        (when (tt:tui-running-p tui)
          (tt:tui-stop tui :timeout 5))))))

;;; 4. Failure paths ------------------------------------------------------------------

(defun restart-names (condition outer)
  "The names of the restarts offered for CONDITION that are not in OUTER."
  (mapcar #'restart-name (set-difference (compute-restarts condition) outer)))

(defun unsupported-program ()
  "The first gallery program with a node the terminal cannot show, or NIL."
  (dolist (name (gallery:gallery-names))
    (let ((backend (uit:make-ui-tui-backend :clock :virtual)))
      (handler-case
          (let ((run (ui:make-ui-run (gallery:gallery-program name) backend)))
            (ui:ui-run-start run)
            (ui:ui-run-step run)
            (ui:ui-stop run))
        (ui:ui-unsupported-node ()
          (return name))))))

(defun demo-no-terminal-form ()
  (let ((name (unsupported-program))
        (outer (compute-restarts)))
    (check (and name t) t "a gallery program has a node with no terminal form")
    (out "The gallery program ~(~a~) holds a node the terminal cannot draw. It is declared,~%" name)
    (out "never dropped: BACKEND-SUPPORTS-P is false, so ui-protocol signals.~%")
    (flet ((mount (restart)
             (let ((seen '()))
               (let ((run (handler-bind
                              ((ui:ui-unsupported-node
                                 (lambda (c)
                                   (push (list (type-of c)
                                               (class-name (class-of (ui:ui-error-node c)))
                                               (sort (restart-names c outer) #'string<))
                                         seen)
                                   (invoke-restart (find-restart restart c)))))
                            (start (gallery:gallery-program name) :cols 60 :rows 16))))
                 (values run (reverse seen))))))
      (multiple-value-bind (run seen) (mount 'ui:use-placeholder)
        (dolist (entry (remove-duplicates seen :test #'equal))
          (out "  ~s on a ~s; restarts ~s~%" (first entry) (second entry) (third entry)))
        (check (and seen (subsetp '(ui:skip-node ui:use-placeholder) (third (first seen)))) t
               "both restarts are offered")
        (out "  USE-PLACEHOLDER: a text with the class name takes its place.~%")
        (show-screen (trim-screen (uit:ui-tui-screen run)))
        (ui:ui-stop run))
      (multiple-value-bind (run seen) (mount 'ui:skip-node)
        (declare (ignore seen))
        (out "  SKIP-NODE: the node is left out.~%")
        (show-screen (trim-screen (uit:ui-tui-screen run)))
        (ui:ui-stop run)))))

(defun demo-rejected-rule ()
  (let ((rules (append (list '(bogus rule)) (uit:ui-tui-rules)))
        (outer (compute-restarts)))
    (out "The key rules are compiled once, when the backend is made. A rule logic-protocol~%")
    (out "rejects signals there, not at the first key press.~%")
    (handler-case (uit:make-ui-tui-backend :rules rules)
      (logic:logic-syntax-error (c)
        (check (show "(make-ui-tui-backend :rules '((bogus rule) ...)) signals" (type-of c))
               'logic:logic-syntax-error "rejected rule")))
    (let* ((offered nil)
           (backend (handler-bind ((logic:logic-syntax-error
                                     (lambda (c)
                                       (setf offered (sort (restart-names c outer) #'string<))
                                       (invoke-restart (find-restart 'logic:drop-rule c)))))
                      (uit:make-ui-tui-backend :rules rules :cols 40 :rows 8 :clock :virtual)))
           (run (ui:make-ui-run (make-instance 'sign-up) backend)))
      (show "restarts offered" offered)
      (check (and (member 'logic:drop-rule offered) t) t "drop-rule is offered")
      (ui:ui-run-start run)
      (ui:ui-run-step run)
      (check (show "after DROP-RULE the backend works: type \"Z\"" (type-text run "Z"))
             '((("main" "name") :change "Z")) "the backend made without the rule works")
      (ui:ui-stop run))))

;;; Entry point -------------------------------------------------------------------------

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun checkout-p (name)
  "Whether the system NAME was loaded from a git checkout, not an installed package."
  (let ((git (merge-pathnames ".git" (asdf:system-source-directory name))))
    (and (or (uiop:file-exists-p git)
             (uiop:directory-exists-p (uiop:ensure-directory-pathname git)))
         t)))

(defun os-name ()
  "Windows 11 reports itself as 10.0 with a build number from 22000."
  (let* ((version (software-version))
         (build (and version (uiop:os-windows-p)
                     (parse-integer version :start (1+ (or (position #\. version :from-end t) -1))
                                            :junk-allowed t))))
    (format nil "~a~@[ (~a)~]"
            (cond ((null build) (software-type))
                  ((>= build 22000) "Windows 11")
                  (t "Windows"))
            version)))

(defun run-demos ()
  "Run every section. -> true when every gallery program matched, no section
stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (let ((*package* (find-package '#:harness-demos-ui-tui))
        (*print-pretty* nil)
        (checkouts (remove-if-not #'checkout-p '("ui-backend-tui" "ui-protocol" "tui-protocol" "ui-layout")))
        (gallery-ok nil))
    (out "Captured from ~:[the installed packages~;unpublished git checkouts of ~:*~{~a~^ and ~}~], on ~a.~%"
         checkouts (os-name))
    (out "ui-backend-tui ~a, ui-protocol ~a (ui-protocol/headless, ui-protocol/gallery), tui-protocol ~a, tui-backend-terminal ~a, terminal-backend-lisp ~a~%(~a ~a)~%"
         (system-version "ui-backend-tui") (system-version "ui-protocol")
         (system-version "tui-protocol") (system-version "tui-backend-terminal")
         (system-version "terminal-backend-lisp")
         (lisp-implementation-type) (lisp-implementation-version))
    (out "No console is used: every screen below is a text capture of an in-memory terminal.~%")
    (section "1. The ui-protocol gallery in a terminal, with text captures"
      (setf gallery-ok (demo-gallery)))
    (section "2. Keys become node events; an agent drives the same run by key path"
      (demo-keys-and-agent))
    (section "3. A real tui-protocol loop on the in-memory terminal, driven from a second thread"
      (demo-loop))
    (section "4. A failure path: a node with no terminal form (UI-UNSUPPORTED-NODE)"
      (demo-no-terminal-form))
    (section "5. A failure path: a key rule logic-protocol rejects (LOGIC-SYNTAX-ERROR)"
      (demo-rejected-rule))
    (section "6. The wider vocabulary, worked from the keyboard"
      (demo-vocabulary))
    (section "7. An agent edits a text field beside the person who types in it"
      (demo-pair))
    (section "8. A layout that changes with the width of the terminal"
      (demo-widths))
    (section "9. Two terminals on one run"
      (demo-two-terminals))
    (section "10. An agent asks, a person answers: which button is chosen"
      (demo-approvals))
    (section "11. An emoji of several code points is one character"
      (demo-whole-characters))
    (banner "Summary")
    (out "~d checks, ~d mismatches, sections stopped: ~s~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and gallery-ok (zerop *mismatches*) (null *failed-sections*))))

(defun main ()
  "RUN-DEMOS, then exit: 0 when it returned true, 1 otherwise."
  (uiop:quit (if (run-demos) 0 1)))
