;;;; ui-protocol 0.7.0 (slice UV) on the headless backend: several views per
;;;; run. One notice board is shown by views that differ: a full view and a
;;;; compact one with a tree of its own (a view class), a view of one node (a
;;;; subtree view), a view that is pushed its frames (a transport) and a view
;;;; that may only read (view access). One process, no network, no display.
;;;;
;;;; Every value printed comes from the run; CHECK compares it with what the
;;;; brief (cl-stack docs/capabilities/ui.md, "UV contract") says. Only exports
;;;; of ui-protocol, ui-protocol/headless and policy-protocol are used.

(in-package #:harness-demos-ui-views)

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
  (let ((*print-pretty* nil))
    (out "~A~%  => ~S" form-text value))
  value)

(defun show-frame (who frame)
  "Print FRAME, (kind ops commit), of the view WHO: a line for the frame, then
one op per line, a :create without its props. Returns FRAME."
  (let ((*print-pretty* nil))
    (destructuring-bind (kind ops commit) frame
      (out "  ~A: ~S frame, commit ~D, ~D op~:P" who kind commit (length ops))
      (dolist (op ops)
        (if (eq (first op) :create)
            (out "      (~{~S~^ ~} ...)" (subseq op 0 3))
            (out "      ~S" op)))))
  frame)

(defun show-item (item)
  "Print an item taken from a local transport, a :frame like SHOW-FRAME. Returns ITEM."
  (if (eq (first item) :frame)
      (destructuring-bind (view &rest frame) (rest item)
        (show-frame (format nil "(:frame ~S ...)" view) frame))
      (let ((*print-pretty* nil))
        (out "  ~S" item)))
  item)

(defun show-tree (who view)
  "Print what the headless VIEW holds, one node per line."
  (out "  ~A shows:" who)
  (labels ((walk (node depth)
             (destructuring-bind (type key props children) node
               (let ((*print-pretty* nil))
                 (out "    ~V@T~(~A~) ~S~@[ ~S~]" (* 2 depth) (symbol-name type) key
                      (or (cdr (assoc :string props)) (cdr (assoc :label props))
                          (cdr (assoc :title props)) (cdr (assoc :value props)))))
               (dolist (child children) (walk child (1+ depth))))))
    (let ((roots (headless:headless-view-snapshot view)))
      (if roots
          (dolist (root roots) (walk root 0))
          (out "    (nothing)")))))

(defun last-frame (view)
  (car (last (headless:headless-view-frames view))))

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

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

;;; The program: a notice board -------------------------------------------------
;;;
;;; The model is a plist. The full tree has a title field, a count of saves, a
;;; pinned mark and three buttons; the :compact tree is one line of text.

(defclass board () ())

(defun saves-text (model)
  (format nil "Saved ~D time~:P" (getf model :saves)))

(defmethod ui:ui-init ((program board))
  (values (list :title "" :saves 0 :pinned nil) nil))

(defmethod ui:ui-update ((program board) model message)
  (let ((model (copy-list model)))
    (ecase (first message)
      (:titled (setf (getf model :title) (second message)) (values model nil))
      (:save (incf (getf model :saves)) (values model nil))
      (:pin (setf (getf model :pinned) (not (getf model :pinned))) (values model nil))
      (:close (values model :quit)))))

