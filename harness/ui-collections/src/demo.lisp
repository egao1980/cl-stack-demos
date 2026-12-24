;;;; ui-protocol 0.6.0 (slice UL) on the headless backend: a catalogue browser.
;;;; 10000 items are shown through a window of 20 (COLLECTION), the layout is
;;;; chosen by a logic-protocol rule over a view's width (CHOOSE), the search
;;;; field moves between the layouts and keeps its handle (a run key), and what
;;;; a view holds apart from the model goes from one view to another (a
;;;; restoration record and a hand-off). One process, no network, no display.
;;;;
;;;; Every value printed comes from the run; CHECK compares it with what the
;;;; brief (cl-stack docs/capabilities/ui.md, "UL contract") says. Only exports
;;;; of ui-protocol, ui-protocol/headless, logic-protocol and log-protocol are used.

(in-package #:harness-demos-ui-collections)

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

(defun show-text (form-text text)
  "Print a call and the text it returned, line by line. Returns TEXT."
  (out "~A" form-text)
  (with-input-from-string (in text)
    (loop for line = (read-line in nil)
          while line do (out "  | ~A" line)))
  text)

(defun show-ops (ops)
  "Print OPS, one per line; a :create without its props. Returns OPS."
  (dolist (op ops ops)
    (if (eq (first op) :create)
        (out "  (~{~S~^ ~} ...)" (subseq op 0 3))
        (out "  ~S" op))))

(defun own-restarts (condition)
  "The names of the restarts for CONDITION, up to the first one of the caller's
top level (ABORT, or CONTINUE of an --eval option)."
  (loop for restart in (compute-restarts condition)
        until (member (restart-name restart) '(abort continue))
        collect (restart-name restart)))

(defun report (condition)
  "CONDITION's report on one line: its class, then its text."
  (let ((*print-pretty* nil))
    (format nil "~A: ~A" (type-of condition) condition)))

(defvar *log-records* '() "The log records of the current section, newest first: (level message fields).")

(defclass printing-log (log:log-backend) ())

(defmethod log:backend-log ((b printing-log) level logger-name message &key fields layout format)
  (declare (ignore logger-name layout format))
  (push (list level message fields) *log-records*)
  (let ((*print-pretty* nil))
    (out "  log ~S ~S ~S" level message fields)))

(defmacro with-printed-log (() &body body)
  "BODY with every log-protocol record printed as a line (UI-ACT logs its caller)."
  `(let ((log:*log-backend* (make-instance 'printing-log))
         (log:*log-async* nil)
         (log:*log-level* :info)
         (log:*log-filters* nil))
     ,@body))

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

;;; The program: a catalogue browser -----------------------------------------

(defparameter +items+ 10000 "Items in the catalogue.")
(defparameter +window+ 20 "Rows the program materialises.")

(defvar *view-calls* 0 "Calls of UI-VIEW, of either program.")

(defun item-key (n) (format nil "item-~D" n))

(defun item-row (n starred)
  "The row of item N: its key is the item's identity."
  (ui:button (format nil "Item ~D~:[~; *~]" n (eql n starred))
             :key (item-key n) :on-click (list :pick n)))

(defun update-catalogue (model message)
  "The update both programs share. The model is a plist."
  (destructuring-bind (kind &rest args) message
    (flet ((with (&rest plist)
             (loop for (k v) on plist by #'cddr
                   do (setf model (list* k v (uiop:remove-plist-key k model))))
             model))
      (ecase kind
        ;; A view (or an agent) asks for rows: the program moves its window.
        (:scrolled (values (with :offset (max 0 (min (first args) (- +items+ +window+)))) nil))
        (:pick (values (with :picked (first args)) nil))
        (:query (values (with :query (first args)) nil))
        (:star (values (with :starred (first args)) nil))
        (:give (values model (ui:hand-off (first args) (second args))))))))

(defclass catalogue () ()
  (:documentation "10000 items through a window of 20; the layout is chosen by the run's rules."))

(defmethod ui:ui-init ((program catalogue))
  (values (list :offset 0 :picked nil :query "" :starred nil) nil))

(defmethod ui:ui-update ((program catalogue) model message)
  (update-catalogue model message))

(defmethod ui:ui-view ((program catalogue) model)
  (incf *view-calls*)
  (destructuring-bind (&key offset picked query starred) model
    (let ((search (ui:text-input "search" :label "Search" :value query :on-change '(:query)
                                          :key (ui:run-key "search"))))
      (ui:window
       (list (ui:text (format nil "Picked: ~:[nothing~;item ~:*~D~]" picked) :key "picked")
             (ui:choose
              (list (ui:alternative
                     (ui:stack (list (ui:stack (list (ui:text "Filters" :key "heading") search)
                                               :key "sidebar")
                                     (ui:text "Two columns" :key "hint"))
                               :direction :horizontal)
                     :when '(:wide ?view) :name :wide)
                    (ui:alternative
                     (ui:stack (list (ui:stack (list search) :key "toolbar")
                                     (ui:text "One column" :key "hint")))
                     :name :narrow))
              :key "layout")
             (ui:collection (loop for n from offset below (+ offset +window+)
                                  collect (item-row n starred))
                            :total +items+ :offset offset :on-range '(:scrolled)
                            :key "items" :a11y '(:label "Items")))
       :key "main" :title "Catalogue"))))

(defparameter +view-rules+
  '((logic:rule (:wide ?v) :- (:view-fact ?v :width ?w) (>= ?w 600)))
  "The breakpoint, a logic-protocol rule over a fact a view reports.")

(defclass full-catalogue () ()
  (:documentation "The same rows as a plain STACK of all 10000: what the window is measured against."))

(defmethod ui:ui-init ((program full-catalogue))
  (values (list :starred nil) nil))

(defmethod ui:ui-update ((program full-catalogue) model message)
  (update-catalogue model message))

(defmethod ui:ui-view ((program full-catalogue) model)
  (incf *view-calls*)
  (let ((starred (getf model :starred)))
    (ui:window
     (list (ui:stack (loop for n below +items+ collect (item-row n starred)) :key "items"))
     :key "main" :title "Catalogue")))

(defparameter +list+ '("main" "items") "The key path of the collection.")

(defmacro with-catalogue ((var &rest keys) &body body)
  "A headless run of the catalogue with the breakpoint rule, stopped at the end."
  `(let ((,var (headless:make-headless-ui (make-instance 'catalogue)
                                          :name "catalogue-browser" :agent-access :act
                                          :view-rules +view-rules+ ,@keys)))
     (unwind-protect (progn ,@body)
       (ui:ui-stop ,var))))

(defun effect (run thunk)
  "Call THUNK -> what it caused: calls of UI-VIEW, commits, ops (a plist)."
  (let ((views *view-calls*)
        (commit (ui:ui-run-commit run)))
    (headless:ui-ops run :clear t)
    (funcall thunk)
    (list :ui-view-calls (- *view-calls* views)
          :commits (- (ui:ui-run-commit run) commit)
          :ops (length (headless:ui-ops run)))))

(defun search-path (run)
  (ui:ui-run-key-path "search" :run run))

;;; 1. A window of 20 on 10000 items ------------------------------------------

(defun demo-window ()
  (with-catalogue (run)
    (let ((list-handle (ui:ui-handle run +list+)))
      (out "The catalogue has 10000 items. The program materialises 20 rows; the tree, the ops")
      (out "and the fact base hold those rows, not the list.")
      (check (show "(length (ui-ops run))   ; the first mount" (length (headless:ui-ops run)))
             54 "ops of the first mount")
      (show-text "(ui-tree-text (ui-tree :run run))" (ui:ui-tree-text (ui:ui-tree :run run)))
      (check (show "(ui-facts run :total)   ; (:total collection-handle n)" (ui:ui-facts run :total))
             `((:total ,list-handle ,+items+)) "the total fact")
      (check (show "(length (ui-facts run :row))   ; one (:row collection row index) per materialised row"
                   (length (ui:ui-facts run :row)))
             +window+ "row facts")

      (out "~%A view scrolls by two rows. It asks for rows with the event :range; the run sends the")
      (out "program its :on-range handler with the two numbers, and the program moves its window:")
      (headless:ui-ops run :clear t)
      (check (show "(ui-fire run '(\"main\" \"items\") :range 2 20)   ; -> the message sent"
                   (headless:ui-fire run +list+ :range 2 20))
             '(:scrolled 2 20) "the range message")
      (headless:ui-step run)
      (out "(ui-ops run)   ; two rows out, two in; the 18 that stay keep their handles")
      (let ((ops (show-ops (headless:ui-ops run))))
        (check (length ops) 9 "ops of a shift by two")
        (check (first ops) `(:set ,list-handle :offset 2) "the offset")
        (check (count :create ops :key #'first) 2 "rows created")
        (check (count :destroy ops :key #'first) 2 "rows destroyed"))

      (out "~%A jump far down the list costs the same as any other change of 20 rows:")
      (headless:ui-ops run :clear t)
      (headless:ui-fire run +list+ :range 4700 20)
      (headless:ui-step run)
      (check (show "(length (ui-ops run))   ; after (ui-fire run ... :range 4700 20)"
                   (length (headless:ui-ops run)))
             81 "ops of a jump")
      (show-text "(ui-tree-text (ui-tree :run run :root '(\"main\" \"items\") :depth 0))"
                 (ui:ui-tree-text (ui:ui-tree :run run :root +list+ :depth 0)))

      (out "~%Where is the row of an item? Its key path, when it is materialised:")
      (check (show "(ui-row '(\"main\" \"items\") 4711 :run run)   ; -> key path, total"
                   (multiple-value-list (ui:ui-row +list+ 4711 :run run)))
             `(("main" "items" "item-4711") ,+items+) "a materialised row")
      (check (show "(ui-row '(\"main\" \"items\") 41 :run run)"
                   (multiple-value-list (ui:ui-row +list+ 41 :run run)))
             `(nil ,+items+) "a row outside the window")
      (check (show "(ui-run-commit run)   ; the mount and two window moves" (ui:ui-run-commit run))
             3 "commits"))))

;;; 2. An agent and a row outside the window ----------------------------------

(defun demo-outside-window ()
  (with-catalogue (run)
    (let ((row '("main" "items" "item-4711")))
      (out "An agent wants to pick item 4711. The window is at the top of the list, so the row is")
      (out "not mounted. UI-ACT signals a condition that names the collection to ask:")
      (let ((result
              (handler-bind
                  ((ui:ui-not-actionable
                     (lambda (c)
                       (out "  ~A" (report c))
                       (check (show "  (ui-error-reason c)" (ui:ui-error-reason c))
                              :outside-window "the reason")
                       (let ((collection (show "  (ui-error-collection c)" (ui:ui-error-collection c))))
                         (check collection +list+ "the collection")
                         (out "  restarts: ~{~A~^, ~}" (own-restarts c))
                         (out "The handler asks that collection for the rows around the item, as a view would:")
                         (let ((report (ui:ui-act collection :range :value '(4700 20) :run run)))
                           (out "(ui-act collection :range :value '(4700 20) :run run)")
                           (out "  => :ops ~D, :changed ~S, ~D paths under :closed"
                                (getf report :ops) (getf report :changed)
                                (length (getf report :closed)))
                           (check (getf report :ops) 81 "ops of the range action")
                           (check (length (getf report :closed)) +window+ "rows that left"))
                         (check (show "(ui-row collection 4711 :run run)"
                                      (ui:ui-row collection 4711 :run run))
                                row "the row is there now")
                         (out "and invokes USE-VALUE with the row's key path: the action is tried again.")
                         (use-value row c)))))
                (multiple-value-list (ui:ui-act row :click :run run)))))
        (check (show "(ui-act '(\"main\" \"items\" \"item-4711\") :click :run run)   ; -> report, commit"
                     result)
               '((:ops 1 :changed (("main" "picked")) :closed nil) 3) "the action's report"))
      (check (show "(getf (ui-model run) :picked)" (getf (ui:ui-model run) :picked))
             4711 "the model")
      (out "~%Unhandled, the caller gets the condition; nothing was done and nothing is logged:")
      (let ((c (handler-case (progn (ui:ui-act '("main" "items" "item-41") :click :run run) nil)
                 (ui:ui-not-actionable (c) c))))
        (check (and c (list (ui:ui-error-reason c) (ui:ui-error-collection c)))
               (list :outside-window +list+) "unhandled")
        (out "  ~A" (report c)))
      (out "A path that no collection covers stays :missing:")
      (let ((c (handler-case (progn (ui:ui-act '("main" "nowhere") :click :run run) nil)
                 (ui:ui-not-actionable (c) c))))
        (check (and c (list (ui:ui-error-reason c) (ui:ui-error-collection c)))
               '(:missing nil) "missing")
        (out "  ~A" (report c))))))

;;; 3. A layout chosen by a rule over a view's width ---------------------------

(defun chosen (run)
  (getf (first (ui:ui-choices :run run)) :chosen))

(defun demo-choose ()
  (with-catalogue (run)
    (out "The window holds a CHOOSE with a :wide alternative (:when (:wide ?view)) and a :narrow")
    (out "one. What :wide means is a rule of the run, over a fact a view reports about itself:")
    (check (show "(ui-run-view-rules run)" (ui:ui-run-view-rules run)) +view-rules+ "the view rules")
    (out "No view has reported a width yet:")
    (check (getf (first (show "(ui-choices :run run)" (ui:ui-choices :run run))) :chosen)
           :narrow "the first choice")

    (out "~%A fact is not a message. Each line below is what one call caused: calls of UI-VIEW,")
    (out "commits, ops.")
    (flet ((fact (name value expected-commits label)
             (let ((caused (effect run (lambda () (ui:ui-set-view-fact run :display name value)))))
               (out "(ui-set-view-fact run :display ~(~S~) ~D)   ; ~A~%  => ~S, chosen ~S"
                    name value label caused (chosen run))
               (check (getf caused :ui-view-calls) 0 "no ui-view call for a fact")
               (check (getf caused :commits) expected-commits label))))
      (fact :height 900 0 "a fact no rule reads")
      (fact :width 400 0 "below the breakpoint: the choice stays")
      (fact :width 800 1 "across the breakpoint: one commit")
      (check (chosen run) :wide "wide at 800")
      (fact :width 1024 0 "still wide: the choice stays")
      (out "~%What was chosen, what the choice depends on (read from the rules) and the facts it")
      (out "stands on (from logic-protocol's proof):")
      (check (show "(ui-choices :run run)" (ui:ui-choices :run run))
             '((:path ("main" "layout") :view :display :chosen :wide :alternatives (:wide :narrow)
                :depends ((:view-fact :width)) :because ((:view-fact :display :width 1024))))
             "ui-choices")
      (show-text "(ui-tree-text (ui-tree :run run :root '(\"main\" \"layout\")))"
                 (ui:ui-tree-text (ui:ui-tree :run run :root '("main" "layout"))))
      (fact :width 500 1 "back across: one commit")
      (check (chosen run) :narrow "narrow at 500"))
    (check (show "(ui-view-facts run)" (ui:ui-view-facts run))
           '((:view-fact :display :height 900) (:view-fact :display :width 500)) "the view facts")
    (check (show "(ui-run-commit run)   ; the mount and the two crossings" (ui:ui-run-commit run))
           3 "commits")))

;;; 4. A run key: the search field moves and stays itself ----------------------

(defun demo-run-key ()
  (with-catalogue (run)
    (out "Both layouts hold the search field, keyed (run-key \"search\"): the narrow one in its")
    (out "toolbar, the wide one in its sidebar.")
    (let* ((before (show "(ui-run-key-path \"search\" :run run)" (search-path run)))
           (handle (show "(ui-handle run *)" (ui:ui-handle run before)))
           (commit (ui:ui-run-commit run)))
      (check before '("main" "layout" "toolbar" (:run-key "search")) "the path before")
      (check (ui:ui-facts run :run-key) `((:run-key ,handle "search")) "the run-key fact")
      (out "~%Someone types into it. The value is the view's echo; the program keeps it as its query:")
      (check (show "(ui-fire run * :change \"lamp\")   ; -> the message sent"
                   (headless:ui-fire run before :change "lamp"))
             '(:query "lamp") "the change message")
      (headless:ui-step run)
      (show-text "(ui-tree-text (ui-tree :run run :root *))"
                 (ui:ui-tree-text (ui:ui-tree :run run :root before)))

      (out "~%The view gets wider and the layout switches:")
      (headless:ui-ops run :clear t)
      (show "(ui-set-view-fact run :display :width 800)" (ui:ui-set-view-fact run :display :width 800))
      (out "(ui-ops run)   ; the field is removed and inserted, never destroyed or created")
      (let ((ops (show-ops (headless:ui-ops run))))
        (check (find-if (lambda (op) (and (member (first op) '(:create :destroy))
                                          (eql (second op) handle)))
                        ops)
               nil "no :create and no :destroy for the field")
        (check (count-if (lambda (op) (and (eq (first op) :remove) (eql (third op) handle))) ops)
               1 "removed once")
        (check (count-if (lambda (op) (and (eq (first op) :insert) (eql (third op) handle))) ops)
               1 "inserted once")
        (check (find-if (lambda (op) (and (eq (first op) :set) (eql (second op) handle))) ops)
               nil "no :set for the field: the echoed value stands"))
      (let ((after (show "(ui-run-key-path \"search\" :run run)" (search-path run))))
        (check after '("main" "layout" "sidebar" (:run-key "search")) "the path after")
        (check (show "(ui-handle run *)   ; the same handle" (ui:ui-handle run after))
               handle "the handle survives")
        (check (search "@search] = \"lamp\""
                       (show-text "(ui-tree-text (ui-tree :run run :root '(\"main\" \"layout\")))   ; and the value"
                                  (ui:ui-tree-text (ui:ui-tree :run run :root '("main" "layout")))))
               nil "the value survives" :test (lambda (found none) (declare (ignore none)) found))
        (out "~%What changed since the commit the field was typed into:")
        (out "(ui-changes-since ~D :run run)" commit)
        (let ((changes (ui:ui-changes-since commit :run run)))
          (dolist (change changes) (out "  ~S" change))
          (let ((moved (find :moved changes :key (lambda (change) (getf change :change)))))
            (check (getf moved :path) after "the :moved entry's path")
            (check (getf moved :from) before "the :moved entry's :from")
            (check (getf moved :by) '((:person "user")) "the commit is the reporting view's")))))))

;;; 5. Restoration records and a hand-off --------------------------------------

(defun demo-hand-off ()
  (with-catalogue (run)
    (let ((phone (headless:make-headless-view run :id "phone" :principal "Ada"))
          (desk (headless:make-headless-view run :id "desk" :principal "Ada")))
      (out "Ada has the catalogue open on her phone and on her desk. On the phone she scrolls to")
      (out "item 4711, picks it and puts the caret in the search field:")
      (check (show "(headless-view-fire phone '(\"main\" \"items\") :range 4700 20)"
                   (headless:headless-view-fire phone +list+ :range 4700 20))
             '(:id 1 :status :applied) "the phone's range request")
      (headless:ui-step run)
      (headless:headless-view-fire phone '("main" "items" "item-4711") :click)
      (headless:ui-step run)
      (let ((commit (ui:ui-run-commit run))
            (views *view-calls*))
        (out "~%What a view holds apart from the model is its restoration record: identifiers and")
        (out "positions per key path. The run keeps it and never reads it:")
        (show "(headless-view-note phone '(\"main\" \"items\") '(:scroll-index 4711 :selected (\"item-4711\")))"
              (headless:headless-view-note phone +list+ '(:scroll-index 4711 :selected ("item-4711"))))
        (show "(headless-view-note phone (ui-run-key-path \"search\" :run run) '(:caret 4))"
              (headless:headless-view-note phone (search-path run) '(:caret 4)))
        (out "The desk is at the top of the list, with a tooltip open:")
        (headless:headless-view-note desk +list+ '(:scroll-index 0))
        (show "(headless-view-note desk '(\"main\" \"picked\") '(:tooltip-open t))"
              (headless:headless-view-note desk '("main" "picked") '(:tooltip-open t)))
        (check (list (- (ui:ui-run-commit run) commit) (- *view-calls* views)) '(0 0)
               "a report makes no commit and no ui-view call")
        (out "Four reports: ~D commits, ~D calls of UI-VIEW."
             (- (ui:ui-run-commit run) commit) (- *view-calls* views)))

      (out "~%The layout switches (section 4). The caret's entry follows the field to its new path:")
      (ui:ui-set-view-fact run :display :width 800)
      (check (show "(ui-restoration run \"phone\")   ; after (ui-set-view-fact run :display :width 800)"
                   (ui:ui-restoration run "phone"))
             '((("main" "items") :scroll-index 4711 :selected ("item-4711"))
               (("main" "layout" "sidebar" (:run-key "search")) :caret 4))
             "the phone's record")

      (out "~%The phone loses its link and is then closed. The run gives the view up; the record")
      (out "outlives it:")
      (check (show "(headless-view-drop phone)" (headless:headless-view-drop phone)) :away "dropped")
      (check (show "(headless-view-close phone)" (headless:headless-view-close phone))
             :detached "closed")
      (check (show "(ui-views run)" (ui:ui-views run))
             '((:id "desk" :class :full :link :connected)) "the views left")
      (check (length (show "(ui-restoration run \"phone\")" (ui:ui-restoration run "phone"))) 2
             "the record of a view that is gone")
      (check (show "(headless-view-restoration desk)   ; nothing was handed to the desk yet"
                   (headless:headless-view-restoration desk))
             nil "nothing handed yet")

      (out "~%The program hands the phone's record to the desk with the command (hand-off from to),")
      (out "here on the message (:give \"phone\" \"desk\"):")
      (let ((commit (ui:ui-run-commit run))
            (merged '((("main" "items") :scroll-index 4711 :selected ("item-4711"))
                      (("main" "picked") :tooltip-open t)
                      (("main" "layout" "sidebar" (:run-key "search")) :caret 4))))
        (ui:ui-send '(:give "phone" "desk") run)
        (headless:ui-step run)
        (out "The phone's entries are laid over the desk's own: the phone wins for the list, the")
        (out "desk keeps its tooltip, the caret is added.")
        (check (show "(ui-restoration run \"desk\")" (ui:ui-restoration run "desk")) merged
               "the desk's record")
        (check (show "(ui-restoration run \"phone\")   ; the phone keeps its record"
                     (ui:ui-restoration run "phone"))
               '((("main" "items") :scroll-index 4711 :selected ("item-4711"))
                 (("main" "layout" "sidebar" (:run-key "search")) :caret 4))
               "the phone's record after the hand-off")
        (out "The backend was told (backend-view-restoration); the headless view kept what it got,")
        (out "which is where a real view scrolls to item 4711 and selects it:")
        (check (show "(headless-view-restoration desk)" (headless:headless-view-restoration desk))
               merged "what the desk view was handed")
        (check (show "(- (ui-run-commit run) commit-before)   ; a hand-off changes no tree"
                     (- (ui:ui-run-commit run) commit))
               0 "a hand-off makes no commit"))
      (out "UI-HAND-OFF is the same thing called on the run; here back to the display:")
      (check (length (show "(ui-hand-off run \"desk\" :display)" (ui:ui-hand-off run "desk" :display)))
             3 "a hand-off to the display"))))

;;; 6. The cost ----------------------------------------------------------------

(defun milliseconds (thunk)
  "Call THUNK -> the real time it took, in ms."
  (let ((start (get-internal-real-time)))
    (funcall thunk)
    (/ (- (get-internal-real-time) start) (/ internal-time-units-per-second 1000.0))))

(defun measure (class &key (mounts 5) (commits 20))
  "-> (mount-ms mount-ops commit-ms commit-ops) for a program of CLASS: the best of
MOUNTS first mounts, and the best of COMMITS commits that change one row's label."
  (let (mount-ops commit-ops)
    (list (loop repeat mounts
                minimize (let (run)
                           (unwind-protect
                                (prog1 (milliseconds
                                        (lambda ()
                                          (setf run (headless:make-headless-ui (make-instance class)))))
                                  (setf mount-ops (length (headless:ui-ops run))))
                             (when run (ui:ui-stop run)))))
          mount-ops
          (let ((run (headless:make-headless-ui (make-instance class))))
            (unwind-protect
                 (loop for round below commits
                       minimize (progn
                                  (headless:ui-ops run :clear t)
                                  (prog1 (milliseconds
                                          (lambda ()
                                            ;; Star item 5, then take the star off: one row each time.
                                            (ui:ui-send (list :star (when (evenp round) 5)) run)
                                            (headless:ui-step run)))
                                    (setf commit-ops (length (headless:ui-ops run))))))
              (ui:ui-stop run)))
          commit-ops)))

(defun demo-cost ()
  (out "The same 10000 rows as a plain STACK of all of them, against the window. A commit here")
  (out "is a message that changes one row's label: UI-UPDATE, UI-VIEW, the reconcile and the")
  (out "headless backend applying the ops. Real time, the best of 5 first mounts and of 20 commits.")
  (let ((window (measure 'catalogue))
        (full (measure 'full-catalogue)))
    (out "~%  ~28A ~14@A ~7@A ~18@A ~5@A" "" "first mount" "ops" "one row changes" "ops")
    (loop for (label row) in `(("collection, 20 of 10000" ,window) ("stack of all 10000 rows" ,full))
          do (destructuring-bind (mount mount-ops commit commit-ops) row
               (out "  ~28A ~11,2F ms ~7D ~15,3F ms ~5D" label mount mount-ops commit commit-ops)))
    (out "~%  the stack costs ~D times the window to mount and ~D times per commit"
         (round (first full) (first window)) (round (third full) (third window)))
    (check (list (second window) (fourth window)) '(54 1) "ops of the window")
    (check (list (second full) (fourth full)) (list (+ 4 (* 2 +items+)) 1) "ops of the full stack")
    (check (< (third window) (third full)) t "a commit of the window is cheaper")
    (check (< (first window) (first full)) t "a mount of the window is cheaper")))

;;; 7. What UI-ACT logs --------------------------------------------------------

(defun demo-act-log ()
  (with-catalogue (run)
    (out "UI-ACT writes one log record per call that passed its own checks, by what became of the")
    (out "action. The log lines are those records, with the caller.")
    (let ((field (search-path run))
          (commit (nth-value 1 (ui:ui-tree :run run))))
      (out "~%An agent reads the tree at commit ~D. Then someone types into the search field:" commit)
      (headless:ui-fire run field :change "lamp")
      (headless:ui-step run)
      (out "The agent writes the field against the commit it read. The change is stale; the handler")
      (out "answers USE-CURRENT, so nothing is done, and the record says so:")
      (setf *log-records* '())
      (let ((result (handler-bind ((ui:ui-stale-change
                                     (lambda (c)
                                       (out "  ~A" (report c))
                                       (invoke-restart (find-restart 'ui:use-current c)))))
                      (ui:ui-act field :change :value "desk" :run run :commit commit))))
        (check (show (format nil "(ui-act field :change :value \"desk\" :run run :commit ~D)" commit) result)
               '(:ops 0 :changed nil :closed nil) "use-current"))
      (check (length *log-records*) 1 "one record for the refused call")
      (destructuring-bind (level message fields) (first *log-records*)
        (check (list level message (getf fields :reason)) '(:warn "ui-act refused" :stale)
               "the refusal's record"))
      (check (getf (ui:ui-model run) :query) "lamp" "the typed value is kept")

      (out "~%An action that is performed:")
      (setf *log-records* '())
      (check (show "(ui-act '(\"main\" \"items\" \"item-7\") :click :run run)"
                   (ui:ui-act '("main" "items" "item-7") :click :run run))
             '(:ops 1 :changed (("main" "picked")) :closed nil) "the performed action")
      (check (length *log-records*) 1 "one record for the performed call")
      (destructuring-bind (level message fields) (first *log-records*)
        (declare (ignore fields))
        (check (list level message) '(:info "ui-act") "the action's record"))

      (out "~%A call that fails its own checks (a row outside the window) writes no record:")
      (setf *log-records* '())
      (let ((c (handler-case (progn (ui:ui-act '("main" "items" "item-4711") :click :run run) nil)
                 (ui:ui-not-actionable (c) c))))
        (out "  ~A, reason ~S; ~D log records" (type-of c) (ui:ui-error-reason c) (length *log-records*))
        (check (length *log-records*) 0 "no record for :outside-window")))))

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed.
The README line turns that into the exit status of the process."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-protocol ~A (ui-protocol/headless), logic-protocol ~A, logic-backend-datalog ~A, log-protocol ~A"
       (system-version "ui-protocol") (system-version "logic-protocol")
       (system-version "logic-backend-datalog") (system-version "log-protocol"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  ;; Rule variables (?v) are this package's symbols: print them unqualified.
  ;; A wider margin keeps a condition's report and a key path on one line.
  (let ((*package* (find-package '#:harness-demos-ui-collections))
        (*print-right-margin* 110))
    (with-printed-log ()
      (section "1. A window of 20 on 10000 items" (demo-window))
      (section "2. An agent and a row outside the window: UI-NOT-ACTIONABLE :outside-window"
               (demo-outside-window))
      (section "3. A layout chosen by a rule over a view's width" (demo-choose))
      (section "4. A run key: the search field moves and stays itself" (demo-run-key))
      (section "5. Restoration records and a hand-off from the phone to the desk" (demo-hand-off))
      (section "6. The cost: a window against a stack of every row" (demo-cost))
      (section "7. What UI-ACT logs: a refusal and an action" (demo-act-log))))
  (out "~%~D self-checks, ~D mismatch~:*~[es~;~:;es~], ~D section~:P stopped~@[: ~{~A~^; ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
