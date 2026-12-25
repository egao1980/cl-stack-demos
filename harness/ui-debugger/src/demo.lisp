;;;; ui-protocol 0.9.0 (slice UT) on the headless backend: a debugger of a
;;;; running UI. One stock list is inspected: an agent reads it through a tool
;;;; window, asks why a fact holds, and answers an error in the program's update
;;;; with one of its restarts. Then what is refused: an attach, and a restart
;;;; chosen by an agent that may only read. One process, no network, no display.
;;;;
;;;; Every value printed comes from the run; CHECK compares it with what the
;;;; brief (cl-stack docs/capabilities/ui.md, "UT contract") says. Only exports
;;;; of the systems in the .asd are used.

(in-package #:harness-demos-ui-debugger)

;;; Bookkeeping -------------------------------------------------------------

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
  (let ((*print-pretty* nil))
    (out "~A~%  => ~S" form-text value))
  value)

(defun show-lines (form-text values)
  "Print a call and the list it returned, one element per line. Returns VALUES."
  (let ((*print-pretty* nil))
    (out "~A~%~:[  => ()~;~:*~{  ~S~^~%~}~]" form-text values))
  values)

(defun show-text (form-text text)
  "Print a call and the text it returned, line by line. Returns TEXT."
  (out "~A" form-text)
  (with-input-from-string (in text)
    (loop for line = (read-line in nil)
          while line do (out "  | ~A" line)))
  text)

(defun report (condition)
  "CONDITION's report on one line: its class, then its text."
  (let ((*print-pretty* nil))
    (format nil "~A: ~A" (type-of condition) condition)))

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

;;; The program: a stock list -----------------------------------------------
;;;
;;; Import reads a delivery; while *DELIVERY-BROKEN* is true the update signals
;;; an error on it. Where the boxes are is said in full to a wide display only,
;;; by a rule over a fact that the display reports.

(defvar *delivery-broken* t "True: the delivery has no column the update can read.")

(defclass stock () ())

(defmethod print-object ((program stock) stream)
  (write-string "#<STOCK>" stream))

(defparameter +stock-rules+
  '((logic:rule (:wide ?v) :- (:view-fact ?v :width ?w) (>= ?w 600)))
  "The breakpoint, a logic-protocol rule over a fact a view reports.")

(defun boxes-text (count)
  (format nil "~D box~:[es~;~]" count (= count 1)))

(defmethod ui:ui-init ((program stock))
  (values 0 nil))

(defmethod ui:ui-update ((program stock) model message)
  (ecase message
    (:add (values (1+ model) nil))
    (:import (when *delivery-broken*
               (error "the delivery has no column \"boxes\""))
     (values (+ model 10) nil))))