(defmethod ui:ui-view ((program board) model)
  (ui:window
   (list (ui:text-input "Title" :key "title" :value (getf model :title) :on-change '(:titled))
         (ui:text (saves-text model) :key "saves")
         (ui:text (if (getf model :pinned) "Pinned" "Not pinned") :key "pinned")
         (ui:button "Save" :key "save" :on-click '(:save))
         (ui:button "Pin" :key "pin" :on-click '(:pin))
         (ui:button "Close" :key "close" :on-click '(:close)))
   :key "main" :title "Board"))

(defmethod ui:ui-view-classes ((program board))
  '(:compact))

(defmethod ui:ui-view-as ((program board) model (class (eql :compact)))
  (ui:window
   (list (ui:text (format nil "~:[untitled~;~:*~A~]: ~(~A~)"
                          (let ((title (getf model :title)))
                            (and (plusp (length title)) title))
                          (saves-text model))
                  :key "line"))
   :key "main" :title "Board"))

(defmacro with-board ((var &rest keys) &body body)
  "A headless run of the board, stopped at the end."
  `(let ((,var (headless:make-headless-ui (make-instance 'board) :name "board" ,@keys)))
     (unwind-protect (progn ,@body)
       (ui:ui-stop ,var))))

(defun click (run key)
  "Someone at the run's own display clicks the button KEY; the batch is run."
  (headless:ui-fire run (list "main" key) :click)
  (headless:ui-step run))

;;; 1. Two view classes on one run ---------------------------------------------

(defun demo-view-classes ()
  (with-board (run)
    (out "The board lists one view class of its own, :compact. A desk view (:full) and a
phone view (:compact) are attached to the same run.")
    (show "(ui-view-classes program)" (ui:ui-view-classes (make-instance 'board)))
    (check (show "(ui-run-mirrors run)   ; before any view" (ui:ui-run-mirrors run))
           '(:full) "mirrors before")
    (let ((desk (headless:make-headless-view run))
          (phone (headless:make-headless-view run :class :compact)))
      (check (show "(ui-run-mirrors run)   ; the :compact mirror is made with its first view"
                   (ui:ui-run-mirrors run))
             '(:full :compact) "mirrors with a compact view")
      (check (show "(ui-run-commit run)    ; a mirror made or dropped is no commit"
                   (ui:ui-run-commit run))
             1 "commit after attach")
      (show "(ui-views run)" (ui:ui-views run))
      (show-tree "desk" desk)
      (show-tree "phone" phone)
      (out "One model change: Save is clicked at the display.")
      (click run "save")
      (let ((desk-frame (show-frame "desk" (last-frame desk)))
            (phone-frame (show-frame "phone" (last-frame phone))))
        (check (third desk-frame) 2 "desk frame commit")
        (check (third phone-frame) 2 "phone frame commit")
        (check (first desk-frame) :ops "desk frame kind")
        (check (mapcar #'fourth (second desk-frame)) '("Saved 1 time") "desk op")
        (check (mapcar #'fourth (second phone-frame)) '("untitled: saved 1 time") "phone op")
        (check (equal (second desk-frame) (second phone-frame)) nil "the ops differ")
        (out "One commit number, ~D, and each view the ops of its own tree." (third desk-frame)))
      (show-tree "phone" phone)
      (headless:headless-view-close phone)
      (check (show "(ui-run-mirrors run)   ; the phone is closed: its mirror is dropped with its last view"
                   (ui:ui-run-mirrors run))
             '(:full) "mirrors after the close"))))

;;; 2. A subtree view -----------------------------------------------------------

(defun demo-subtree ()
  (with-board (run)
    (out "A view attached with :root shows one node: here the count of saves.")
    (let* ((badge (headless:make-headless-view run :root '("main" "saves")))
           (id (headless:headless-view-id badge)))
      (check (show "(ui-view-root run id)" (ui:ui-view-root run id))
             '("main" "saves") "ui-view-root")
      (check (show "(headless-view-root badge)" (headless:headless-view-root badge))
             '("main" "saves") "headless-view-root")
      (let ((tree (show-frame "badge" (first (headless:headless-view-frames badge)))))
        (check (first tree) :tree "badge tree kind")
        (check (length (second tree)) 2 "badge tree: one :create, one :insert under 0"))
      (show-tree "badge" badge)
      (out "Pin is clicked: the op is outside the badge's node.")
      (click run "pin")
      (check (show-frame "badge" (last-frame badge)) '(:ops nil 2) "an empty frame")
      (show "(ui-ops run)   ; what the run's own display got in that commit"
            (last (headless:ui-ops run)))
      (out "Save is clicked: the op is inside it.")
      (click run "save")
      (let ((frame (show-frame "badge" (last-frame badge))))
        (check (third frame) 3 "badge frame commit")
        (check (mapcar #'fourth (second frame)) '("Saved 1 time") "badge op"))
      (out "The badge clicks a button that is mounted but not in its own tree.")
      (let ((save (ui:ui-handle run '("main" "save"))))
        (check (show "(ui-deliver run id '((:id 1 :commit 3 :handle <save> :event :click)))"
                     (ui:ui-deliver run id `((:id 1 :commit 3 :handle ,save :event :click))))
               '((:id 1 :status :refused :reason :gone)) "an event outside the root")
        (show "(getf (ui-explain run id 1) :text)" (getf (ui:ui-explain run id 1) :text))))))

;;; 3. Per-view echo -------------------------------------------------------------

(defun type-a-title (run)
  "Ada and Bo watch RUN; Ada types a title. -> the model's title."
  (let ((ada (headless:make-headless-view run :id "ada"))
        (bo (headless:make-headless-view run :id "bo")))
    (headless:headless-view-frames ada :clear t)
    (headless:headless-view-frames bo :clear t)
    (headless:ui-ops run :clear t)
    (show "(headless-view-fire ada '(\"main\" \"title\") :change \"Minutes\")"
          (headless:headless-view-fire ada '("main" "title") :change "Minutes"))
    (headless:ui-step run)
    (show "(ui-run-commit run)" (ui:ui-run-commit run))
    (show "(headless-view-frames bo)    ; the other view" (headless:headless-view-frames bo))
    (show "(headless-view-frames ada)   ; the view that typed" (headless:headless-view-frames ada))
    (show "(ui-ops run)                 ; the run's own display" (headless:ui-ops run))
    (show-tree "bo" bo)
    (values (getf (ui:ui-model run) :title) ada bo)))

(defun demo-echo ()
  (out "A value a view reports goes to the model. Who else is owed it is decided by the
run's audience rules.")
  (out "~%The default, (ui-audience-rules): nobody, as before 0.7.0.")
  (with-board (run)
    (multiple-value-bind (title ada bo) (type-a-title run)
      (check title "Minutes" "default: the model has the title")
      (check (ui:ui-run-commit run) 1 "default: no commit")
      (check (headless:headless-view-frames bo) nil "default: no frame for bo")
      (check (headless:headless-view-frames ada) nil "default: no frame for ada")
      (out "The model has ~S; no commit, no frame, and Bo's field still shows \"\"." title)))
  (out "~%Opt-in: :audience-rules (ui-audience-rules :echo :per-view).")
  (with-board (run :audience-rules (ui:ui-audience-rules :echo :per-view))
    (let ((field (ui:ui-handle run '("main" "title"))))
      (multiple-value-bind (title ada bo) (type-a-title run)
        (check title "Minutes" "per-view: the model has the title")
        (check (ui:ui-run-commit run) 2 "per-view: one commit")
        (check (headless:headless-view-frames bo) `((:ops ((:set ,field :value "Minutes")) 2))
               "per-view: bo gets the :set")
        (check (headless:headless-view-frames ada) '((:ops nil 2))
               "per-view: ada gets a frame with no op")
        (check (headless:ui-ops run) `((:set ,field :value "Minutes"))
               "per-view: the display is an audience")
        (out "Bo and the display get the :set under commit 2; Ada, who typed it, gets the
frame of that commit with no op.")))))

;;; 4. A quit seen by the views ---------------------------------------------------

(defun demo-quit ()
  (let* ((run (headless:make-headless-ui (make-instance 'board) :name "board"))
         (desk (headless:make-headless-view run :id "desk"))
         (phone (headless:make-headless-view run :id "phone" :class :compact))
         (badge (headless:make-headless-view run :id "badge" :root '("main" "saves")))
         (views (list desk phone badge))
         (save (ui:ui-handle run '("main" "save"))))
    (unwind-protect
         (progn
           (out "Three views: the desk (:full), the phone (:compact) and the badge (one node).
The desk clicks Close; the program's update answers :quit.")
           (show "(headless-view-fire desk '(\"main\" \"close\") :click)"
                 (headless:headless-view-fire desk '("main" "close") :click))
           (headless:ui-step run)
           (check (show "(ui-quit-p run)" (headless:ui-quit-p run)) t "the run has quit" :test #'eq)
           (out "The last frame of each view is an :end frame: the ops that empty its own tree,
with the run's last commit.")
           (loop for view in views
                 for name in '("desk" "phone" "badge")
                 for frame = (show-frame name (last-frame view))
                 do (check (first frame) :end (format nil "~A: :end frame" name))
                    (check (length (second frame)) 2 (format nil "~A: a :remove and a :destroy" name))
                    (check (headless:headless-view-snapshot view) nil
                           (format nil "~A: the tree is empty" name)))
           (check (show "(mapcar #'headless-view-link (list desk phone badge))"
                        (mapcar #'headless:headless-view-link views))
                  '(:detached :detached :detached) "links after the quit")
           (check (show "(ui-view-link run \"phone\")" (ui:ui-view-link run "phone"))
                  :detached "ui-view-link after the quit")
           (check (show "(ui-views run)" (ui:ui-views run)) nil "no view is left")
           (check (show "(ui-resync run 1 :view \"desk\")   ; kind, ops, commit"
                        (multiple-value-list (ui:ui-resync run 1 :view "desk")))
                  '(:end nil 1) "ui-resync after the quit")
           (check (show "(ui-deliver run \"desk\" '((:id 2 :commit 1 :handle <save> :event :click)))"
                        (ui:ui-deliver run "desk" `((:id 2 :commit 1 :handle ,save :event :click))))
                  '((:id 2 :status :refused :reason :detached)) "an event after the quit"))
      (ui:ui-stop run))))

;;; 5. A transport ----------------------------------------------------------------

(defun take (pipe)
  (show-item (ui:local-transport-take pipe)))

(defun demo-transport ()
  (out "A view attached with :transport is pushed its frames. MAKE-LOCAL-TRANSPORT is
the in-process one: a queue read with LOCAL-TRANSPORT-TAKE.")
  (let* ((run (headless:make-headless-ui (make-instance 'board) :name "board"))
         (pipe (ui:make-local-transport)))
    (unwind-protect
         (let ((id (show "(ui-attach-view run :id \"phone\" :class :compact :transport pipe)"
                         (ui:ui-attach-view run :id "phone" :class :compact :transport pipe))))
           (out "(local-transport-take pipe), until it answers NIL:")
           (check (take pipe) `(:link ,id :connected) "the link")
           (let ((item (take pipe)))
             (check (subseq item 0 3) `(:frame ,id :tree) "the tree frame")
             (check (fifth item) 1 "the tree frame's commit"))
           (check (take pipe) nil "nothing more")
           (out "Save is clicked at the display; the commit pushes the view its frame.")
           (click run "save")
           (let ((item (take pipe)))
             (check (subseq item 0 3) `(:frame ,id :ops) "the ops frame")
             (check (mapcar #'fourth (fourth item)) '("untitled: saved 1 time") "the pushed op")
             (check (fifth item) 2 "the ops frame's commit"))
           (check (take pipe) nil "nothing more")
           (out "(ui-stop run): the :end frame, then the link.")
           (ui:ui-stop run)
           (check (third (take pipe)) :end "the :end frame")
           (check (take pipe) `(:link ,id :detached) "the link at the end")
           (check (take pipe) nil "nothing more"))
      (ui:ui-stop run))))

;;; 6. A failure path: a view that may only read, a view that may not attach ------

(defun demo-read-only ()
  (out "A run made with :view-access :read: a view is shown the tree and may not act.")
  (with-board (run :view-access :read)
    (let* ((guest (headless:make-headless-view run :id "guest")))
      (show-tree "guest" guest)
      (check (show "(headless-view-fire guest '(\"main\" \"save\") :click)"
                   (headless:headless-view-fire guest '("main" "save") :click))
             '(:id 1 :status :refused :reason :denied) "a read-only view's click")
      (check (headless:ui-step run) 0 "a refused event queues nothing")
      (multiple-value-bind (why proof) (ui:ui-explain run "guest" 1)
        (show "(getf (ui-explain run \"guest\" 1) :text)" (getf why :text))
        (show "(getf (ui-explain run \"guest\" 1) :because)" (getf why :because))
        (show "(nth-value 1 (ui-explain run \"guest\" 1))   ; logic-protocol's proof" proof)
        (check (getf why :text) "denied: view guest may not click main/save" "the text"))
      (check (show "(getf (ui-model run) :saves)" (getf (ui:ui-model run) :saves)) 0 "nothing saved")
      (out "The display is not a view: its click is not asked.")
      (click run "save")
      (check (show "(getf (ui-model run) :saves)" (getf (ui:ui-model run) :saves)) 1 "the display saved")
      (check (show-frame "guest" (last-frame guest)) `(:ops ((:set ,(ui:ui-handle run '("main" "saves")) :string "Saved 1 time")) 2)
             "the guest still gets its frames"))))

(defun demo-attach-denied ()
  (out "A run made with :view-access :none: attaching a view signals UI-VIEW-DENIED.")
  (with-board (run :view-access :none)
    (let ((denied
            (handler-case
                (handler-bind ((ui:ui-view-denied
                                 (lambda (c)
                                   (out "  restarts: ~{~(~A~)~^, ~}" (own-restarts c)))))
                  (ui:ui-attach-view run :id "tab")
                  nil)
              (ui:ui-view-denied (c)
                (out "  handled: ~A" (report c))
                (show "(ui-error-view c)" (ui:ui-error-view c))
                (show "(decision-effect (ui-error-decision c))"
                      (policy:decision-effect (ui:ui-error-decision c)))
                c))))
      (check (typep denied 'ui:ui-view-denied) t "ui-view-denied is signalled")
      (check (typep denied 'ui:ui-error) t "it is a ui-error")
      (check (show "(ui-views run)" (ui:ui-views run)) nil "no view was attached")
      (check (show "(ui-view-link run \"tab\")" (ui:ui-view-link run "tab")) :detached "its link"))))

;;; Entry point -------------------------------------------------------------------

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-protocol ~A (ui-protocol/headless), logic-protocol ~A, policy-protocol ~A"
       (system-version "ui-protocol") (system-version "logic-protocol")
       (system-version "policy-protocol"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  (section "1. Two view classes on one run" (demo-view-classes))
  (section "2. A subtree view" (demo-subtree))
  (section "3. Per-view echo" (demo-echo))
  (section "4. A quit seen by the views" (demo-quit))
  (section "5. A transport" (demo-transport))
  (section "6. A failure path: a view that may only read" (demo-read-only))
  (section "7. A failure path: a view that may not attach" (demo-attach-denied))
  (out "~%== Summary ==")
  (out "~D self-check~:P, ~D mismatch~:*~[es~;~:;es~]; ~D section~:P stopped~@[: ~{~A~^, ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
