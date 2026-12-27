;;;; ui-wire 0.1.0 (slice UW, wire version 1.0) on the headless backend: a run
;;;; and a view that share only a channel of JSON texts. The view is ui-wire's
;;;; reference view, or a peer that is only lines of JSON. One process, no
;;;; network, no display.
;;;;
;;;; Every value and every JSON text printed comes from the run or the view; CHECK
;;;; compares it with what the brief (cl-stack docs/capabilities/ui.md, "UW
;;;; contract") says. Only exports of ui-wire, ui-wire/conformance, ui-protocol
;;;; and ui-protocol/headless are used.

(in-package #:harness-demos-ui-wire)

;;; Bookkeeping -------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (format t "~?~%" control args)
  (finish-output))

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

(defun show-tree (tree)
  "Print TREE, ((class key props children) ...), one node per line."
  (labels ((walk (node depth)
             (destructuring-bind (type key props children) node
               (flet ((prop (name) (cdr (assoc name props))))
                 (out "    ~V@T~(~A~) ~S~@[ ~S~]" (* 2 depth) (symbol-name type) key
                      (or (prop :string) (prop :label) (prop :title) (prop :value))))
               (dolist (child children) (walk child (1+ depth))))))
    (dolist (root tree) (walk root 0))))

(defun own-restarts (condition)
  "The names of the restarts ui-wire offers for CONDITION: the innermost two. What
follows belongs to the caller's top level."
  (loop repeat 2
        for restart in (compute-restarts condition)
        collect (restart-name restart)))

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

;;; The wire made visible -----------------------------------------------------

(defclass tap (wire:wire-channel)
  ((inner :initarg :inner :reader tap-inner)
   (texts :initform '() :accessor tap-texts
          :documentation "(WHO TEXT), newest first: what passed since SHOW-WIRE.")
   (losing :initform nil :accessor tap-losing
           :documentation "True: the next frame is lost on the way to the view.")
   (cut :initform nil :accessor tap-cut
        :documentation "True: what the view sends does not arrive any more."))
  (:documentation "The view's end of a channel that keeps what passes. A channel is a
subclass of WIRE-CHANNEL with four methods; this one stands before another."))

(defmethod wire:channel-send ((channel tap) text)
  (unless (tap-cut channel)
    (wire:channel-send (tap-inner channel) text))
  (push (list (if (tap-cut channel) "LOST" "view") text) (tap-texts channel)))

(defmethod wire:channel-receive ((channel tap) &key (timeout 0))
  (let ((text (wire:channel-receive (tap-inner channel) :timeout timeout)))
    (cond ((not (stringp text)) text)
          ((and (tap-losing channel)
                (eq (getf (wire:decode-message text) :type) :frame))
           (setf (tap-losing channel) nil)
           (push (list "LOST" text) (tap-texts channel))
           (wire:channel-receive channel :timeout timeout))
          (t (push (list "run " text) (tap-texts channel))
             text))))

(defmethod wire:channel-close ((channel tap))
  (wire:channel-close (tap-inner channel)))

(defmethod wire:channel-open-p ((channel tap))
  (wire:channel-open-p (tap-inner channel)))

(defun shortened (text)
  "TEXT, or its two ends when it is long."
  (let ((length (length text)))
    (if (<= length 420)
        text
        (format nil "~A ...~%          (~D characters)~%          ... ~A"
                (subseq text 0 200) length (subseq text (- length 330))))))

(defun masked (text)
  "TEXT, a message, without the code and the credential it carries. Both are real for as
long as the demo runs, and what it prints is kept."
  (let ((message (ignore-errors (wire:decode-message text))))
    (loop for (key label) in '((:pairing "<the code>") (:credential "<the credential>")
                               (:token "<the credential>"))
          for secret = (getf message key)
          for start = (and (stringp secret) (plusp (length secret)) (search secret text))
          when start
            do (setf text (concatenate 'string (subseq text 0 start) label
                                       (subseq text (+ start (length secret))))))
    text))

(defun show-wire (tap &key who)
  "Print the texts that passed TAP since the last call, of WHO when given, each MASKED.
Returns them all as they were, (WHO TEXT)."
  (let ((texts (reverse (tap-texts tap))))
    (setf (tap-texts tap) '())
    (loop for (from text) in texts
          when (or (null who) (string= who from))
            do (out "  ~A: ~A" from (shortened (masked text))))
    texts))

(defun messages (texts who &optional type)
  "The messages of WHO among TEXTS, decoded; of TYPE when given."
  (loop for (from text) in texts
        for message = (and (string= from who) (wire:decode-message text))
        when (and message (or (null type) (eq (getf message :type) type)))
          collect message))

;;; The program: a tea order --------------------------------------------------

;;; The model is a plist: :NAME, whom the order is for, :CUPS and :RINGS, how often the
;;; bell was rung.

(defclass tea-order () ())

(defmethod ui:ui-init ((program tea-order))
  (values (list :name "" :cups 0 :rings 0) nil))

(defmethod ui:ui-update ((program tea-order) model message)
  (let ((model (copy-list model)))
    (ecase (first message)
      (:named (setf (getf model :name) (second message)))
      (:add (incf (getf model :cups)))
      (:ring (incf (getf model :rings)))
      (:clear (setf (getf model :cups) 0)))
    (values model nil)))

(defmethod ui:ui-view ((program tea-order) model)
  (ui:window
   (list (ui:text-input "For" :key "name" :value (getf model :name) :on-change '(:named))
         (ui:button "Add a cup" :key "add" :on-click '(:add))
         (ui:text (format nil "~D cup~:P" (getf model :cups)) :key "cups")
         (ui:button "Ring the bell" :key "bell" :on-click '(:ring))
         (ui:button "Clear" :key "clear" :on-click '(:clear)))
   :key "order" :title "Tea order"))

(defparameter *offline-rules*
  '((:drop :event :click :key-path ("order" "bell"))
    (:block :event :click :key-path ("order" "clear")))
  "What a view does with an event while it is away; without a rule it is queued.")

(defmacro with-order ((run endpoint &key run-options endpoint-options) &body body)
  "A headless run of the tea order behind an endpoint, stopped at the end."
  `(let* ((,run (headless:make-headless-ui (make-instance 'tea-order) :name "tea"
                                           :offline-rules *offline-rules* ,@run-options))
          (,endpoint (wire:make-wire-endpoint ,run :run-id "tea-1" ,@endpoint-options)))
     (unwind-protect (progn ,@body)
       (ui:ui-stop ,run))))

(defun model-of (run key) (getf (ui:ui-model run) key))

(defun ada ()
  "A view whose text field shows what is typed at once, before the run has answered."
  (wire:make-wire-view :principal "Ada" :reports '((:change . :value))))

(defun open-channel (endpoint view)
  "VIEW says hello on a new channel. -> the run's connection and the view's tap."
  (multiple-value-bind (run-end view-end) (wire:make-memory-channel-pair)
    (let ((connection (wire:wire-accept endpoint run-end))
          (tap (make-instance 'tap :inner view-end)))
      (wire:wire-view-connect view tap)
      (values connection tap))))

(defun run-turn (run connection)
  "The run's side only: read, let the program work, write."
  (wire:wire-pump connection)
  (headless:ui-step run)
  (wire:wire-pump connection))

(defun settle (run connection view)
  "Both sides, until neither has anything left to say."
  (loop repeat 6
        do (run-turn run connection)
           (wire:wire-view-pump view))
  (run-turn run connection))

(defun join (run endpoint view)
  "OPEN-CHANNEL, settled."
  (multiple-value-bind (connection tap) (open-channel endpoint view)
    (settle run connection view)
    (values connection tap)))

(defun same-tree-p (run view)
  (equal (wire:wire-view-tree view) (headless:ui-snapshot run)))

;;; 1. Hello, welcome, the tree ------------------------------------------------

(defun demo-hello ()
  (out "The program is a tea order. The run and the view share a memory channel and")
  (out "nothing else; these are the texts on it, long ones cut in the middle.")
  (with-order (run endpoint)
    (let ((view (ada)))
      (multiple-value-bind (connection tap) (join run endpoint view)
        (let ((texts (show-wire tap)))
          (check (mapcar (lambda (m) (getf m :type)) (messages texts "run "))
                 '(:welcome :frame) "the run's messages")
          (check (mapcar (lambda (m) (getf m :type)) (messages texts "view"))
                 '(:hello :ack) "the view's messages"))
        (out "~%The view built this from the frame:")
        (show-tree (wire:wire-view-tree view))
        (check (same-tree-p run view) t "the view's tree is the run's")
        (check (show "(list (wire-view-link view) (wire-view-version view) (wire-view-commit view))"
                     (list (wire:wire-view-link view) (wire:wire-view-version view)
                           (wire:wire-view-commit view)))
               '(:connected (1 0) 1) "link, version, commit")
        (check (show "(wire-view-rules view)   ; the offline table: handle, event, rule"
                     (wire:wire-view-rules view))
               '((2 :change :queue) (3 :click :queue) (5 :click :drop) (6 :click :block))
               "the rules table")
        (out "~%A click, its result, the commit it caused, the ack:")
        (check (show "(wire-view-fire view '(\"order\" \"add\") :click)"
                     (wire:wire-view-fire view '("order" "add") :click))
               '(:id 1 :status :sent) "fired")
        (settle run connection view)
        (show-wire tap)
        (check (wire:wire-view-results view) '((:id 1 :status :applied)) "the result")
        (check (same-tree-p run view) t "the view follows")))))

;;; 2. At most once -------------------------------------------------------------

(defun demo-at-most-once ()
  (with-order (run endpoint)
    (let ((view (ada)))
      (multiple-value-bind (connection tap) (join run endpoint view)
        (setf (tap-texts tap) '())
        (out "The view clicks Add a cup; the link breaks before the answer is back.")
        (wire:wire-view-fire view '("order" "add") :click)
        (wire:channel-close tap)
        (run-turn run connection)
        (wire:wire-view-pump view)
        (show-wire tap)
        (check (show "(getf (ui-model run) :cups)   ; the program handled it" (model-of run :cups))
               1 "cups after the break")
        (check (show "(list (wire-view-link view) (wire-view-results view))"
                     (list (wire:wire-view-link view) (wire:wire-view-results view)))
               '(:away nil) "the view never heard"))
      (out "~%The view returns on a new channel and sends the event again, under its id:")
      (multiple-value-bind (connection tap) (join run endpoint view)
        (let ((texts (show-wire tap)))
          (check (length (messages texts "view" :events)) 1 "the event is sent again"))
        (check (show "(wire-view-results view)   ; the first result" (wire:wire-view-results view))
               '((:id 1 :status :applied)) "the first result")
        (check (show "(getf (ui-model run) :cups)   ; handled once" (model-of run :cups))
               1 "cups after the retry")
        (check (show "(multiple-value-list (wire-view-acked endpoint 1))   ; commit, result id"
                     (multiple-value-list (wire:wire-view-acked endpoint 1)))
               '(2 1) "the watermark")
        (out "~%The view has acknowledged result 1, so the run need not keep it. Sent once more:")
        (wire:wire-view-resend view 1)
        (settle run connection view)
        (let ((answer (first (messages (show-wire tap) "run " :results))))
          (check (getf answer :results) '((:id 1 :status :refused :reason :acked)) "acked"))
        (check (show "(getf (ui-model run) :cups)" (model-of run :cups)) 1 "still once")))))

;;; 3. Resync --------------------------------------------------------------------

(defun demo-resync ()
  (with-order (run endpoint)
    (let ((view (ada)))
      (multiple-value-bind (connection tap) (join run endpoint view)
        (setf (tap-texts tap) '())
        (out "The program adds a cup twice; the frame of the first commit is lost.")
        (setf (tap-losing tap) t)
        (ui:ui-send '(:add) run)
        (run-turn run connection)
        (ui:ui-send '(:add) run)
        (run-turn run connection)
        (wire:wire-view-pump view)
        (check (show "(list (wire-view-commit view) (ui-run-commit run))"
                     (list (wire:wire-view-commit view) (ui:ui-run-commit run)))
               '(1 3) "the view is behind")
        (settle run connection view)
        (let ((texts (show-wire tap)))
          (check (mapcar (lambda (m) (getf m :commit)) (messages texts "view" :resync))
                 '(1) "one resync, from commit 1")
          (check (mapcar (lambda (m) (list (getf m :from) (getf m :commit)))
                         (messages texts "run " :frame))
                 '((2 3) (1 3)) "the frame that did not fit, then the one asked for"))
        (out "A frame from commit 2 does not fit a view at commit 1, so the view asked.")
        (check (show "(list (wire-view-commit view) (ui-run-commit run))"
                     (list (wire:wire-view-commit view) (ui:ui-run-commit run)))
               '(3 3) "the same commit")
        (check (show "(equal (wire-view-tree view) (ui-snapshot run))" (same-tree-p run view))
               t "the same tree")))))

;;; 4. The outbox ------------------------------------------------------------------

(defun demo-outbox ()
  (with-order (run endpoint)
    (let ((view (ada)))
      (multiple-value-bind (connection tap) (join run endpoint view)
        (wire:channel-close tap)
        (settle run connection view))
      (out "The link is down. The rules table the view was sent decides, with no run to ask:")
      (loop for (form path event payload expected)
              in '(("(wire-view-fire view '(\"order\" \"add\") :click)"
                    ("order" "add") :click () (:id 1 :status :queued))
                   ("(wire-view-fire view '(\"order\" \"name\") :change \"Ada\")"
                    ("order" "name") :change ("Ada") (:id 2 :status :queued))
                   ("(wire-view-fire view '(\"order\" \"bell\") :click)"
                    ("order" "bell") :click () (:status :dropped))
                   ("(wire-view-fire view '(\"order\" \"clear\") :click)"
                    ("order" "clear") :click () (:status :blocked)))
            do (check (show form (apply #'wire:wire-view-fire view path event payload))
                      expected form))
      (check (show "(mapcar (lambda (e) (getf e :id)) (wire-view-outbox view))"
                   (mapcar (lambda (e) (getf e :id)) (wire:wire-view-outbox view)))
             '(1 2) "the outbox")
      (out "~%Meanwhile the program names the order \"Walk-in\".")
      (ui:ui-send '(:named "Walk-in") run)
      (headless:ui-step run)
      (out "The view returns: the frame it missed, then its outbox.")
      (multiple-value-bind (connection tap) (join run endpoint view)
        (declare (ignore connection))
        (show-wire tap))
      (destructuring-bind (added named) (wire:wire-view-results view)
        (out "~%(wire-view-results view)")
        (out "  ~S" added)
        (out "  ~S" named)
        (check added '(:id 1 :status :applied) "the click is applied")
        (check (list (getf named :status) (getf named :reason) (getf named :current))
               '(:refused :stale "Walk-in") "the name is stale")
        (check (stringp (getf named :text)) t "with its text"))
      (check (show "(ui-model run)" (ui:ui-model run))
             '(:name "Walk-in" :cups 1 :rings 0) "the model")
      (out "The view typed \"Ada\"; after the refusal it shows the run's value:")
      (show-tree (wire:wire-view-tree view))
      (check (same-tree-p run view) t "the view's tree is the run's")
      (check (wire:wire-view-outbox view) nil "the outbox is empty"))))

;;; 5. Peers that are not ui-wire's view --------------------------------------------

(defun play (end name)
  "Play the published script NAME of END and print its report."
  (let* ((script (find name (conformance:conformance-scripts :end end)
                       :key #'pathname-name :test #'string=))
         (report (conformance:run-conformance-script script)))
    (out "  ~(~A~)/~A.json: ~A: ~:[FAILED~;passed~]~@[ ~S~]" end name
         (conformance:conformance-report-script report)
         (conformance:conformance-report-passed-p report)
         (conformance:conformance-report-failures report))
    (check (conformance:conformance-report-passed-p report) t name)))

(defun peer-session (run endpoint &rest lines)
  "A peer that writes LINES and ends, as `peer < run-output > run-input` would. The run
reads them through a stream channel. Prints both sides; returns the run's lines."
  (let* ((input (make-string-input-stream (format nil "~{~A~%~}" lines)))
         (output (make-string-output-stream))
         (connection (wire:wire-accept endpoint (wire:make-stream-channel input output))))
    (dolist (line lines) (out "  peer: ~A" line))
    (run-turn run connection)
    (let ((answers (with-input-from-string (in (get-output-stream-string output))
                     (loop for line = (read-line in nil) while line collect line))))
      (dolist (line answers) (out "  run : ~A" (shortened line)))
      answers)))

(defun demo-peers ()
  (out "~D scripts for a run end and ~D for a view end are data files of ui-wire/conformance."
       (length (conformance:conformance-scripts :end :run))
       (length (conformance:conformance-scripts :end :view)))
  (out "(run-conformance-script pathname), against ui-wire's own ends:")
  (play :run "at-most-once")
  (play :run "queued-stale")
  (play :view "gap-resync")
  (let ((sessions (mapcar #'conformance:run-conformance-script
                          (conformance:conformance-gallery-sessions))))
    (check (show "gallery sessions, scripts of the whole vocabulary, that pass"
                 (count-if #'conformance:conformance-report-passed-p sessions))
           12 "every session"))
  (out "~%A peer in another language: lines of JSON over (make-stream-channel in out).")
  (with-order (run endpoint)
    (let ((types (mapcar (lambda (line) (getf (wire:decode-message line) :type))
                         (peer-session
                          run endpoint
                          "{\"type\":\"hello\",\"versions\":[1],\"view\":\"kiosk\"}"
                          "{\"type\":\"ping\",\"n\":7}"
                          "{\"type\":\"events\",\"events\":[{\"id\":1,\"commit\":1,\"handle\":2,\"event\":\"change\",\"payload\":[\"Grace\"]},{\"id\":2,\"commit\":1,\"handle\":3,\"event\":\"click\"}]}"
                          "{\"type\":\"dance\"}"
                          "this is not JSON"))))
      (check types '(:welcome :frame :pong :results :error :error) "the answers"))
    (check (show "(ui-model run)" (ui:ui-model run)) '(:name "Grace" :cups 1 :rings 0) "the model")
    (check (show "(ui-view-link run \"kiosk\")   ; its lines ended without a bye"
                 (ui:ui-view-link run "kiosk"))
           :away "the peer is away")
    (out "~%It starts again, says what it had, and is sent what it missed:")
    (let ((frame (second (peer-session
                          run endpoint
                          "{\"type\":\"hello\",\"versions\":[1],\"view\":\"kiosk\",\"run\":\"tea-1\",\"commit\":1}"
                          "{\"type\":\"bye\"}"))))
      (check (getf (wire:decode-message frame) :kind) :ops "the ops since commit 1"))
    (check (show "(ui-view-link run \"kiosk\")   ; after the bye" (ui:ui-view-link run "kiosk"))
           :detached "closed on purpose")))

;;; 6. Refused ------------------------------------------------------------------------

(defun pump-refused (view restart &rest arguments)
  "Pump VIEW; on WIRE-REFUSED print it and invoke RESTART with ARGUMENTS. -> the reason."
  (let ((reason nil))
    (handler-bind ((wire:wire-refused
                     (lambda (c)
                       (setf reason (wire:wire-error-reason c))
                       (out "  ~A: ~A" (type-of c) c)
                       (out "  reason ~S~@[, the run speaks ~S~], restarts: ~{~(~A~)~^, ~}"
                            reason (wire:wire-error-versions c) (own-restarts c))
                       (out "  taken: ~(~A~)~{ ~S~}" restart arguments)
                       (apply #'invoke-restart (find-restart restart c) arguments))))
      (wire:wire-view-pump view))
    reason))

(defun demo-refused ()
  (out "A view that speaks only major 9:")
  (with-order (run endpoint)
    (let ((view (wire:make-wire-view :principal "Ada" :versions '(9))))
      (multiple-value-bind (connection tap) (open-channel endpoint view)
        (run-turn run connection)
        (check (pump-refused view 'use-value '(1)) :version "refused version")
        (show-wire tap))
      (check (show "(wire-view-link view)   ; the run closed that channel with its refusal"
                   (wire:wire-view-link view))
             :away "waits for a channel")
      (out "On the next channel it says hello with major 1:")
      (multiple-value-bind (connection tap) (join run endpoint view)
        (declare (ignore connection))
        (check (getf (first (messages (show-wire tap :who "view") "view" :hello)) :versions) '(1)
               "hello again"))
      (check (show "(list (wire-view-link view) (wire-view-version view))"
                   (list (wire:wire-view-link view) (wire:wire-view-version view)))
             '(:connected (1 0)) "attached")))
  (out "~%A run made with :view-access :none:")
  (with-order (run endpoint :run-options (:view-access :none))
    (let ((view (wire:make-wire-view :id "tab" :principal "Ada")))
      (multiple-value-bind (connection tap) (open-channel endpoint view)
        (run-turn run connection)
        (check (pump-refused view 'continue) :denied "refused denied")
        (show-wire tap))
      (check (show "(wire-view-link view)" (wire:wire-view-link view)) :detached "detached")
      (check (getf (wire:wire-view-refusal view) :reason) :denied "the refusal is kept")
      (check (show "(ui-views run)" (ui:ui-views run)) nil "no view was attached")))
  (out "~%A view that asks for the id of the run's own display:")
  (with-order (run endpoint)
    (let ((view (wire:make-wire-view :id :display)))
      (multiple-value-bind (connection tap) (open-channel endpoint view)
        (run-turn run connection)
        (check (pump-refused view 'continue) :denied "refused denied")
        (show-wire tap))
      (check (wire:wire-view-link view) :detached "detached"))))

;;; Entry point -------------------------------------------------------------------------

(defclass sign-in () ()
  (:documentation "A password field. The model is what it holds."))

(defmethod ui:ui-init ((program sign-in)) "")

(defmethod ui:ui-update ((program sign-in) model message)
  (declare (ignore model))
  (second message))

(defmethod ui:ui-view ((program sign-in) model)
  (ui:window (list (ui:text-input "password" :label "Password" :value model :on-change '(:password)
                                             :a11y '(:secret t) :key "password"))
             :title "Sign in" :key "w"))

(defun field (view)
  "What the password field of VIEW shows."
  (labels ((walk (node)
             (destructuring-bind (class key props children) node
               (declare (ignore class))
               (if (equal key "password")
                   (return-from field (cdr (assoc :value props)))
                   (mapc #'walk children)))))
    (mapc #'walk (wire:wire-view-tree view))
    nil))

(defun demo-secret ()
  (let* ((run (headless:make-headless-ui (make-instance 'sign-in) :name "sign-in"))
         (endpoint (wire:make-wire-endpoint run :run-id "sign-in-1"))
         (ada (ada))
         (bo (wire:make-wire-view :principal "Bo"))
         (sent '()))
    (unwind-protect
         (multiple-value-bind (connection tap) (join run endpoint ada)
           (setf (tap-texts tap) '())
           (flet ((shown (tap)
                    (loop for (from text) in (show-wire tap)
                          when (string= from "run ")
                            do (push text sent))))
             (out "Ada types a password.")
             (wire:wire-view-fire ada '("w" "password") :change "correct horse")
             (settle run connection ada)
             (shown tap)
             (check (show "(ui-model run)" (ui:ui-model run)) "correct horse"
                    "the program has it")
             (out "Bo joins.")
             (multiple-value-bind (connection-2 tap-2) (join run endpoint bo)
               (shown tap-2)
               (check (show "Bo's field" (field bo)) nil "an empty field")
               (out "The program sets another password.")
               (ui:ui-send '(:password "battery staple") run)
               (settle run connection ada)
               (settle run connection-2 bo)
               (shown tap)
               (shown tap-2)
               (check (show "Bo's field" (field bo)) nil "still empty")
               (check (show "the run's own display"
                            (cdr (assoc :value (third (first (fourth (first (headless:ui-snapshot run))))))))
                      "battery staple" "the display draws the mask itself")
               (out "The program clears the field.")
               (ui:ui-send '(:password "") run)
               (settle run connection ada)
               (settle run connection-2 bo)
               (shown tap)
               (shown tap-2)
               (check (show "Ada's field" (field ada)) "" "cleared")))
           (check (show "texts of the run that hold a password"
                        (count-if (lambda (text)
                                    (or (search "horse" text) (search "staple" text)))
                                  sent))
                  0 "no text of the run holds it")
           (check (plusp (length sent)) t "texts were searched"))
      (ui:ui-stop run))))

;;; 8. A secret container -------------------------------------------------------

(defclass account () ()
  (:documentation "Recovery codes in a panel. The model says whether the panel is locked:
its container is marked secret, and nothing inside knows about it."))

(defmethod ui:ui-init ((program account)) nil)

(defmethod ui:ui-update ((program account) locked message)
  (case message (:lock t) (:unlock nil) (t locked)))

(defmethod ui:ui-view ((program account) locked)
  (ui:window (list (ui:text "Recovery codes" :key "heading")
                   (ui:stack
                    (ui:card (ui:text "tulip-4711" :key "code") :title "Code of Ada" :key "card")
                    :key "panel" :a11y (and locked '(:secret t))))
             :key "w" :title "Account"))

(defun demo-secret-container ()
  (let* ((run (headless:make-headless-ui (make-instance 'account) :name "account"))
         (endpoint (wire:make-wire-endpoint run :run-id "account-1"))
         (ada (wire:make-wire-view :principal "Ada"))
         (bo (wire:make-wire-view :principal "Bo")))
    (flet ((holds-code-p (view)
             (and (search "tulip" (prin1-to-string (wire:wire-view-tree view))) t))
           (code-texts (tap)
             (loop for (from text) in (show-wire tap)
                   count (and (string= from "run ")
                              (or (search "tulip" text) (search "Code of" text))))))
      (unwind-protect
           (multiple-value-bind (connection tap) (join run endpoint ada)
             (setf (tap-texts tap) '())
             (out "Ada's view while the panel is open.")
             (show-tree (wire:wire-view-tree ada))
             (check (holds-code-p ada) t "in the open the code is sent")
             (out "The program locks the panel: only its container gets the mark.")
             (ui:ui-send :lock run)
             (settle run connection ada)
             (check (show "texts that hold the code or its title" (code-texts tap))
                    0 "the frame clears it")
             (show-tree (wire:wire-view-tree ada))
             (check (show "Ada's view holds the code" (holds-code-p ada)) nil "cleared in the view")
             (out "Bo joins.")
             (multiple-value-bind (connection-2 tap-2) (join run endpoint bo)
               (check (show "texts that hold the code or its title" (code-texts tap-2))
                      0 "not in the tree of a new view")
               (out "The program unlocks the panel.")
               (ui:ui-send :unlock run)
               (settle run connection ada)
               (settle run connection-2 bo)
               (show-wire tap-2)
               (check (show "Bo's view holds the code" (holds-code-p bo)) t "told again")
               (check (same-tree-p run bo) t "the view has the run's tree")))
        (ui:ui-stop run)))))

;;; 9. The view end pairs -----------------------------------------------------

(defun demo-pairing ()
  (let ((store (wire:make-credential-store)))
    (with-order (run endpoint :endpoint-options (:credentials store))
      (flet ((attach (view)
               (multiple-value-bind (connection tap) (join run endpoint view)
                 (show-wire tap)
                 (values connection tap)))
             (refused (view)
               (multiple-value-bind (connection tap) (open-channel endpoint view)
                 (run-turn run connection)
                 (show-wire tap)
                 (pump-refused view 'continue))))
        (out "(make-wire-view :pairing 4711): what is no string is refused before it is said.")
        (handler-bind ((wire:wire-credential-error
                         (lambda (c)
                           (out "  ~A: ~A" (type-of c) c)
                           (check (wire:wire-error-reason c) :not-a-string "the reason")
                           (out "  taken: use-value, with a code the run never issued")
                           (invoke-restart (find-restart 'use-value c) "2222-2222"))))
          (let ((guess (wire:make-wire-view :pairing 4711))
                (code (wire:issue-pairing-code store "phone")))
            (out "The run issues a code. A view says another one.")
            (check (refused guess) :pairing "a wrong code")
            (check (show "(wire-view-token guess)" (wire:wire-view-token guess)) nil "no token")
            (out "~%The person types the right one, in lower case and without the hyphen.")
            (let ((phone (wire:make-wire-view
                          :id "kiosk" :pairing (string-downcase (remove #\- code)))))
              (multiple-value-bind (connection tap) (attach phone)
                (check (show "(wire-view-link phone)" (wire:wire-view-link phone)) :connected "paired")
                (check (show "(wire-view-credential-life phone)   ; seconds"
                             (wire:wire-view-credential-life phone))
                       2592000 "thirty days")
                (let ((token (wire:wire-view-token phone))
                      (printed (with-output-to-string (stream)
                                 (prin1 phone stream)
                                 (describe phone stream))))
                  (check (show "its token is in what it prints and describes"
                               (and (search token printed) t))
                         nil "no token in a printed form")
                  (out "~%The link drops. The view comes back with its credential, not with the code.")
                  (wire:channel-close tap)
                  (settle run connection phone)
                  (setf connection (attach phone))
                  (check (wire:wire-view-link phone) :connected "back")
                  (check (same-tree-p run phone) t "the run's tree")
                  (out "~%Someone who saw the code says it again.")
                  (check (refused (wire:make-wire-view :pairing code)) :pairing "a spent code")
                  (out "~%The phone is lost: its credential is revoked, and the session ends.")
                  (wire:revoke-credential store (first (wire:list-credentials store)))
                  (settle run connection phone)
                  (check (show "(wire-view-link phone)" (wire:wire-view-link phone))
                         :detached "ended")
                  (check (show "(wire-view-detach-reason phone)"
                               (wire:wire-view-detach-reason phone))
                         :revoked "and why")
                  (out "A view with the kept token, and :minor 1, is told the same.")
                  (check (refused (wire:make-wire-view :token token :minor 1))
                         :revoked "a dead credential"))))))))))

;;; 10. Wire 1.2 ------------------------------------------------------------

(defclass tile (ui:stack) ()
  (:documentation "A class of the program's own: a stack to a view that does not know it."))

(defclass shelf () ()
  (:documentation "A picture and a tile of teas to put in order. The model is the order."))

(defmethod ui:ui-init ((program shelf)) (list "green" "black"))

(defmethod ui:ui-update ((program shelf) order message)
  (if (eq (first message) :dropped) (reverse order) order))

(defmethod ui:ui-view ((program shelf) order)
  (ui:window (list (ui:image "pot" :key "pot" :alt "A teapot")
                   (make-instance 'tile
                                  :key "teas" :on-drop '(:dropped) :drag '(:teas)
                                  :children (loop for tea in order
                                                  collect (ui:text tea :key tea
                                                                       :drag (list :tea tea)))))
             :key "shelf" :title "Shelf"))

(defun demo-minor-2 ()
  (let ((run (headless:make-headless-ui (make-instance 'shelf) :name "shelf")))
    (unwind-protect
         (let ((endpoint
                 (handler-bind ((wire:wire-asset-error
                                  (lambda (c)
                                    (out "  ~A: ~A" (type-of c) c)
                                    (check (search "s3cret" (princ-to-string c)) nil
                                           "the report does not repeat the URL")
                                    (out "  taken: continue, leave ~S out" (wire:wire-error-asset c))
                                    (invoke-restart (find-restart 'continue c)))))
                   (out "The program declares its assets. One URL has a secret in it, one is a file.")
                   (wire:make-wire-endpoint
                    run :run-id "shelf-1"
                    :assets '(("pot" . "https://assets.example/pot.png")
                              ("cup" . "https://assets.example/cup.png?key=s3cret")
                              ("tin" . "/srv/shelf/tin.png")))))
               (view (wire:make-wire-view
                      :minor 2 :capabilities '(:catalog ("ui-protocol:window" "ui-protocol:stack"
                                                         "ui-protocol:text" "ui-protocol:image")))))
           (out "~%A view of 1.2 says which classes it knows.")
           (multiple-value-bind (connection tap) (join run endpoint view)
             (show-wire tap)
             (check (show "(wire-view-asset-url view \"pot\")" (wire:wire-view-asset-url view "pot"))
                    "https://assets.example/pot.png" "a declared asset")
             (check (show "(wire-view-asset-url view \"tin\")   ; not told, and there is no way to ask"
                          (wire:wire-view-asset-url view "tin"))
                    nil "an asset that was left out")
             (check (show "(wire-view-class-ancestors view 'tile)"
                          (values (wire:wire-view-class-ancestors view 'tile)))
                    '("ui-protocol:stack") "what a tile is a kind of")
             (out "~%Green is dropped after black. The event says which node was dragged.")
             (wire:wire-view-drop view '("shelf" "teas" "green") '("shelf" "teas") '(:tea "green")
                                  :after "black")
             (settle run connection view)
             (show-wire tap)
             (check (show "(ui-model run)" (ui:ui-model run)) '("black" "green") "the new order")
             (out "~%The tile is dropped on itself: the run judges by the source.")
             (wire:wire-view-drop view '("shelf" "teas") '("shelf" "teas") '(:teas))
             (settle run connection view)
             (show-wire tap)
             (check (show "(ui-model run)" (ui:ui-model run)) '("black" "green") "as it was"))
           (out "~%A view of 1.1 beside it is told nothing of this, and its drop has no source.")
           (let ((older (wire:make-wire-view :minor 1)))
             (multiple-value-bind (connection tap) (join run endpoint older)
               (show-wire tap)
               (check (wire:wire-view-version older) '(1 1) "the version of the channel")
               (check (show "(wire-view-assets older)" (wire:wire-view-assets older)) nil "none")
               (wire:wire-view-drop older '("shelf" "teas" "black") '("shelf" "teas")
                                    '(:tea "black") :after "green")
               (settle run connection older)
               (show-wire tap)
               (check (show "(ui-model run)" (ui:ui-model run)) '("green" "black") "applied"))))
      (ui:ui-stop run))))

;;; 11. What a peer may hold on to ----------------------------------------------

(defun eventually (predicate &key (timeout 10))
  "What PREDICATE returns once it is true, or NIL after TIMEOUT seconds."
  (loop with deadline = (+ (get-internal-real-time) (* timeout internal-time-units-per-second))
        thereis (funcall predicate)
        until (> (get-internal-real-time) deadline)
        do (sleep 0.01)))

(defun refused-dial (url &rest keys)
  "Dial URL, which is refused. Prints the report, without the port, and returns the status."
  (handler-case (progn (apply #'wws:wire-dial url keys) nil)
    (wws:wire-dial-error (c)
      (let* ((report (princ-to-string c))
             (start (search url report)))
        (out "  ~A: ~A<the URL>~A" (type-of c) (subseq report 0 start)
             (subseq report (+ start (length url)))))
      (wws:wire-dial-error-status c))))

(defun demo-limits ()
  (out "The same wire over a WebSocket on 127.0.0.1. The limits are small here, to be seen.")
  (with-order (run endpoint)
    (let ((connections '()) (lock (bt2:make-lock)))
      (flet ((turn ()
               (let ((all (bt2:with-lock-held (lock) (copy-list connections))))
                 (mapc #'wire:wire-pump all)
                 (headless:ui-step run)
                 (mapc #'wire:wire-pump all))))
        (wws:with-wire-listener (listener endpoint
                                          :hello-timeout 1 :max-handshakes 2 :max-outbox-size 400000
                                          :on-accept (lambda (connection)
                                                       (bt2:with-lock-held (lock)
                                                         (push connection connections))))
          (let ((url (wws:wire-listener-url listener)))
            (out "~%A page of another origin dials. The refusal says what the server answered.")
            (check (show "(wire-dial-error-status c)"
                         (refused-dial url :headers '(("origin" . "http://elsewhere.example"))))
                   403 "a foreign origin")
            (out "~%Two sockets connect and say nothing. A third is one too many.")
            (let ((silent (list (wws:wire-dial url) (wws:wire-dial url))))
              (check (show "(wire-dial-error-status c)" (refused-dial url)) 503 "the cap")
              (out "After a second without a hello they are closed, and there is room again.")
              (check (show "(channel-receive silent :timeout 5)   ; of each"
                           (mapcar (lambda (channel) (wire:channel-receive channel :timeout 5))
                                   silent))
                     '(:eof :eof) "the deadline")
              (mapc #'wire:channel-close silent))
            (out "~%Ada joins, and a view that says hello and then reads nothing.")
            (let ((ada (ada))
                  (deaf (wws:wire-dial url :max-inbox-size 1))
                  (slowest 0))
              (wire:channel-send deaf (wire:encode-message '(:type :hello :versions (1))))
              (wire:wire-view-connect ada (wws:wire-dial url))
              (flet ((links ()
                       (sort (mapcar (lambda (view) (getf view :link)) (ui:ui-views run))
                             #'string<)))
                (check (eventually (lambda ()
                                     (turn)
                                     (wire:wire-view-pump ada)
                                     (equal (links) '(:connected :connected))))
                       t "both are attached")
                (out "The program sets a name of 300000 characters, 60 times.")
                (dotimes (i 60)
                  (let ((start (get-internal-real-time))
                        (letter (code-char (+ 97 (mod i 26)))))
                    (ui:ui-send (list :named (make-string 300000 :initial-element letter)) run)
                    (turn)
                    (setf slowest (max slowest (- (get-internal-real-time) start))))
                  (wire:wire-view-pump ada)
                  (sleep 0.02))
                (check (show "the slowest turn of the run took less than a second"
                             (< slowest internal-time-units-per-second))
                       t "nothing waited")
                (check (show "Ada has the last name"
                             (eventually (lambda ()
                                           (turn)
                                           (wire:wire-view-pump ada)
                                           (same-tree-p run ada))))
                       t "Ada followed")
                (check (show "the links of the two views" (links)) '(:away :connected)
                       "the deaf one is away"))
              (wire:wire-view-close ada)
              (wire:channel-close deaf))))))))

;;; 12. A view that comes back, and the declared assets --------------------

(defun demo-return ()
  (with-order (run endpoint)
    (flet ((return-kind (&rest more)
             (let ((texts (apply #'peer-session run endpoint
                                 "{\"type\":\"hello\",\"versions\":[1],\"view\":\"kiosk\",\"run\":\"tea-1\"}"
                                 more)))
               (getf (wire:decode-message (second texts)) :kind)))
           (add-a-cup ()
             (ui:ui-send '(:add) run)
             (headless:ui-step run)))
      (out "A peer says hello and is gone before it reads a word.")
      (peer-session run endpoint "{\"type\":\"hello\",\"versions\":[1],\"view\":\"kiosk\"}")
      (add-a-cup)
      (out "~%The program adds a cup. The peer returns and names no commit: it gets the tree.")
      (check (return-kind "{\"type\":\"ack\",\"commit\":2,\"results\":0}")
             :tree "a view that acknowledged nothing")
      (add-a-cup)
      (out "~%It acknowledged commit 2 before it went, so this time it is counted from there.")
      (check (return-kind) :ops "a view that acknowledged commit 2")))
  (out "~%What an endpoint declares can be read back, as it is after the restarts.")
  (handler-bind ((wire:wire-asset-error
                   (lambda (c)
                     (out "  ~A: ~A" (type-of c) c)
                     (out "  taken: continue, leave ~S out" (wire:wire-error-asset c))
                     (invoke-restart (find-restart 'continue c)))))
    (with-order (run endpoint
                     :endpoint-options (:assets '(("pot" . "https://assets.example/pot.png")
                                                  ("tin" . "/srv/shelf/tin.png"))))
      (check (show "(wire-endpoint-assets endpoint)" (wire:wire-endpoint-assets endpoint))
             '(("pot" . "https://assets.example/pot.png")) "the declared assets"))))

;;; 13. What the view reported is said again ------------------------------------------

(defun width-of (run view)
  (fourth (find :width (ui:ui-view-facts run (wire:wire-view-id view)) :key #'third)))

(defun caret-of (run view)
  (getf (rest (assoc '("order" "name") (ui:ui-restoration run (wire:wire-view-id view))
                     :test #'equal))
        :caret))

(defun lose-link (run connection view tap)
  (wire:channel-close tap)
  (settle run connection view)
  (show-wire tap))

(defun demo-again ()
  (with-order (run endpoint :endpoint-options (:max-facts 3))
    (let ((laptop (ada)) (phone (ada)))
      (multiple-value-bind (connection tap) (join run endpoint laptop)
        (wire:wire-view-set-fact laptop :width 800)
        (wire:wire-view-note laptop '("order" "name") '(:caret 1))
        (settle run connection laptop)
        (setf (tap-texts tap) '())
        (out "Ada makes the window of her laptop smaller, and just then the link breaks.")
        (setf (tap-cut tap) t)
        (wire:wire-view-set-fact laptop :width 640)
        (lose-link run connection laptop tap)
        (check (show "the width the run has" (width-of run laptop)) 800 "the report was lost"))
      (out "~%On its return the view says again what it reported, after the frame:")
      (multiple-value-bind (connection tap) (join run endpoint laptop)
        (let ((texts (show-wire tap :who "view")))
          (check (mapcar (lambda (m) (getf m :type)) (messages texts "view"))
                 '(:hello :facts :restoration :ack) "the order"))
        (check (show "the width the run has" (width-of run laptop)) 640 "the resize arrived")
        (lose-link run connection laptop tap))
      (out "~%The laptop is away. Ada goes on with her phone, and hands its state to the laptop.")
      (let ((connection (join run endpoint phone)))
        (wire:wire-view-note phone '("order" "name") '(:caret 40))
        (settle run connection phone))
      (ui:ui-hand-off run (wire:wire-view-id phone) (wire:wire-view-id laptop))
      (wire:wire-view-note laptop '("order" "name") '(:caret 2))
      (out "The laptop noted another place while it was away. The run's copy wins, and the")
      (out "run says so with a second record:")
      (multiple-value-bind (connection tap) (join run endpoint laptop)
        (let ((texts (show-wire tap)))
          (check (length (messages texts "run " :restoration)) 2 "the record, then the correction"))
        (check (show "(list RUN VIEW)   ; where the caret is"
                     (list (caret-of run laptop)
                           (getf (rest (first (wire:wire-view-restoration laptop))) :caret)))
               '(40 40) "both agree")
        (out "~%A view that reports too much is told so, and holds nobody up. The limit is 3 here.")
        (dolist (name '("theme" "zoom" "font" "width"))
          (wire:wire-view-set-fact laptop name 1))
        (settle run connection laptop)
        (let ((texts (show-wire tap)))
          (check (mapcar (lambda (m) (getf m :text)) (messages texts "run " :error))
                 '("a view may have 3 facts" "a view may have 3 facts") "two too many"))
        (check (show "(length (ui-view-facts run))" (length (ui:ui-view-facts run))) 3 "three")))))

;;; 14. Where nodes go, for a view that solves nothing: wire 1.3 -----------------------

(defun report-size (view width height)
  (loop for (what value) in `((:width ,width) (:height ,height))
        do (wire:wire-view-set-fact view (ui-layout:layout-fact-name '("main" "work") what)
                                    value)))

(defun panels (view)
  (loop for key in '("nav" "editor" "side")
        collect (wire:wire-view-rectangle view (list "main" "work" key))))

(defun demo-layout ()
  (let* ((run (headless:make-headless-ui (ui-layout/gallery:gallery-program :workbench)))
         (layouts nil)
         (endpoint (wire:make-wire-endpoint
                    run :run-id "bench-1"
                    :after-turn (lambda (lost)
                                  (dolist (view lost)
                                    (ui-layout:repeat-view-layouts layouts view))
                                  (ui-layout:update-view-layouts layouts))))
         (wide (wire:make-wire-view :principal "Ada" :minor 3))
         (narrow (wire:make-wire-view :principal "Bo" :minor 3)))
    (setf layouts (ui-layout:make-view-layouts
                   run (lambda (view commit rectangles)
                         (wire:wire-send-layout endpoint view commit rectangles))))
    (unwind-protect
         (multiple-value-bind (connection tap) (join run endpoint wide)
           (multiple-value-bind (other other-tap) (join run endpoint narrow)
             (setf (tap-texts tap) '() (tap-texts other-tap) '())
             (out "Three panels with constraints, and two views that solve none. Each reports the size")
             (out "of the container, and ui-layout solves for each at the run.")
             (report-size wide 1000 600)
             (settle run connection wide)
             (show-wire tap)
             (report-size narrow 700 300)
             (settle run other narrow)
             (show-wire other-tap :who "run ")
             (check (show "(wire-view-rectangle wide '(\"main\" \"work\" \"nav\"))"
                          (first (panels wide)))
                    '(0 0 240 600) "the navigation of the wide view")
             (check (show "(wire-view-rectangle narrow '(\"main\" \"work\" \"nav\"))"
                          (first (panels narrow)))
                    '(0 0 142 300) "the navigation of the narrow view")
             (check (show "(ui-run-commit run)" (ui:ui-run-commit run)) 1 "no commit")
             (setf (tap-texts tap) '())
             (out "~%Ada drags the edge of her window: 100 widths, and she reads nothing meanwhile.")
             (loop for width from 901 to 1000
                   do (report-size wide width 500)
                      (run-turn run connection))
             (settle run connection wide)
             (let ((layouts (messages (reverse (tap-texts tap)) "run " :layout)))
               (check (show "layouts sent" (length layouts)) 2 "the first and the last"))
             (check (show "(panels wide)" (panels wide))
                    '((0 0 240 500) (248 0 504 500) (760 0 240 500)) "the last width")
             (setf (tap-texts tap) '())
             (out "~%She makes it smaller as the link breaks. After the return: the facts, then the places.")
             (setf (tap-cut tap) t)
             (report-size wide 800 500)
             (wire:channel-close tap)
             (settle run connection wide))
           (multiple-value-setq (connection tap) (join run endpoint wide))
           (check (mapcar (lambda (m) (getf m :type)) (messages (show-wire tap) "run "))
                  '(:welcome :frame :layout :ping) "what the run said")
           (check (show "(panels wide)" (panels wide))
                  '((0 0 192 500) (200 0 400 500) (608 0 192 500)) "the size that was lost")
           (out "~%A view of 1.2 reports the same and is told nothing: it shows its panels as a stack.")
           (let ((old (wire:make-wire-view :principal "Cy" :minor 2)))
             (multiple-value-bind (connection tap) (join run endpoint old)
               (report-size old 1000 600)
               (settle run connection old)
               (check (show "layouts sent"
                            (length (messages (reverse (tap-texts tap)) "run " :layout)))
                      0 "an older end"))))
      (ui:ui-stop run))))

;;; 15. A view that notes without end ----------------------------------------

(defun noted (run view)
  "The key paths the run holds notes of VIEW for."
  (mapcar #'first (ui:ui-restoration run (wire:wire-view-id view))))

(defun demo-notes ()
  (with-order (run endpoint :endpoint-options (:max-notes 3))
    (let ((laptop (ada)) (greedy (wire:make-wire-view :principal "Bo")))
      (let ((connection (join run endpoint laptop)))
        (wire:wire-view-note laptop '("order" "name") '(:caret 2))
        (wire:wire-view-note laptop '("order") '(:scroll (0 40)))
        (settle run connection laptop))
      (multiple-value-bind (connection tap) (join run endpoint greedy)
        (out "The limit is 3 here. Bo's view notes state for 200 nodes that do not exist.")
        (dotimes (i 200)
          (wire:wire-view-note greedy (list "order" (format nil "ghost-~D" i)) '(:open t)))
        (settle run connection greedy)
        (check (show "what the run holds for it" (noted run greedy))
               '(("order" "ghost-197") ("order" "ghost-198") ("order" "ghost-199"))
               "the last three")
        (check (show "what the run holds for Ada's laptop" (noted run laptop))
               '(("order" "name") ("order")) "another view's notes stay")
        (out "~%A note for a node that is there takes the place of one that is not:")
        (dolist (key '("name" "add" "cups"))
          (wire:wire-view-note greedy (list "order" key) '(:caret 1)))
        (settle run connection greedy)
        (check (show "what the run holds for it" (noted run greedy))
               '(("order" "name") ("order" "add") ("order" "cups")) "no ghost is left")
        (setf (tap-texts tap) '())
        (out "~%Now every note is of a node that is there, and one more is refused:")
        (wire:wire-view-note greedy '("order" "clear") '(:caret 1))
        (settle run connection greedy)
        (check (mapcar (lambda (m) (getf m :text)) (messages (show-wire tap) "run " :error))
               '("a view may have 3 notes") "told once")
        (check (length (noted run greedy)) 3 "what it had stays")
        (out "~%The view goes on:")
        (wire:wire-view-fire greedy '("order" "add") :click)
        (settle run connection greedy)
        (check (show "the result of its click"
                     (getf (first (last (wire:wire-view-results greedy))) :status))
               :applied "the click counts")
        (check (show "the cups" (model-of run :cups)) 1 "one cup")))))

;;; 16. Peers that come and go -----------------------------------------------

(defun visit (run endpoint name caret)
  "A new view of NAME attaches, notes where its caret is and says bye. Returns its id."
  (let* ((view (wire:make-wire-view :principal name)) (connection (join run endpoint view)))
    (wire:wire-view-note view '("order" "name") (list :caret caret))
    (settle run connection view)
    (prog1 (wire:wire-view-id view)
      (wire:wire-view-close view)
      (settle run connection view))))

(defun carets (run ids)
  "(ID CARET) of those of the views IDS whose record the run has."
  (loop for id in ids
        for note = (assoc '("order" "name") (ui:ui-restoration run id) :test #'equal)
        when note collect (list id (getf (rest note) :caret))))

(defun demo-gone-views ()
  (with-order (run endpoint :endpoint-options (:max-gone-views 3))
    (out "The limit is 3 here. Ada comes once, then Bo comes and goes 20 times.")
    (let ((ada (visit run endpoint "Ada" 7))
          (bo (loop for i from 1 to 20 collect (visit run endpoint "Bo" i))))
      (check (show "what the run holds of Bo's 20 views, (view caret)" (carets run bo))
             (list (list (nth 18 bo) 19) (list (nth 19 bo) 20)) "the last two")
      (check (show "what it holds of Ada's" (carets run (list ada)))
             (list (list ada 7)) "Bo pushed out his own")
      (out "~%Ada opens another page, and the program hands her what she left:")
      (let* ((page (ada)) (connection (join run endpoint page)))
        (ui:ui-hand-off run ada (wire:wire-view-id page))
        (settle run connection page)
        (check (show "the caret in her new view" (caret-of run page)) 7 "handed over")))
    (out "~%Failure path: a limit that is none.")
    (check (show "(make-wire-endpoint run :max-gone-views 0)"
                 (handler-case (wire:make-wire-endpoint run :max-gone-views 0)
                   (type-error () :type-error)))
           :type-error "0 is refused")
    (out "~%Failure path: an asset whose host would end a directive of a page's policy header.")
    (check (show "what is left of the assets"
                 (handler-bind ((wire:wire-asset-error
                                  (lambda (condition)
                                    (out "  ~A" condition)
                                    (out "  restarts: ~{~A~^, ~}" (own-restarts condition))
                                    (continue condition))))
                   (wire:wire-endpoint-assets
                    (wire:make-wire-endpoint
                     run :assets '(("logo" . "https://assets.example/logo.png")
                                   ("evil" . "https://a;script-src.example/x.png"))))))
           '(("logo" . "https://assets.example/logo.png")) "the other stays")))

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-wire ~A (wire ~{~{~D.~D~}~^, ~}), ui-protocol ~A (ui-protocol/headless), json-protocol ~A"
       (system-version "ui-wire") (wire:wire-versions) (system-version "ui-protocol")
       (system-version "json-protocol"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  (section "1. Hello, welcome, the tree" (demo-hello))
  (section "2. An event answered at most once across a broken link" (demo-at-most-once))
  (section "3. A missed frame and a resync" (demo-resync))
  (section "4. An offline view replays its outbox" (demo-outbox))
  (section "5. Peers from data files and raw JSON lines" (demo-peers))
  (section "6. Failure paths: a refused view" (demo-refused))
  (section "7. A password goes to the program and to no view (0.5.0)" (demo-secret))
  (section "8. A secret container covers everything in it (0.6.0)" (demo-secret-container))
  (section "9. The view end pairs (0.7.0)" (demo-pairing))
  (section "10. Classes, assets and the source of a drop: wire 1.2 (0.9.0)" (demo-minor-2))
  (section "11. What a peer may hold on to (0.10.0)" (demo-limits))
  (section "12. A view that comes back, and the declared assets (0.11.0)" (demo-return))
  (section "13. A resize that was lost, and whose note wins (0.12.0)" (demo-again))
  (section "14. Where nodes go in a view that solves nothing: wire 1.3 (0.13.0)" (demo-layout))
  (section "15. A view that notes without end (0.14.0)" (demo-notes))
  (section "16. Peers that come and go, and the host of an asset (0.15.0)" (demo-gone-views))
  (out "~%== Summary ==")
  (out "~D self-check~:P, ~D mismatch~:*~[es~;~:;es~]; ~D section~:P stopped~@[: ~{~A~^, ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