(defmethod ui:ui-view ((program stock) model)
  (ui:window (list (ui:text (boxes-text model) :key "count")
                   (ui:choose (list (ui:alternative (ui:text "Hall 2, shelf 14" :key "at")
                                                    :when '(:wide ?view) :name :full)
                                    (ui:alternative (ui:text "2/14" :key "at") :name :short))
                              :key "place")
                   (ui:button "Add" :key "add" :on-click :add)
                   (ui:button "Import" :key "import" :on-click :import))
             :key "main" :title "Stock"))

(defmacro with-stock ((run &rest keys) &body body)
  "A headless run of the stock list named \"stock\", stopped at the end."
  `(let ((,run (headless:make-headless-ui (make-instance 'stock)
                                          :name "stock" :view-rules +stock-rules+ ,@keys)))
     (unwind-protect (progn ,@body)
       (when (ui:ui-run-live-p ,run)
         (ui:ui-stop ,run)))))

(defmacro with-tool ((inspection run &rest inspect-keys) &body body)
  "BODY with INSPECTION of RUN and a headless tool window on it, the run \"tool\",
stopped at the end. It does not follow the clock: a refresh is asked for."
  `(let* ((,inspection (debugger:ui-inspect ,run ,@inspect-keys))
          (window (headless:make-headless-ui (debugger:make-debugger ,inspection :follow nil)
                                             :name "tool" :agent-access :act)))
     (unwind-protect (progn ,@body)
       (when (ui:ui-run-live-p window)
         (ui:ui-stop window)))))

(defun click (run key)
  "Somebody at RUN's own display clicks the button KEY of the stock list."
  (headless:ui-fire run (list "main" key) :click)
  (headless:ui-step run))

(defun boxes (run)
  "What the stock list shows."
  (getf (ui:ui-tree :run run :root '("main" "count")) :name))

;;; The agent ---------------------------------------------------------------

(defun act (path action &rest value)
  "The agent \"claude\" acts on the tool window, and it is printed."
  (let ((ui:*ui-agent* "claude") (*print-pretty* nil))
    (out "claude: (ui-act '~S ~S~@[ :value ~S~] :run \"tool\")" path action (first value))
    (if value
        (ui:ui-act path action :value (first value) :run "tool")
        (ui:ui-act path action :run "tool"))))

(defun panel (name &rest keys)
  (list* "debugger" "panels" name keys))

(defun open-panel (name)
  (act '("debugger" "panels") :select name))

(defun tool-node (path)
  "The agent node at PATH of the tool window, or NIL when nothing is mounted there."
  (handler-case (ui:ui-tree :run "tool" :root path)
    (ui:ui-not-actionable () nil)))

(defun show-tool (path)
  "Print what the agent reads at PATH of the tool window."
  (let ((*print-pretty* nil))
    (show-text (format nil "(ui-tree-text (ui-tree :run \"tool\" :root '~S))" path)
               (ui:ui-tree-text (ui:ui-tree :run "tool" :root path)))))

(defun restart-button (stop name)
  "The key path of the button for STOP's first restart named NAME."
  (let ((restart (find name (getf stop :restarts) :key (lambda (r) (getf r :name)))))
    (list "debugger" "stop" "restarts" (format nil "r~D" (getf restart :index)))))

(defun show-stop-card (stop)
  "Print what the agent reads on the card of the pending STOP. The restarts of the
process around the run (an \"abort\" of the REPL or the script) are only counted:
they differ with the caller."
  (show-tool '("debugger" "bar" "status"))
  (show-tool '("debugger" "stop" "report"))
  (let ((buttons (getf (tool-node '("debugger" "stop" "restarts")) :children)))
    (check (length buttons) (length (getf stop :restarts)) "a button per restart")
    (check (mapcar (lambda (button) (first (last (getf button :path))))
                   (show-lines "the run's own restarts under [debugger stop restarts]"
                               (loop for button in (subseq buttons 0 3)
                                     collect (list :name (getf button :name)
                                                   :path (getf button :path)))))
           '("r0" "r1" "r2") "keyed by index")
    (check (loop for restart in (getf stop :restarts)
                 repeat 3 collect (getf restart :name))
           '(ui:retry-message ui:skip-message ui:abort-run) "their names")))

(defun stop-outcomes (inspection)
  (loop for stop in (debugger:ui-inspection-stops inspection)
        collect (list (getf stop :id) (getf stop :condition) (getf stop :outcome))))

;;; 1. An inspection changes nothing ----------------------------------------

(defun observed (run)
  "What an inspection must leave as it is."
  (list :commit (ui:ui-run-commit run) :model (ui:ui-model run)
        :views (ui:ui-views run) :facts (length (ui:ui-facts run))))

(defun demo-attach ()
  (with-stock (run)
    (click run "add")
    (let ((before (show "the target before: commit, model, views, number of facts"
                        (observed run)))
          (facts (ui:ui-facts run)))
      (headless:ui-ops run :clear t)
      (with-tool (inspection run)
        (check (show "(ui-inspection-live-p inspection)"
                     (debugger:ui-inspection-live-p inspection))
               t "attached")
        (check (eq (debugger:ui-inspection-run inspection) run) t "the target")
        (check (show "the names of (ui-inspection-windows inspection)"
                     (mapcar #'ui:ui-run-name (debugger:ui-inspection-windows inspection)))
               '("tool") "the tool window")
        (show-tool '("debugger" "bar"))
        (dolist (name '("facts" "changes" "views" "choices" "log" "stops" "tree"))
          (open-panel name))
        (act '("debugger" "bar" "refresh") :click)
        (headless:ui-step run)
        (check (show "the target after every panel was read" (observed run))
               before "nothing changed")
        (check (ui:ui-facts run) facts "the same facts")
        (check (show "(ui-ops run)" (headless:ui-ops run)) nil "no op"))
      ;; the window is closed: the target runs on
      (click run "add")
      (check (show "the target goes on without the window" (boxes run)) "2 boxes" "it runs on"))))

;;; 2. An agent reads the tool window ---------------------------------------

(defun demo-agent-reads ()
  (with-stock (run)
    (with-tool (inspection run)
      (let ((add (ui:ui-handle run '("main" "add"))))
        (show-tool (panel "tree"))
        (check (length (getf (tool-node (panel "tree" "rows")) :children))
               (length (getf (debugger:ui-inspection-snapshot inspection) :handles))
               "a row per node of the target")
        (act (panel "tree" "rows" add) :click)
        (check (mapcar #'car
                       (show-lines "the :pairs of the node at [debugger panels tree node]"
                                   (getf (tool-node (panel "tree" "node")) :pairs)))
               '("path" "handle" "role" "name" "class" "actions") "the selected node")
        (show-tool (panel "tree" "node-facts"))
        (check (and (search (format nil "(:HANDLER ~D :CLICK)" add)
                            (getf (tool-node (panel "tree" "node-facts")) :text))
                    t)
               t "the facts that name the button"))
      (open-panel "facts")
      (act (panel "facts" "relation") :change "handler")
      (show-tool (panel "facts"))
      (let ((snapshot (debugger:ui-inspection-snapshot inspection)))
        (check (show "the keys of (ui-inspection-snapshot inspection)"
                     (loop for key in snapshot by #'cddr collect key))
               '(:run :state :commit :since :stopped :tree :handles :facts :changes :complete
                 :views :view-class :mirrors :view-facts :choices :results :acts :stops)
               "the keys, in order")
        (check (getf snapshot :facts) (ui:ui-facts run) "the facts are what UI-FACTS answers")
        (check (show-lines "(getf snapshot :handles)" (getf snapshot :handles))
               (loop for (path) in (getf snapshot :handles)
                     collect (cons path (ui:ui-handle run path)))
               "a handle per node")))))

;;; 3. Why a fact holds -----------------------------------------------------

(defun demo-why ()
  (with-stock (run)
    (out "The rule: ~{~(~S~)~^ ~}" (rest (first +stock-rules+)))
    (ui:ui-set-view-fact run :display :width 800)
    (check (show "(ui-why run '(:wide :display))" (values (ui:ui-why run '(:wide :display))))
           '((:view-fact :display :width 800)) "the base fact of the proof")
    (check (show "(ui-why run '(:view-fact :display :width 800))"
                 (values (ui:ui-why run '(:view-fact :display :width 800))))
           '((:view-fact :display :width 800)) "a given fact is its own base fact")
    (check (show "(ui-why run '(:wide \"phone\"))"
                 (multiple-value-list (ui:ui-why run '(:wide "phone"))))
           '(nil nil) "no proof")
    (check (show "(ui-why run '(:wide \"phone\") :assume '((:view-fact \"phone\" :width 700)))"
                 (values (ui:ui-why run '(:wide "phone")
                                    :assume '((:view-fact "phone" :width 700)))))
           '((:view-fact "phone" :width 700)) "with a fact assumed")
    (with-tool (inspection run)
      (open-panel "facts")
      (act (panel "facts" "query") :change "(:wide ?v)")
      (act (panel "facts" "rows" "(:WIDE :DISPLAY)") :click)
      (show-tool (panel "facts"))
      (check (getf (tool-node (panel "facts" "why")) :text)
             "(:VIEW-FACT :DISPLAY :WIDTH 800)" "the window says the same"))))

;;; 4. An error in the update, and a restart --------------------------------

(defun demo-stop ()
  (setf *delivery-broken* t)
  (with-stock (run :agent-access :act)
    (click run "add")
    (let ((answers (list 'ui:skip-message 'ui:retry-message)))
      (with-tool (inspection run
                             :on-stop
                             (lambda (inspection stop)
                               (declare (ignore inspection))
                               (let ((name (pop answers)))
                                 (when (eq name 'ui:skip-message)
                                   (show-stop-card stop))
                                 (when (eq name 'ui:retry-message)
                                   (out "The delivery is mended while the run waits in the stop.")
                                   (setf *delivery-broken* nil))
                                 (act (restart-button stop name) :click))))
        (out "Import is clicked; the update signals.")
        (debugger:with-ui-debugger (inspection)
          (click run "import"))
        (check (show "the target" (list (ui:ui-run-state run) (boxes run)))
               '(:running "1 box") "the message was skipped")
        (click run "add")
        (check (show "Add still works" (boxes run)) "2 boxes" "the target goes on")
        (out "Import is clicked again.")
        (debugger:with-ui-debugger (inspection)
          (click run "import"))
        (check (show "the target" (boxes run)) "12 boxes" "the message was handled")
        (check (show "id, condition and outcome of (ui-inspection-stops inspection)"
                     (stop-outcomes inspection))
               '((1 ui:ui-update-error (:invoked ui:skip-message))
                 (2 ui:ui-update-error (:invoked ui:retry-message)))
               "the outcomes")
        (check (tool-node '("debugger" "stop")) nil "the card is gone")
        (open-panel "stops")
        (check (mapcar (lambda (row) (first (last row)))
                       (show-lines "the rows of the stops table"
                                   (getf (tool-node (panel "stops" "stops")) :rows)))
               '("(:INVOKED UI-PROTOCOL:SKIP-MESSAGE)" "(:INVOKED UI-PROTOCOL:RETRY-MESSAGE)")
               "the window keeps them")))))

;;; 5. What the run remembers: event results and the act log ----------------

(defun demo-records ()
  (let ((only-add (policy:make-policy
                   :name "only-add"
                   :rules '((permit :id "read" :action "read")
                            (permit :id "add" :action "click" :resource "main/add")))))
    (with-stock (run :agent-access only-add)
      (let ((view (headless:make-headless-view run :id "desk" :principal "Ada")))
        (out "Ada clicks Add at the view \"desk\"; a click on a node that is not there follows.")
        (headless:headless-view-fire view '("main" "add") :click)
        (ui:ui-deliver run "desk" '((:id 2 :handle 999 :event :click)))
        (headless:ui-step run)
        (let ((results (show-lines "(ui-view-results run \"desk\")"
                                   (ui:ui-view-results run "desk"))))
          (check (mapcar (lambda (result)
                           (list (getf result :id) (getf result :status) (getf result :reason)))
                         results)
                 '((1 :applied nil) (2 :refused :gone)) "both results")))
      (let ((ui:*ui-agent* "claude"))
        (out "claude clicks Add in the program itself, then Import, which the policy does not permit.")
        (ui:ui-act '("main" "add") :click :run run)
        (handler-case (ui:ui-act '("main" "import") :click :run run)
          (ui:ui-not-actionable (c) (out "  handled: ~A" (report c)))))
      (check (show-lines "(ui-act-log :run run)" (ui:ui-act-log :run run))
             '((:agent "claude" :action :click :path ("main" "add") :payload nil
                :outcome :performed :commit 3)
               (:agent "claude" :action :click :path ("main" "import") :payload nil
                :outcome :refused :reason :denied))
             "both acts")
      (with-tool (inspection run)
        (open-panel "views")
        (check (show-lines "the rows of the results table"
                           (getf (tool-node (panel "views" "results")) :rows))
               (list '(0 "desk" "1" ":APPLIED" "" "applied")
                     (list 1 "desk" "2" ":REFUSED" ":GONE"
                           (getf (ui:ui-explain run "desk" 2) :text)))
               "the results in the window")
        (open-panel "log")
        (check (show-lines "the rows of the acts table"
                           (getf (tool-node (panel "log" "acts")) :rows))
               '((0 "3" "claude" ":CLICK" "main/add" "" ":PERFORMED" "")
                 (1 "" "claude" ":CLICK" "main/import" "" ":REFUSED" ":DENIED"))
               "the acts in the window")))))

;;; 6. A failure path: an attach that is refused ----------------------------

(defun demo-attach-refused ()
  (let ((no-read (policy:make-policy
                  :name "no-read"
                  :rules '((forbid :id "private" :action "read")))))
    (with-stock (run :agent-access no-read)
      (let ((refused (handler-case (progn (debugger:ui-inspect run :agent "claude") nil)
                       (ui:ui-not-actionable (c)
                         (out "  handled: ~A" (report c))
                         c))))
        (check (typep refused 'ui:ui-not-actionable) t "the attach is refused")
        (check (show "(list (ui-error-action c) (ui-error-reason c))"
                     (list (ui:ui-error-action refused) (ui:ui-error-reason refused)))
               '(:read :denied) "the action and the reason")
        (check (show "(decision-effect (ui-error-decision c))"
                     (policy:decision-effect (ui:ui-error-decision refused)))
               :forbid "the decision"))
      (click run "add")
      (check (show "the target runs on: (ui-model run)" (ui:ui-model run)) 1 "not disturbed"))))

;;; 7. A failure path: a restart that is refused ----------------------------

(defun demo-restart-refused ()
  (setf *delivery-broken* t)
  (with-stock (run :agent-access :read)
    (with-tool (inspection run
                           :on-stop
                           (lambda (inspection stop)
                             (act (restart-button stop 'ui:skip-message) :click)
                             (check (and (search "denied:"
                                                 (show-tool '("debugger" "stop" "error")))
                                         t)
                                    t "the window says why")
                             (let ((refused
                                     (handler-case
                                         (progn (debugger:ui-choose-restart
                                                 inspection (getf stop :id) 1 :agent "claude")
                                                nil)
                                       (ui:ui-not-actionable (c)
                                         (out "(ui-choose-restart inspection ~D 1 :agent \"claude\")"
                                              (getf stop :id))
                                         (out "  handled: ~A" (report c))
                                         c))))
                               (check (and refused (list (ui:ui-error-action refused)
                                                         (ui:ui-error-reason refused)))
                                      '(:restart :denied) "the same without the window"))
                             (check (show "the pending stop"
                                          (getf (debugger:ui-inspection-pending inspection) :id))
                                    1 "it is still pending")
                             (act '("debugger" "stop" "decline") :click)))
      (let ((reached (handler-case (progn (debugger:with-ui-debugger (inspection)
                                            (click run "import"))
                                          nil)
                       (ui:ui-update-error (c)
                         (out "The caller gets the condition: ~A" (report c))
                         c))))
        (check (typep reached 'ui:ui-update-error) t "the condition is not swallowed")
        (check (show "(ui-error-ui-message c)" (ui:ui-error-ui-message reached))
               :import "the message"))
      (check (show "id, condition and outcome of (ui-inspection-stops inspection)"
                   (stop-outcomes inspection))
             '((1 ui:ui-update-error :declined)) "the stop was declined")
      ;; a late answer to a stop that is over
      (handler-case (debugger:ui-choose-restart inspection 1 1)
        (debugger:ui-stale-stop (c)
          (out "(ui-choose-restart inspection 1 1)")
          (out "  handled: ~A" (report c))
          (check (list (debugger:ui-stale-stop-id c) (debugger:ui-stale-stop-outcome c))
                 '(1 :declined) "a stale stop"))
        (:no-error (value) (check value :stale "a stale stop"))))))

;;; 8. The gallery tools ----------------------------------------------------

(defun await (run predicate)
  "Step RUN until PREDICATE is true: its target has a thread of its own."
  (loop repeat 2000
        do (headless:ui-step run)
        when (funcall predicate) return t
        do (sleep 0.005)
        finally (error "nothing after ten seconds")))

(defun run-tool-step (target step)
  "One step of a gallery tool's agent script, printed."
  (let ((window (ui:find-ui-run "tool")))
    (destructuring-bind (kind argument &rest more) step
      (ecase kind
        (:act (apply #'act argument more))
        (:target-send (out "(ui-send ~S target)" argument)
         (ui:ui-send argument target))
        (:advance (headless:ui-advance window argument))
        (:await (await window (lambda () (tool-node argument)))
         (out "mounted: ~A" (ui:ui-path-string argument)))
        (:await-absent (await window (lambda () (not (tool-node argument))))
         (out "gone: ~A" (ui:ui-path-string argument)))))))

(defun demo-gallery ()
  (check (show "(gallery-names :tools t)" (gallery:gallery-names :tools t))
         '(:debugger :restarts) "the tools")
  (check (intersection '(:debugger :restarts) (gallery:gallery-names :all t))
         nil "the other list has none of them")
  (dolist (name (gallery:gallery-names :tools t))
    (out "The tool ~S, by its agent script:" name)
    (let* ((program (gallery:gallery-program name))
           (target (gallery:gallery-tool-target program))
           (window (headless:make-headless-ui program :name "tool" :agent-access :act)))
      (unwind-protect
           (progn
             (dolist (step (gallery:gallery-agent-script name))
               (run-tool-step target step))
             (check (ui:ui-run-live-p target) t "the target is live")
             (ecase name
               (:debugger
                (show-tool (panel "facts" "why"))
                (check (and (tool-node (panel "facts" "rows" "(:COMMIT 2)")) t) t
                       "the window shows the target's commit 2"))
               (:restarts
                (check (show "id, condition and outcome of the tool's stops"
                             (stop-outcomes (debugger:debugger-inspection program)))
                       '((1 ui:ui-update-error (:invoked ui:skip-message)))
                       "the scripted condition was answered"))))
        (when (ui:ui-run-live-p window)
          (ui:ui-stop window))
        (when (ui:ui-run-live-p target)
          (ui:ui-stop target))))))

;;; Entry point -------------------------------------------------------------

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-protocol ~A (ui-protocol/headless, ui-protocol/debugger), logic-protocol ~A, policy-protocol ~A"
       (system-version "ui-protocol") (system-version "logic-protocol")
       (system-version "policy-protocol"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  ;; UI-ACT also writes log lines, with their time; section 5 reads the same
  ;; records back with UI-ACT-LOG, so the lines go nowhere here.
  (let ((log:*log-backend* (log:make-stream-log-backend :stream (make-broadcast-stream)))
        (log:*log-async* nil)
        (*package* (find-package '#:harness-demos-ui-debugger))
        (*print-right-margin* 200))
    (section "1. An inspection changes nothing in its target" (demo-attach))
    (section "2. An agent reads the tool window" (demo-agent-reads))
    (section "3. Why a fact holds" (demo-why))
    (section "4. An error in the update, and a restart chosen in the window" (demo-stop))
    (section "5. What the run remembers: event results and the act log" (demo-records))
    (section "6. A failure path: an attach that is refused" (demo-attach-refused))
    (section "7. A failure path: a restart that is refused" (demo-restart-refused))
    (section "8. The gallery tools" (demo-gallery)))
  (out "~%== Summary ==")
  (out "~D self-check~:P, ~D mismatch~:*~[es~;~:;es~]; ~D section~:P stopped~@[: ~{~A~^, ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
