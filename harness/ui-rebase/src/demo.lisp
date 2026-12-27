;;;; ui-protocol 0.5.0 (slice UR) on the headless backend: several people and
;;;; an agent work on one run. The run keeps a fact base, says who changed
;;;; what, refuses a change made against a value someone else changed
;;;; meanwhile, and explains every refusal. One process, no network, no display.
;;;;
;;;; Every value printed comes from the run; CHECK compares it with what the
;;;; brief (cl-stack docs/capabilities/ui.md, "UR contract") says.

(in-package #:harness-demos-ui-rebase)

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

;;; The program: a shared shelf form -------------------------------------------
;;;
;;; A name field anyone may overwrite and a "take" field: taking more than the
;;; stock is refused by the update itself, with UI-REFUSE. The model is a plist.

(defvar *trials* 0 "Calls of the update made as a :rebase trial (*UI-SPECULATING*).")

(defclass shelf () ())

(defmethod ui:ui-init ((program shelf))
  (list :name "" :stock 5 :take "" :who '()))

(defmethod ui:ui-update ((program shelf) model message)
  (when ui:*ui-speculating* (incf *trials*))
  (let ((m (copy-list model)))
    (when (consp message)
      (case (first message)
        (:name (setf (getf m :name) (second message)))
        (:take (let ((n (parse-integer (second message)))
                     (stock (getf m :stock)))
                 (when (> n stock)
                   (ui:ui-refuse :invalid))
                 (setf (getf m :stock) (- stock n)
                       (getf m :take) (second message))))
        (:restock (setf (getf m :stock) (second message)))))
    (setf (getf m :who) (append (getf m :who) (list ui:*ui-event-principal*)))
    m))

(defmethod ui:ui-view ((program shelf) model)
  (ui:window
   (list (ui:text (format nil "Stock: ~D" (getf model :stock)) :key "stock")
         (ui:text-input "name" :key "name" :value (getf model :name) :on-change :name)
         (ui:text-input "take" :key "take" :value (getf model :take) :on-change :take))
   :key "main" :title "Shelf"))

(defmacro with-shelf ((var &rest keys) &body body)
  "A headless run of the shelf, stopped at the end."
  `(let ((,var (headless:make-headless-ui (make-instance 'shelf) ,@keys)))
     (setf *trials* 0)
     (unwind-protect (progn ,@body)
       (ui:ui-stop ,var))))

(defun model-of (run key)
  (getf (ui:ui-model run) key))

(defun fire (view key value)
  "VIEW reports VALUE for the field KEY -> the event's result."
  (headless:headless-view-fire view (list "main" key) :change value))

(defun show-explanation (form-text why proof)
  "Print what UI-EXPLAIN returned: the result, then each key after it, then the proof."
  (let ((split (or (position :text why) (length why))))
    (out "~A" form-text)
    (out "  => ~S" (subseq why 0 split))
    (loop for (key value) on (nthcdr split why) by #'cddr
          do (out "     ~S ~S" key value))
    (out "     second value: ~S" proof)
    why))

(defun own-restarts (condition)
  "The names of the restarts for CONDITION, up to the first ABORT of the caller."
  (loop for restart in (compute-restarts condition)
        until (eq (restart-name restart) 'abort)
        collect (restart-name restart)))

(defclass printing-log (log:log-backend) ())

(defmethod log:backend-log ((b printing-log) level logger-name message &key fields layout format)
  (declare (ignore logger-name layout format))
  (out "  log ~S ~S ~S" level message fields))

(defmacro with-printed-log (() &body body)
  "BODY with every log-protocol record printed as a line (UI-ACT logs its caller)."
  `(let ((log:*log-backend* (make-instance 'printing-log))
         (log:*log-async* nil)
         (log:*log-level* :info)
         (log:*log-filters* nil))
     ,@body))

(defun same-facts-p (a b)
  "Do the lists A and B hold the same facts, in any order?"
  (and (subsetp a b :test #'equal) (subsetp b a :test #'equal)))

(defun because-p (why fact)
  "Is FACT among the :because facts of the explanation WHY?"
  (and (member fact (getf why :because) :test #'equal) t))

(defparameter +stale-by-ada+
  "stale: \"Ada\" changed :value of main/name since commit 1, which the event was made against"
  "The brief's text for a value another principal changed since the event's commit.")

;;; 1. The fact base: facts, a query, a commit ---------------------------------

(defun demo-fact-base ()
  (with-shelf (run :name "shelf")
    (let ((stock (ui:ui-handle run '("main" "stock")))
          (name (ui:ui-handle run '("main" "name")))
          (take (ui:ui-handle run '("main" "take"))))
      (out "A run keeps one logic-protocol program for its life. After the first mount:")
      (check (show "(ui-facts run :commit)" (ui:ui-facts run :commit)) '((:commit 1)) "commit fact")
      (show "(ui-facts run :mounted)   ; one per mounted node, by handle" (ui:ui-facts run :mounted))
      (check (and (member (list :mounted name) (ui:ui-facts run :mounted) :test #'equal) t) t
             "the name field is mounted")
      (check (show "(ui-handle run '(\"main\" \"name\"))" name) t "a handle" :test (lambda (a e) e (integerp a)))
      (check (show "(ui-facts run :principal)   ; the first mount is the program's"
                   (ui:ui-facts run :principal))
             '((:principal "program" :program)) "principals at the start")
      (check (show "(ui-facts run :changed)   ; a first mount is not a change" (ui:ui-facts run :changed))
             '() "no change yet")
      (out "(length (ui-facts run))   ; every relation, in logic-protocol's order~%  => ~D"
           (length (ui:ui-facts run)))
      (out "~%One query: which nodes handle a :change?")
      (check (show "(ui-query run '(:handler ?h :change))" (ui:ui-query run '(:handler ?h :change)))
             `(((?h . ,name)) ((?h . ,take))) "query" :test #'same-facts-p)
      (out "~%The program restocks (a message of the run's own). The base follows the commit's ops:")
      (ui:ui-send '(:restock 9) run)
      (headless:ui-step run)
      (check (show "(ui-facts run :commit)" (ui:ui-facts run :commit)) '((:commit 2)) "commit 2")
      (check (show "(ui-facts run :changed)   ; (:changed handle prop commit author)"
                   (ui:ui-facts run :changed))
             `((:changed ,stock :string 2 "program")) "the stock text changed")
      (out "~%:assume adds facts for one read. Would an event on a node that is not mounted be refused?")
      (check (show "(ui-query run '(:refused 1 ?rank ?reason) :assume '((:event 1 \"nobody\" 999 :click 2)))"
                   (ui:ui-query run '(:refused 1 ?rank ?reason)
                                :assume '((:event 1 "nobody" 999 :click 2))))
             '(((?rank . 10) (?reason . :gone))) "assumed event")
      (check (show "(ui-query run '(:refused ?e ?rank ?reason))   ; the base itself is as it was"
                   (ui:ui-query run '(:refused ?e ?rank ?reason)))
             '() "nothing refused in the base"))))

;;; 2. Who changed what: principals and attribution ---------------------------

(defun demo-attribution ()
  (with-shelf (run :name "shelf" :agent-access :act)
    (let* ((ada (headless:make-headless-view run :principal "Ada"))
           (bo (headless:make-headless-view run :principal '(:person "Bo")))
           (guest (ui:ui-attach-view run))
           (stock (ui:ui-handle run '("main" "stock")))
           (name (ui:ui-handle run '("main" "name")))
           (take (ui:ui-handle run '("main" "take"))))
      (out "A view says who it acts for. A view attached without a principal is a person of its own:")
      (check (show "(ui-view-principal run (headless-view-id ada))"
                   (ui:ui-view-principal run (headless:headless-view-id ada)))
             '(:person "Ada") "Ada's principal")
      (check (show "(ui-view-principal run guest)" (ui:ui-view-principal run guest))
             (list :person (format nil "view-~A" guest)) "the default principal")
      (check (show "(ui-facts run :principal)" (ui:ui-facts run :principal))
             `((:principal "Ada" :person) (:principal "Bo" :person) (:principal "program" :program)
               (:principal ,(format nil "view-~A" guest) :person))
             "principals of the views" :test #'same-facts-p)
      (out "~%Ada types a name. A value a view reports (an echo) makes no commit of its own: it is a")
      (out "change numbered as the commit being made, the current commit plus one:")
      (check (show "(headless-view-fire ada '(\"main\" \"name\") :change \"Shelf A\")" (fire ada "name" "Shelf A"))
             '(:id 1 :status :applied) "Ada's change")
      (check (show "(ui-facts run :changed)" (ui:ui-facts run :changed))
             `((:changed ,name :value 2 "Ada")) "the echo is Ada's change")
      (headless:ui-step run)
      (check (show "(ui-run-commit run)   ; the model now agrees with the field: no op, no commit"
                   (ui:ui-run-commit run))
             1 "an echo alone makes no commit")
      (out "~%Bo takes 2. The ops of that commit belong to the principals of its batch:")
      (fire bo "take" "2")
      (headless:ui-step run)
      (check (show "(ui-facts run :changed)" (ui:ui-facts run :changed))
             `((:changed ,stock :string 2 "Bo") (:changed ,name :value 2 "Ada")
               (:changed ,take :value 2 "Bo"))
             "Bo's commit" :test #'same-facts-p)
      (out "~%Then someone at the run's own display takes 1, the program restocks, and the agent")
      (out "\"scribe\" renames the shelf. Each fact is the last change of a prop:")
      (headless:ui-fire run '("main" "take") :change "1")
      (headless:ui-step run)
      (ui:ui-send '(:restock 9) run)
      (headless:ui-step run)
      (let ((ui:*ui-agent* "scribe"))
        (ui:ui-act '("main" "name") :change :value "Shelf B" :run run))
      (check (show "(ui-facts run :changed)" (ui:ui-facts run :changed))
             `((:changed ,stock :string 4 "program") (:changed ,name :value 5 "scribe")
               (:changed ,take :value 3 "user"))
             "the last changes" :test #'same-facts-p)
      (check (show "(ui-query run '(:changed ?h ?prop ?n \"user\"))   ; what did the display's user change last?"
                   (ui:ui-query run '(:changed ?h ?prop ?n "user")))
             `(((?h . ,take) (?prop . :value) (?n . 3))) "the user's last change")
      (check (show "(ui-query run '(:principal ?name :agent))" (ui:ui-query run '(:principal ?name :agent)))
             '(((?name . "scribe"))) "an agent that acted is a principal")
      (out "~%The update saw each sender in *ui-event-principal*; the shelf keeps them in its model:")
      (check (show "(getf (ui-model run) :who)" (model-of run :who))
             '((:person "Ada") (:person "Bo") (:person "user") (:program "program") (:agent "scribe"))
             "the principals the update saw")
      (check (show "*ui-event-principal*   ; outside ui-update" ui:*ui-event-principal*)
             nil "NIL outside the update"))))

;;; 3. A queued change that went stale, and why -------------------------------

(defun demo-stale-outbox ()
  (with-shelf (run :name "shelf")
    (let* ((ada (headless:make-headless-view run :principal "Ada"))
           (bo (headless:make-headless-view run :principal "Bo"))
           (phone (headless:make-headless-view run :id "ada-phone" :principal "Ada"))
           (name (ui:ui-handle run '("main" "name"))))
      (out "Bo's link drops, and so does Ada's phone. Each types a name; the events wait in the outboxes:")
      (headless:headless-view-drop bo)
      (headless:headless-view-drop phone)
      (check (show "bo:        (headless-view-fire bo '(\"main\" \"name\") :change \"Bo's shelf\")"
                   (fire bo "name" "Bo's shelf"))
             '(:id 1 :status :queued) "Bo's event is queued")
      (check (show "ada-phone: (headless-view-fire phone '(\"main\" \"name\") :change \"Ada's shelf (phone)\")"
                   (fire phone "name" "Ada's shelf (phone)"))
             '(:id 1 :status :queued) "the phone's event is queued")
      (show "(headless-view-outbox bo)   ; made against commit 1" (headless:headless-view-outbox bo))
      (out "~%Meanwhile Ada, connected on her laptop, names the shelf:")
      (check (show "(headless-view-fire ada '(\"main\" \"name\") :change \"Ada's shelf\")"
                   (fire ada "name" "Ada's shelf"))
             '(:id 1 :status :applied) "a connected view is :last-wins")
      (headless:ui-step run)
      (check (show "(ui-facts run :changed)" (ui:ui-facts run :changed))
             `((:changed ,name :value 2 "Ada")) "Ada's change")
      (out "~%Bo comes back. The outbox is sent as queued, and a queued event is :if-unchanged:")
      (check (show "(headless-view-return bo)" (headless:headless-view-return bo))
             '((:id 1 :status :refused :reason :stale)) "Bo's event is stale")
      (multiple-value-bind (why proof) (ui:ui-explain run (headless:headless-view-id bo) 1)
        (show-explanation "(ui-explain run (headless-view-id bo) 1)" why proof)
        (check (subseq why 0 6) '(:id 1 :status :refused :reason :stale) "the result comes first")
        (check (getf why :text) +stale-by-ada+ "the text")
        (check (because-p why `(:changed ,name :value 2 "Ada")) t "because: Ada's change")
        (check (because-p why '(:author 1 "Bo")) t "because: the author")
        (check (because-p why '(:queued 1)) t "because: it was queued")
        (check (getf why :current) "Ada's shelf" "the value now")
        (check (null proof) nil "a refusal has a proof"))
      (check (model-of run :name) "Ada's shelf" "the refused event changed nothing")
      (out "~%Ada's phone comes back with a change made against the same commit. The value changed")
      (out "since, but Ada changed it: a sender's own changes never make its events stale.")
      (check (show "(headless-view-return phone)" (headless:headless-view-return phone))
             '((:id 1 :status :applied)) "the same person from another device")
      (multiple-value-bind (why proof) (ui:ui-explain run "ada-phone" 1)
        (show-explanation "(ui-explain run \"ada-phone\" 1)" why proof)
        (check (list why proof) '((:id 1 :status :applied :text "applied") nil) "an applied event"))
      (headless:ui-step run)
      (check (show "(getf (ui-model run) :name)" (model-of run :name))
             "Ada's shelf (phone)" "the phone's value")
      (out "~%Bo is connected again, and a connected view is :last-wins:")
      (check (show "(headless-view-fire bo '(\"main\" \"name\") :change \"Bo's shelf\")"
                   (fire bo "name" "Bo's shelf"))
             '(:id 2 :status :applied) "Bo, connected")
      (headless:ui-step run)
      (check (show "(ui-facts run :changed)" (ui:ui-facts run :changed))
             `((:changed ,name :value 2 "Bo")) "the last change replaces the one before"))))

;;; 4. :saw decides exactly ----------------------------------------------------

(defun demo-saw ()
  (with-shelf (run :name "shelf")
    (let* ((a (ui:ui-attach-view run :id "ada-tab" :principal "Ada"))
           (b (ui:ui-attach-view run :id "bo-tab" :principal "Bo"))
           (name (ui:ui-handle run '("main" "name"))))
      (flet ((send (view id value &rest keys)
               (let ((event (list* :id id :handle name :event :change :payload (list value) keys)))
                 (first (show (format nil "(ui-deliver run ~S '(~S))" view event)
                              (ui:ui-deliver run view (list event)))))))
        (out "The headless view sends no :saw, so these two views send their events with UI-DELIVER,")
        (out "as a real display will. Bo, connected, names the shelf (a change numbered 2):")
        (check (send b 1 "Bo" :commit 1) '(:id 1 :status :applied) "Bo's change")
        (headless:ui-step run)
        (out "~%Ada's queued event was made against commit 1. By commit numbers it is stale:")
        (check (send a 1 "Ada" :commit 1 :queued t) '(:id 1 :status :refused :reason :stale)
               "stale by commit")
        (out "  ~A" (getf (ui:ui-explain run a 1) :text))
        (out "~%The same change, saying which value she saw. She did see Bo's: :saw decides alone.")
        (check (send a 2 "Ada" :commit 1 :queued t :saw "Bo") '(:id 2 :status :applied)
               "the value she saw is the current one")
        (headless:ui-step run)
        (ui:ui-send '(:restock 9) run)
        (headless:ui-step run)
        (out "~%The program restocks: the run is at commit ~D. An event of Bo's made against commit 2"
             (ui:ui-run-commit run))
        (out "is not stale by commit numbers. Asked of the fact base, without sending anything:")
        (let ((event `((:event 9 "bo-tab" ,name :change 2) (:author 9 "Bo") (:queued 9) (:target 9 :value))))
          (out "  assume ~S" event)
          (check (show "(ui-query run '(:refused 9 ?rank ?reason) :assume assume)"
                       (ui:ui-query run '(:refused 9 ?rank ?reason) :assume event))
                 '() "not stale by commit")
          (check (show "(ui-query run '(:refused 9 ?rank ?reason) :assume (append assume '((:saw 9) (:saw-differs 9))))"
                       (ui:ui-query run '(:refused 9 ?rank ?reason)
                                    :assume (append event '((:saw 9) (:saw-differs 9)))))
                 '(((?rank . 25) (?reason . :stale))) "stale by the value seen"))
        (out "~%Sent with the value Bo saw, which Ada has replaced since:")
        (check (send b 2 "Bob" :commit 2 :queued t :saw "Bo") '(:id 2 :status :refused :reason :stale)
               "the value he saw is gone")
        (multiple-value-bind (why proof) (ui:ui-explain run b 2)
          (show-explanation "(ui-explain run \"bo-tab\" 2)" why proof)
          (check (getf why :text) "stale: :value of main/name is no longer the value the sender saw"
                 "the text for :saw")
          (check (because-p why '(:saw-differs 2)) t "because: the value differs")
          (check (getf why :current) "Ada" "the value now"))
        (out "~%And with the value that is there now:")
        (check (send b 3 "Bob" :commit 2 :queued t :saw "Ada") '(:id 3 :status :applied)
               "he saw the current value")
        (headless:ui-step run)
        (check (show "(getf (ui-model run) :name)" (model-of run :name)) "Bob" "the name at the end")))))

;;; 5. A :rebase stale rule: the update decides -------------------------------

(defun demo-rebase ()
  (with-shelf (run :name "shelf" :stale-rules '((:rebase :key-path ("main" "take"))))
    (let ((ada (headless:make-headless-view run :principal "Ada"))
          (bo (headless:make-headless-view run :principal "Bo")))
      (out "Stale rules are declared on the run, as data, and matched as offline rules are:")
      (check (show "(ui-run-stale-rules run)" (ui:ui-run-stale-rules run))
             '((:rebase :key-path ("main" "take"))) "the declaration")
      (out "~%The stock is ~D. Bo goes away and queues two takes, 4 and then 2:" (model-of run :stock))
      (headless:headless-view-drop bo)
      (check (show "(headless-view-fire bo '(\"main\" \"take\") :change \"4\")" (fire bo "take" "4"))
             '(:id 1 :status :queued) "queued 1")
      (check (show "(headless-view-fire bo '(\"main\" \"take\") :change \"2\")" (fire bo "take" "2"))
             '(:id 2 :status :queued) "queued 2")
      (out "~%Ada, connected, takes 3. :rebase asks the program about every event it governs: the")
      (out "update is tried on a scratch model with *ui-speculating* true, and its result is dropped:")
      (check (show "(headless-view-fire ada '(\"main\" \"take\") :change \"3\")" (fire ada "take" "3"))
             '(:id 1 :status :applied) "Ada's take")
      (check (show "trial calls of the update so far" *trials*) 1 "one trial")
      (check (show "(getf (ui-model run) :stock)   ; before the batch" (model-of run :stock))
             5 "a trial leaves the model alone")
      (headless:ui-step run)
      (check (show "(getf (ui-model run) :stock)   ; after the batch ran it for real" (model-of run :stock))
             2 "the batch took 3")
      (out "~%Bo comes back. 4 is more than the 2 left, so the update calls (ui-refuse :invalid);")
      (out "the take of 2 is tried against the model the first one leaves, and applied:")
      (check (show "(headless-view-return bo)" (headless:headless-view-return bo))
             '((:id 1 :status :refused :reason :invalid) (:id 2 :status :applied))
             "one refused by the update, one applied after rebase")
      (multiple-value-bind (why proof) (ui:ui-explain run (headless:headless-view-id bo) 1)
        (show-explanation "(ui-explain run (headless-view-id bo) 1)" why proof)
        (check (getf why :text) "invalid: the update refused the message" "the update's text")
        (check (because-p why '(:rejected 1 :invalid)) t "because: the update rejected it")
        (check (getf why :current) "3" "the value now is Ada's"))
      (multiple-value-bind (why proof) (ui:ui-explain run (headless:headless-view-id bo) 2)
        (show-explanation "(ui-explain run (headless-view-id bo) 2)" why proof)
        (check (list why proof) '((:id 2 :status :applied :text "applied") nil) "the applied take"))
      (check (show "trial calls of the update so far" *trials*) 3 "each of Bo's events was tried")
      (headless:ui-step run)
      (check (show "(getf (ui-model run) :stock)" (model-of run :stock)) 0 "3 and 2 were taken")
      (check (show "(getf (ui-model run) :who)   ; the refused take never reached the model"
                   (model-of run :who))
             '((:person "Ada") (:person "Bo")) "two real updates"))))

;;; 6. What changed since the agent read --------------------------------------

(defun show-changes (form-text values)
  "Print the three values of UI-CHANGES-SINCE, one change per line. Returns VALUES."
  (destructuring-bind (changes current complete-p) values
    (out "~A" form-text)
    (if changes
        (dolist (change changes) (out "  ~S" change))
        (out "  NIL"))
    (out "  current commit ~S, complete-p ~S" current complete-p))
  values)

(defun demo-changes-since ()
  (with-shelf (run :name "shelf")
    (let* ((ada (headless:make-headless-view run :principal "Ada"))
           (bo (headless:make-headless-view run :principal "Bo"))
           (a (headless:headless-view-id ada))
           (b (headless:headless-view-id bo))
           (read (nth-value 1 (ui:ui-tree :run run)))
           (echo-name `(:commit 2 :change :echo :path ("main" "name") :prop :value
                        :by ((:person "Ada")) :views (,a))))
      (out "An agent reads the tree; the second value of UI-TREE is the commit it shows:")
      (check (show "(nth-value 1 (ui-tree :run run))" read) 1 "the commit read")
      (check (show-changes "(ui-changes-since 1 :run run)   ; -> changes, current, complete-p"
                           (multiple-value-list (ui:ui-changes-since read :run run)))
             '(nil 1 t) "nothing yet")
      (out "~%Ada types a name. A reported value shows at once, under the number of the commit being made:")
      (fire ada "name" "Ada's shelf")
      (check (show-changes "(ui-changes-since 1 :run run)"
                           (multiple-value-list (ui:ui-changes-since read :run run)))
             (list (list echo-name) 1 t) "the echo, before any commit")
      (headless:ui-step run)
      (fire bo "take" "3")
      (headless:ui-step run)
      (out "~%Bo takes 3. What the agent missed, by whom and through which views; in a commit the")
      (out "reported values come first, then its ops:")
      (check (show-changes "(ui-changes-since 1 :run run)"
                           (multiple-value-list (ui:ui-changes-since read :run run)))
             (list (list echo-name
                         `(:commit 2 :change :echo :path ("main" "take") :prop :value
                           :by ((:person "Bo")) :views (,b))
                         `(:commit 2 :change :set :path ("main" "stock") :prop :string
                           :by ((:person "Bo")) :views (,b)))
                   2 t)
             "the changes since commit 1")
      (check (show-changes "(ui-changes-since 2 :run run)   ; an agent that is current"
                           (multiple-value-list (ui:ui-changes-since 2 :run run)))
             '(nil 2 t) "nothing since commit 2"))))

;;; 7. A failure path: UI-STALE-CHANGE and its restarts -----------------------

(defun act-with-restart (run key value commit restart)
  "UI-ACT on a field with the commit the agent read, answering UI-STALE-CHANGE with RESTART."
  (handler-bind ((ui:ui-stale-change
                   (lambda (c) (invoke-restart (find-restart restart c)))))
    (ui:ui-act (list "main" key) :change :value value :run run :commit commit)))

(defun refusal (thunk)
  "Call THUNK -> the UI-NOT-ACTIONABLE it signals (unwinding), or NIL."
  (handler-case (progn (funcall thunk) nil)
    (ui:ui-not-actionable (c) c)))

(defun demo-stale-change ()
  (with-shelf (run :name "shelf" :agent-access :act)
    (let* ((ada (headless:make-headless-view run :principal "Ada"))
           (bo (headless:make-headless-view run :principal "Bo"))
           (name (ui:ui-handle run '("main" "name")))
           (ui:*ui-agent* "scribe")
           (read (nth-value 1 (ui:ui-tree :run run))))
      (fire ada "name" "Ada's shelf")
      (headless:ui-step run)
      (fire bo "take" "3")
      (headless:ui-step run)
      (out "The agent \"scribe\" read the form at commit ~D. Since then Ada named the shelf and Bo" read)
      (out "took 3 (the run is at commit ~D). The agent writes the name, saying which commit it read:"
           (ui:ui-run-commit run))
      (let ((c (refusal (lambda ()
                          (ui:ui-act '("main" "name") :change :value "Scribe's shelf"
                                     :run run :commit read)))))
        (out "(ui-act '(\"main\" \"name\") :change :value \"Scribe's shelf\" :run run :commit 1)")
        (out "  ~A: ~A" (type-of c) c)
        (check (type-of c) 'ui:ui-stale-change "the condition")
        (check (show "(ui-stale-change-text c)" (ui:ui-stale-change-text c)) +stale-by-ada+ "its text")
        (check (show "(ui-stale-change-current c)" (ui:ui-stale-change-current c))
               "Ada's shelf" "the value now")
        (check (show "(ui-stale-change-commit c)" (ui:ui-stale-change-commit c)) read "the commit named")
        (check (show "(ui-error-reason c)   ; it is a UI-NOT-ACTIONABLE" (ui:ui-error-reason c))
               :stale "the reason"))
      (check (model-of run :name) "Ada's shelf" "unhandled, nothing was written")
      (out "~%A handler sees the restarts and takes USE-CURRENT: nothing is done.")
      (let* ((names '())
             (values (multiple-value-list
                      (handler-bind ((ui:ui-stale-change
                                       (lambda (c)
                                         (setf names (own-restarts c))
                                         (invoke-restart (find-restart 'ui:use-current c)))))
                        (ui:ui-act '("main" "name") :change :value "Scribe's shelf"
                                   :run run :commit read)))))
        (out "  restarts: ~{~A~^, ~}" names)
        (check (subsetp '(ui:use-current ui:rebase ui:force ui:skip-action use-value) names) t
               "the restarts of UI-STALE-CHANGE")
        (check (show "USE-CURRENT => (values result commit)" values)
               '((:ops 0 :changed nil :closed nil) 2) "use-current")
        (check (show "(getf (ui-model run) :name)" (model-of run :name)) "Ada's shelf" "the name is kept"))
      (out "~%REBASE: the update is asked. The shelf accepts any name, so the action is performed:")
      (check (show "REBASE on the name => (values result commit)"
                   (multiple-value-list (act-with-restart run "name" "Scribe's shelf" read 'ui:rebase)))
             '((:ops 0 :changed nil :closed nil) 2) "rebase, accepted")
      (check (show "(getf (ui-model run) :name)" (model-of run :name)) "Scribe's shelf" "the agent's name")
      (check (and (member `(:changed ,name :value 3 "scribe") (show "(ui-facts run :changed)" (ui:ui-facts run :changed))
                          :test #'equal)
                  t)
             t "the change is the agent's")
      (out "~%REBASE on the take field, also changed since commit 1: taking 4 of the 2 left is")
      (out "refused by the update, and the caller gets the update's reason:")
      (let ((c (refusal (lambda () (act-with-restart run "take" "4" read 'ui:rebase)))))
        (out "  ~A: ~A" (type-of c) c)
        (check (type-of c) 'ui:ui-not-actionable "not a stale change any more")
        (check (show "(ui-error-reason c)" (ui:ui-error-reason c)) :invalid "the update's reason"))
      (check (show "(getf (ui-model run) :stock)" (model-of run :stock)) 2 "nothing was taken")
      (out "~%FORCE performs the action as :last-wins. This run's access level, :act, permits it:")
      (check (show "FORCE, take 1 => (values result commit)"
                   (multiple-value-list (act-with-restart run "take" "1" read 'ui:force)))
             '((:ops 1 :changed (("main" "stock")) :closed nil) 3) "force under :act")
      (check (show "(getf (ui-model run) :stock)" (model-of run :stock)) 1 "one was taken"))))

(defun demo-force-denied ()
  (with-shelf (run :name "shelf"
                   :agent-access (policy:make-policy
                                  :name "typing-only"
                                  :rules '((permit :id "read-all" :action "read")
                                           (permit :id "typing" :action "change"))))
    (let ((ada (headless:make-headless-view run :principal "Ada"))
          (ui:*ui-agent* "scribe"))
      (fire ada "name" "Ada's shelf")
      (headless:ui-step run)
      (out "~%On a run whose policy permits \"read\" and \"change\" and says nothing of \"force\":")
      (let ((c (refusal (lambda () (act-with-restart run "name" "Forced" 1 'ui:force)))))
        (out "  ~A: ~A" (type-of c) c)
        (check (and c (ui:ui-error-reason c)) :denied "force needs the policy"))
      (check (show "(getf (ui-model run) :name)" (model-of run :name)) "Ada's shelf" "not forced"))))

;;; 8. A given-up view id: UI-UNKNOWN-VIEW and USE-VALUE ----------------------

(defun demo-given-up-id ()
  (with-shelf (run :name "shelf")
    (out "Bo's tab is attached as \"tab-7\" and then given up on:")
    (check (show "(ui-attach-view run :id \"tab-7\" :principal \"Bo\")"
                 (ui:ui-attach-view run :id "tab-7" :principal "Bo"))
           "tab-7" "attached")
    (ui:ui-detach-view run "tab-7")
    (check (show "(ui-view-link run \"tab-7\")   ; after ui-detach-view" (ui:ui-view-link run "tab-7"))
           :detached "given up")
    (out "~%An id is never used again in a run: its remembered results would be lost. Attaching")
    (out "it again signals a condition; a handler supplies another id:")
    (let ((id (handler-bind ((ui:ui-unknown-view
                               (lambda (c)
                                 (out "  ~A: ~A" (type-of c) c)
                                 (out "  (ui-error-view c) => ~S; restarts: ~{~A~^, ~}"
                                      (ui:ui-error-view c) (own-restarts c))
                                 (use-value "tab-8" c))))
                (ui:ui-attach-view run :id "tab-7" :principal "Bo"))))
      (check (show "(ui-attach-view run :id \"tab-7\" :principal \"Bo\") with USE-VALUE \"tab-8\"" id)
             "tab-8" "use-value"))
    (check (show "(ui-views run)" (ui:ui-views run))
           '((:id "tab-8" :class :full :link :connected)) "the new view")
    (check (show "(ui-view-principal run \"tab-8\")" (ui:ui-view-principal run "tab-8"))
           '(:person "Bo") "its principal")
    (check (ui:ui-view-link run "tab-7") :detached "the old id stays given up")
    (out "Unhandled, it is an error the caller sees:")
    (let ((c (handler-case (progn (ui:ui-attach-view run :id "tab-7") nil)
               (ui:ui-unknown-view (c) c))))
      (check (and c (ui:ui-error-view c)) "tab-7" "unhandled")
      (out "  ~A" c))))

;;; Entry point ----------------------------------------------------------------

(defclass shared-note () ())

(defmethod ui:ui-init ((program shared-note))
  (list :text "draft" :locked nil))

(defmethod ui:ui-update ((program shared-note) model message)
  (destructuring-bind (key value) message
    (list* key value model)))

(defmethod ui:ui-view ((program shared-note) model)
  (ui:window (list (ui:textarea "text" :key "text" :value (getf model :text) :on-change :text
                                       :read-only (getf model :locked)))
             :key "main" :title "Note"))

(defun note-in (view)
  "The text of the note as VIEW shows it."
  (let ((window (first (headless:headless-view-snapshot view))))
    (cdr (assoc :value (third (first (fourth window)))))))

(defun demo-read-only ()
  (let* ((run (headless:make-headless-ui (make-instance 'shared-note) :name "note"))
         (ada (headless:make-headless-view run :id "ada" :principal "Ada"))
         (bo (headless:make-headless-view run :id "bo" :principal "Bo"))
         (field (ui:ui-handle run '("main" "text")))
         (editable (ui:ui-run-commit run)))
    (flet ((program-sets (key value)
             (ui:ui-send (list key value) run)
             (headless:ui-step run))
           (send (id commit text)
             (prog1 (first (ui:ui-deliver run "bo" (list (list :id id :commit commit :handle field
                                                               :event :change :payload (list text)))))
               (headless:ui-step run))))
      (unwind-protect
           (progn
             (out "The program locks the note, then writes to it. Both views show it:")
             (program-sets :locked t)
             (program-sets :text "final")
             (check (show "(list ada bo)" (list (note-in ada) (note-in bo))) '("final" "final")
                    "the program's change reaches each view")
             (out "Bo types into it all the same, as a page that is wrong or hostile would:")
             (check (show "(ui-deliver run \"bo\" …)   ; made at the commit he sees"
                          (send 1 (ui:ui-run-commit run) "mine"))
                    '(:id 1 :status :refused :reason :read-only) "a person's change is refused")
             (let ((why (ui:ui-explain run "bo" 1)))
               (check (show "(getf why :text)" (getf why :text))
                      "read-only: main/text is read-only: the program changes it, a person does not"
                      "the text")
               (check (show "(getf why :current)   ; what his view puts back" (getf why :current))
                      "final" "the current value"))
             (out "The run's own display is asked the same:")
             (check (show "(ui-dispatch run field :change \"mine\")"
                          (ui:ui-dispatch run field :change "mine"))
                    nil "the display's change is dropped")
             (out "A letter typed before the lock reached his screen is kept:")
             (check (show (format nil "(ui-deliver run \"bo\" …)   ; made at commit ~D" editable)
                          (send 2 editable "draft!"))
                    '(:id 2 :status :applied) "typed before the mark")
             (check (show "(getf (ui-model run) :text)" (model-of run :text)) "draft!" "kept")
             (out "The rule is data, over a fact of the run:")
             (check (show "(ui-facts run :read-only)" (ui:ui-facts run :read-only))
                    (list (list :read-only field)) "the standing fact"))
        (ui:ui-stop run)))))

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed.
The README line turns that into the exit status of the process."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-protocol ~A (ui-protocol/headless), logic-protocol ~A, logic-backend-datalog ~A, policy-protocol ~A"
       (system-version "ui-protocol") (system-version "logic-protocol")
       (system-version "logic-backend-datalog") (system-version "policy-protocol"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  ;; Query variables (?h) are this package's symbols: print them unqualified.
  (let ((*package* (find-package '#:harness-demos-ui-rebase)))
    (with-printed-log ()
      (section "1. The fact base: facts, a query, a commit" (demo-fact-base))
      (section "2. Who changed what: principals and attribution" (demo-attribution))
      (section "3. A queued change that went stale, and why" (demo-stale-outbox))
      (section "4. :saw decides exactly" (demo-saw))
      (section "5. A :rebase stale rule: the update decides" (demo-rebase))
      (section "6. What changed since an agent read" (demo-changes-since))
      (section "7. A failure path: UI-STALE-CHANGE and its restarts"
        (demo-stale-change)
        (demo-force-denied))
      (section "8. A given-up view id: UI-UNKNOWN-VIEW and USE-VALUE" (demo-given-up-id))
      (section "9. A read-only field: the program changes it, a person does not" (demo-read-only))))
  (out "~%~D self-checks, ~D mismatch~:*~[es~;~:;es~], ~D section~:P stopped~@[: ~{~A~^; ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
