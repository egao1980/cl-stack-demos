;;;; ui-protocol 0.8.0 (slice UN) on the headless backend, and canvas-protocol
;;;; 0.9.0 on its own: the wider vocabulary, one selection model, view-owned
;;;; node state, an agent on a tree and a listbox, a refused drop, and the new
;;;; canvas components as HTML.
;;;;
;;;; Every value printed comes from the run. The self-checks compare it with
;;;; what the brief says (cl-stack docs/capabilities/ui.md, "UN contract"), and
;;;; the summary line counts the mismatches.

(in-package #:harness-demos-ui-vocabulary)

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

(defun show-text (text)
  "Print TEXT (several lines), indented."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil)
          while line do (out "    ~A" line))))

(defun show-tree (run)
  "Print the agent tree text of RUN."
  (out "(ui-tree-text (ui-tree :run run))")
  (show-text (ui:ui-tree-text (ui:ui-tree :run run))))

(defun report (condition)
  "CONDITION's report on one line: its class, then its text."
  (format nil "~(~A~): ~A" (type-of condition)
          (substitute #\Space #\Newline (princ-to-string condition))))

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

;;; A program given as data ----------------------------------------------------

(defclass scripted ()
  ((model :initarg :model :initform nil)
   (update :initarg :update :initform (lambda (model message)
                                        (append model (list message))))
   (view :initarg :view))
  (:documentation "A program whose model, update and view are given. The default
update appends each message to the model, so the model is what the program
received."))

(defmethod ui:ui-init ((program scripted))
  (values (slot-value program 'model) nil))

(defmethod ui:ui-update ((program scripted) model message)
  (values (funcall (slot-value program 'update) model message) nil))

(defmethod ui:ui-view ((program scripted) model)
  (funcall (slot-value program 'view) model))

(defun put (plist key value)
  "A copy of PLIST with KEY set to VALUE."
  (let ((copy (copy-list plist)))
    (setf (getf copy key) value)
    copy))

(defmacro with-run ((var program &rest options) &body body)
  "A headless run of PROGRAM that an agent may act on, stopped at the end."
  `(let ((,var (headless:make-headless-ui ,program :agent-access :act ,@options)))
     (unwind-protect (progn ,@body)
       (ui:ui-stop ,var))))

(defun refusal (thunk)
  "Call THUNK -> the UI-NOT-ACTIONABLE it signals, or NIL."
  (handler-case (progn (funcall thunk) nil)
    (ui:ui-not-actionable (c) c)))

;;; The agent log: every UI-ACT is a log-protocol record. Printed where the
;;; section is about the agent, dropped elsewhere (a record's default layout
;;; has the time in it).

(defvar *show-log* nil "True while the agent's log records are printed.")

(defclass demo-log (log:log-backend) ())

(defmethod log:backend-log ((backend demo-log) level logger-name message
                            &key fields layout format)
  (declare (ignore logger-name layout format))
  (when *show-log*
    (let ((*print-pretty* nil))
      (out "  log ~S ~S ~S" level message fields))))

(defmacro with-demo-log (() &body body)
  `(let ((log:*log-backend* (make-instance 'demo-log))
         (log:*log-async* nil)
         (log:*log-level* :info)
         (log:*log-filters* nil))
     ,@body))

(defun act (run form-text key-path action &rest keys)
  "UI-ACT on RUN, printed as FORM-TEXT with its first value. Returns it."
  (show form-text (values (apply #'ui:ui-act key-path action :run run keys))))

(defun create-op (ops class &optional (n 0))
  "The Nth :create op of a node of CLASS among OPS."
  (nth n (remove-if-not (lambda (op) (and (eq (first op) :create) (eq (third op) class)))
                        ops)))

(defun show-op (op)
  (let ((*print-pretty* nil)
        (*package* (find-package '#:harness-demos-ui-vocabulary)))
    (out "    ~S" op)))

(defun tail (op)
  "What follows the common tail (:enabled :visible :a11y) in a :create OP."
  (rest (member :a11y (fourth op) :key #'car)))

;;; 1. The new nodes on headless ----------------------------------------------

(defun desk-view (model)
  (ui:window
   (list (ui:heading "Desk" :level 1 :key "title")
         (ui:toolbar (list (ui:link "Docs" :href "https://example.org/docs"
                                           :on-click :docs :key "docs")
                           (ui:button "Info" :context-menu "ctx" :tooltip "About this page"
                                             :key "info")
                           (ui:button "Plain" :on-click :plain :key "plain"))
                     :label "Tools" :key "tools")
         (ui:progress :value (getf model :volume) :max 10 :label "Volume" :key "level")
         (ui:split (list (ui:scroll
                          (list (ui:slider "volume" :label "Volume" :value (getf model :volume)
                                                    :min 0 :max 10 :step 1
                                                    :on-change :volume :key "volume")
                                (ui:switch "dark" :label "Dark" :checked (getf model :dark)
                                  :on-change :dark :key "dark")
                                (ui:radio-group "size" '(("s" . "Small") ("l" . "Large"))
                                                :legend "Size" :value (getf model :size)
                                                :on-change :size :key "size"))
                          :label "Controls" :key "controls")
                         (ui:stack
                          (list (ui:text-input "owner" :label "Owner" :value "Ada"
                                                       :read-only t
                                                       :description "Set by the account"
                                                       :key "owner")
                                (ui:checkbox "all" :label "All files" :checked :mixed
                                                   :key "all"))
                          :key "fields"))
                   :position 40 :on-change :split :key "panes")
         (ui:status-bar (list (ui:text (format nil "menu opened on ~:[nothing~;~:*~{~A~^/~}~]"
                                               (getf model :menu))
                                       :key "status"))
                        :key "foot")
         (ui:popover (list (ui:text "Right-click Info for its menu." :key "hint"))
                     :anchor "tools" :on-close :close-tip :key "tip")
         (ui:menu "Info" (list (ui:menu-item "Mute" :on-click :mute :key "mute"))
                  :on-open :opened :key "ctx"))
   :key "main" :title "Desk"))

(defun desk-update (model message)
  (let ((message (if (consp message) message (list message))))
    (case (first message)
      (:volume (put model :volume (second message)))
      (:opened (put model :menu (second message)))
      (t model))))

(defun desk-program ()
  (make-instance 'scripted :model (list :volume 3 :dark nil :size "s" :menu nil)
                           :update #'desk-update :view #'desk-view))

(defun demo-nodes ()
  (out "A desk whose view uses the new nodes: heading, toolbar, link, progress, split,")
  (out "scroll, slider, switch, radio-group, status-bar, a popover and a context menu.")
  (with-run (run (desk-program) :name "desk")
    (show-tree run)
    (let* ((ops (headless:ui-ops run :clear t))
           (plain (create-op ops 'ui:button 1))
           (info (create-op ops 'ui:button 0))
           (owner (create-op ops 'ui:text-input))
           (menu (create-op ops 'ui:menu)))
      (out "The mount is ~D ops. Some of its :create ops: a node's props end with"
           (length ops))
      (out ":enabled :visible :a11y, as in 0.7.0.")
      (show-op (create-op ops 'ui:heading))
      (show-op (create-op ops 'ui:slider))
      (show-op (create-op ops 'ui:popover))
      (show-op plain)
      (out "The extension tail: a prop 0.8.0 adds travels after :a11y, and only when it")
      (out "is not its default. The Info button has a tooltip and a context menu, the")
      (out "Owner field is read-only with a description, the menu has :on-open.")
      (show-op info)
      (show-op owner)
      (show-op menu)
      (check (tail plain) nil "a button of 0.7.0 has no extension prop")
      (check (tail info) '((:tooltip . "About this page") (:context-menu . "ctx"))
             "the Info button's extension tail")
      (check (tail owner) '((:read-only . t) (:description . "Set by the account"))
             "the Owner field's extension tail")
      (check (tail menu) '((:on-open . :opened)) "the menu's extension tail"))
    (out "The context menu: the action :menu on Info sends the menu's :on-open with the")
    (out "key path of the node it was opened on.")
    (act run "(ui-act '(\"main\" \"tools\" \"info\") :menu :run run)"
         '("main" "tools" "info") :menu)
    (check (show "(getf (ui-model run) :menu)   ; what :on-open delivered"
                 (getf (ui:ui-model run) :menu))
           '("main" "tools" "info") "the menu's target")
    (show "(ui-ops run :clear t)" (headless:ui-ops run :clear t))
    (out "The slider reports a :change, so it is owed no op; the progress bar is.")
    (act run "(ui-act '(\"main\" \"panes\" \"controls\" \"volume\") :change :value 7 :run run)"
         '("main" "panes" "controls" "volume") :change :value 7)
    (show "(ui-ops run :clear t)" (headless:ui-ops run :clear t))
    (check (getf (ui:ui-model run) :volume) 7 "the model's volume")))

;;; 2. One selection model ------------------------------------------------------

(defun mailbox-view (model)
  (flet ((options (&rest labels)
           (loop for label in labels
                 collect (ui:option label :key (string-downcase label)))))
    (ui:window
     (list (ui:listbox (options "Inbox" "Sent" "Trash")
                       :label "Folders" :selection-mode :single
                       :selected (getf model :folder) :on-select :folder :key "folders")
           (ui:listbox (options "Work" "Home" "Later")
                       :label "Labels" :selection-mode :multiple
                       :selected (getf model :labels) :on-select :labels :key "labels"))
     :key "w" :title "Mailbox")))

(defun mailbox-update (model message)
  (case (first message)
    (:folder (put model :folder (second message)))
    (:labels (put model :labels (second message)))
    ;; the program's own choice: after a clean-up it shows the trash
    (:cleaned-up (put model :folder '("trash")))
    (t model)))

(defun mailbox-program ()
  (make-instance 'scripted :model (list :folder nil :labels nil)
                           :update #'mailbox-update :view #'mailbox-view))

(defun demo-selection ()
  (out "Two listboxes on one model: Folders is :single, Labels is :multiple. :selected")
  (out "is a list of the rows' keys; :on-select delivers the whole new list.")
  (with-run (run (mailbox-program) :name "mailbox")
    (headless:ui-ops run :clear t)
    (let ((folders '("w" "folders"))
          (*print-pretty* nil))
      (show "(ui-facts run :selection-mode)" (ui:ui-facts run :selection-mode))
      (out "A selection made by the display: someone clicks Sent.")
      (show "(ui-fire run '(\"w\" \"folders\") :select '(\"sent\"))"
            (headless:ui-fire run folders :select '("sent")))
      (headless:ui-step run)
      (check (show "(getf (ui-model run) :folder)" (getf (ui:ui-model run) :folder))
             '("sent") "the display's selection")
      (check (show "(ui-ops run :clear t)   ; the display reported it: no op is owed"
                   (headless:ui-ops run :clear t))
             nil "a reported selection is not echoed")
      (out "A selection made by the program: its update picks the trash.")
      (ui:ui-send '(:cleaned-up) run)
      (headless:ui-step run)
      (show "(ui-ops run :clear t)   ; after (ui-send '(:cleaned-up) run)"
            (headless:ui-ops run :clear t))
      (show-tree run)
      (out "The rules that judge a :select, part of (ui-event-rules):")
      (let ((*package* (find-package '#:stack-ui)))
        (dolist (rule (ui:ui-selection-rules))
          (out "    ~S" rule)))
      (out "A second key on the :single listbox is refused, whoever sends it.")
      (ui:ui-attach-view run :id "phone")
      (let* ((event (list :id 1 :handle (ui:ui-handle run folders) :event :select
                          :payload '(("inbox" "sent"))))
             (result (first (ui:ui-deliver run "phone" (list event))))
             (why (ui:ui-explain run "phone" 1)))
        (check (show "(ui-deliver run \"phone\" '((:id 1 :handle <folders> :event :select :payload ((\"inbox\" \"sent\")))))"
                     (list result))
               '((:id 1 :status :refused :reason :selection)) "a view's selection of two")
        (show "(getf (ui-explain run \"phone\" 1) :text)" (getf why :text))
        (show "(getf (ui-explain run \"phone\" 1) :because)" (getf why :because)))
      (let ((c (refusal (lambda ()
                          (ui:ui-act folders :select :value '("inbox" "sent") :run run)))))
        (out "(ui-act '(\"w\" \"folders\") :select :value '(\"inbox\" \"sent\") :run run)")
        (out "  signals ~A" (and c (report c)))
        (check (show "(ui-error-reason c)" (and c (ui:ui-error-reason c)))
               :selection "an agent's selection of two"))
      (check (show "(ui-fire run '(\"w\" \"folders\") :select '(\"inbox\" \"sent\"))   ; the display: dropped"
                   (headless:ui-fire run folders :select '("inbox" "sent")))
             nil "the display's selection of two")
      (headless:ui-step run)
      (check (show "(getf (ui-model run) :folder)   ; nothing reached the program"
                   (getf (ui:ui-model run) :folder))
             '("trash") "the model after three refusals")
      (out "Two keys on the :multiple listbox are a selection.")
      (act run "(ui-act '(\"w\" \"labels\") :select :value '(\"later\" \"work\") :run run)"
           '("w" "labels") :select :value '("later" "work"))
      (check (show "(getf (ui-model run) :labels)   ; the order is the sender's"
                   (getf (ui:ui-model run) :labels))
             '("later" "work") "the labels"))))

;;; 3. Node state across a re-parent and a restoration -----------------------

(defun files-tree ()
  "A tree whose items own their :expanded: the view keeps it, not the model."
  (ui:tree (list (ui:tree-item "src" (list (ui:tree-item "demo.lisp" nil :key "demo"))
                               :initial-expanded nil :key "src")
                 (ui:tree-item "docs" (list (ui:tree-item "ui.md" nil :key "ui"))
                               :initial-expanded t :key "docs"))
           :label "Files" :key (ui:run-key "files")))

(defun files-view (model)
  (let ((side (getf model :side))
        (files (files-tree)))
    (ui:window (list (ui:stack (and (eq side :left) (list files)) :key "left")
                     (ui:stack (and (eq side :right) (list files)) :key "right"))
               :key "w" :title "Files")))

(defun files-update (model message)
  (case (first message)
    (:move (put model :side (second message)))
    (t (put model :got (append (getf model :got) (list message))))))

(defun files-program (side)
  (make-instance 'scripted :model (list :side side :got nil)
                           :update #'files-update :view #'files-view))

(defun show-state (run path)
  (show (format nil "(ui-node-state '~S :run run)" path)
        (ui:ui-node-state path :run run)))

(defun files-path (side item)
  "The key path of ITEM of the files tree in the stack SIDE."
  (list "w" side (ui:run-key "files") item))

(defun demo-node-state ()
  (out "A tree item made with :initial-expanded: :expanded is the view's, not the")
  (out "model's. The tree has a run key, so it can move between the two stacks.")
  (let ((record nil))
    (with-run (run (files-program :left) :name "files")
      (let* ((src (first (ui:ui-find :run run :name "src")))
             (handle (ui:ui-handle run src))
             (*print-pretty* nil))
        (check (show "(node-owned-props (tree-item \"src\" ... :initial-expanded nil))"
                     (ui:node-owned-props (ui:tree-item "src" nil :initial-expanded nil)))
               '(:expanded) "the item's view-owned props")
        (check (show "(first (ui-find :run run :name \"src\"))   ; the item's key path, src below"
                     src)
               (files-path "left" "src") "the item's path")
        (check (show "(ui-facts run :owned)   ; handle 4 is src, 6 is docs"
                     (ui:ui-facts run :owned))
               (list (list :owned handle :expanded)
                     (list :owned (ui:ui-handle run (files-path "left" "docs")) :expanded))
               "the :owned facts")
        (check (show-state run src) '(:expanded nil) "the initial value")
        (show-tree run)
        (out "The view changes it: someone expands src at the display. The item has no")
        (out ":on-toggle, so no message is sent; the value goes to the display's record.")
        (show "(ui-fire run src :toggle t)" (headless:ui-fire run src :toggle t))
        (headless:ui-step run)
        (check (show-state run src) '(:expanded t) "after the toggle")
        (check (show "(getf (ui-model run) :got)   ; what the program received"
                     (getf (ui:ui-model run) :got))
               nil "no message for a view-owned prop without a handler")
        (check (show "(ui-restoration run :display)" (ui:ui-restoration run :display))
               (list (list src :expanded t)) "the display's record")
        (out "The re-parent: the model moves the tree to the right stack.")
        (ui:ui-send '(:move :right) run)
        (headless:ui-step run)
        (let ((moved (first (ui:ui-find :run run :name "src"))))
          (check (show "(first (ui-find :run run :name \"src\"))" moved)
                 (files-path "right" "src") "the item's new path")
          (check (show "(eql (ui-handle run <the new path>) (ui-handle run src))   ; src: read before the move"
                       (eql (ui:ui-handle run moved) handle))
                 t "moved by run key: the same handle")
          (check (show-state run moved) '(:expanded t) "the state under the new path")
          (check (show "(ui-facts run :owned)" (ui:ui-facts run :owned))
                 (list (list :owned handle :expanded)
                       (list :owned (ui:ui-handle run (files-path "right" "docs")) :expanded))
                 "the :owned facts stay")
          (setf record (ui:ui-restoration run :display))
          (check (show "(ui-restoration run :display)   ; the entry moved with the node"
                       record)
                 (list (list moved :expanded t)) "the record after the move")
          (show-tree run))))
    (out "The restoration: that run is stopped. A new run is started from its record;")
    (out "src is expanded by the record, docs by its :initial-expanded.")
    (with-run (run (files-program :right) :name "files-again"
                                          :restoration (list (cons :display record)))
      (let ((*print-pretty* nil))
        (out "(make-headless-ui program :restoration (list (cons :display record)))")
        (check (show-state run (files-path "right" "src")) '(:expanded t)
               "the record's value in the new run")
        (check (show-state run (files-path "right" "docs")) '(:expanded t)
               "the initial value where the record has none")
        (check (show "(ui-restoration run :display)" (ui:ui-restoration run :display))
               record "the new run's record")
        (show-tree run)))))

;;; 4. An agent on a tree and a listbox --------------------------------------

(defun mail-view (model)
  (let ((loaded (getf model :loaded))
        (filed (getf model :filed)))
    (ui:window
     (list (ui:listbox (loop for (key label) in '(("a" "a.txt") ("b" "b.txt") ("c" "c.txt"))
                             collect (ui:option label :key key :drag (list :file key)))
                       :label "Files" :selection-mode :multiple
                       :selected (getf model :picked) :on-select :picked :key "files")
           (ui:tree (list ;; lazy: the number of its rows is not known until asked
                     (ui:tree-item "Inbox"
                                   (and loaded
                                        (list (ui:tree-item "Mail 1" nil :key "mail-1")
                                              (ui:tree-item "Mail 2" nil :key "mail-2")))
                                   :total (and loaded 2)
                                   :expanded (getf model :open)
                                   :on-toggle :toggled :on-range :kids :key "inbox")
                     (ui:tree-item "Archive" nil :drag '(:folder "archive")
                                                 :on-drop '(:filed "archive")
                                                 :key "archive"))
                    :label "Folders" :selected (getf model :folder)
                    :on-select :folder :on-activate :opened :key "folders")
           (ui:text (if filed (format nil "filed ~A in archive" filed) "nothing filed")
                    :key "status"))
     :key "w" :title "Mail")))

(defun mail-update (model message)
  (let ((model (put model :got (append (getf model :got) (list message)))))
    (case (first message)
      (:picked (put model :picked (second message)))
      (:folder (put model :folder (second message)))
      (:toggled (put model :open (second message)))
      ;; the rows are asked for: they are loaded now
      (:kids (put model :loaded t))
      ;; (:filed FOLDER (:file KEY) POSITION CHILD-KEY)
      (:filed (put model :filed (second (third message))))
      (t model))))

(defun mail-program ()
  (make-instance 'scripted :model (list :got nil) :update #'mail-update :view #'mail-view))

(defun received (run expected)
  "Print the last message the program of RUN received and check it."
  (check (show "  the program received" (first (last (getf (ui:ui-model run) :got))))
         expected "the message"))

(defun demo-agent ()
  (out "A mail program: a :multiple listbox of files and a tree of folders whose Inbox")
  (out "is lazy. The agent works by key path; each action is a log record.")
  (with-run (run (mail-program) :name "mail")
    (let ((*show-log* t)
          (inbox '("w" "folders" "inbox"))
          (folders '("w" "folders")))
      (show-tree run)
      (out "Expand the lazy item: :toggle, then :range for its rows.")
      (act run "(ui-act '(\"w\" \"folders\" \"inbox\") :toggle :value t :run run)"
           inbox :toggle :value t)
      (received run '(:toggled t))
      (act run "(ui-act '(\"w\" \"folders\" \"inbox\") :range :value '(0 20) :run run)"
           inbox :range :value '(0 20))
      (received run '(:kids 0 20))
      (out "Select an item by its key path from the tree, then activate it.")
      (act run "(ui-act '(\"w\" \"folders\") :select :value '((\"inbox\" \"mail-2\")) :run run)"
           folders :select :value '(("inbox" "mail-2")))
      (received run '(:folder (("inbox" "mail-2"))))
      (act run "(ui-act '(\"w\" \"folders\") :activate :value '(\"inbox\" \"mail-2\") :run run)"
           folders :activate :value '("inbox" "mail-2"))
      (received run '(:opened ("inbox" "mail-2")))
      (out "The listbox: found by role, its rows by name, then two rows selected.")
      (let ((files (first (ui:ui-find :run run :role :listbox))))
        (check (show "(ui-find :run run :role :listbox)" (ui:ui-find :run run :role :listbox))
               '(("w" "files")) "the listbox")
        (check (show "(ui-find :run run :name \"b.txt\")" (ui:ui-find :run run :name "b.txt"))
               '(("w" "files" "b")) "a row by name")
        (act run "(ui-act '(\"w\" \"files\") :select :value '(\"b\" \"c\") :run run)"
             files :select :value '("b" "c"))
        (received run '(:picked ("b" "c"))))
      (show-tree run))))

;;; 5. A failure path: a refused drop ----------------------------------------

(defun demo-refused-drop ()
  (out "The same mail program. A file row offers a payload (:drag), the Archive item")
  (out "takes drops (:on-drop) and can be dragged itself; the status text does neither.")
  (with-run (run (mail-program) :name "mail-drops")
    (let ((archive '("w" "folders" "archive"))
          (*print-pretty* nil))
      (show "(ui-facts run :drag)" (ui:ui-facts run :drag))
      (out "A drop that is taken: the run reads the payload from the source's :drag.")
      (act run "(ui-act '(\"w\" \"folders\" \"archive\") :drop :value '((\"w\" \"files\" \"a\") :on) :run run)"
           archive :drop :value '(("w" "files" "a") :on))
      (received run '(:filed "archive" (:file "a") :on nil))
      (out "A source that is not draggable: UI-ACT signals UI-NOT-ACTIONABLE. It is handled.")
      (out "(handler-case (ui-act '(\"w\" \"folders\" \"archive\") :drop :value '((\"w\" \"status\") :on) :run run)")
      (out "  (ui-not-actionable (c) ...))")
      (let ((c (handler-case
                   (progn (ui:ui-act archive :drop :value '(("w" "status") :on) :run run)
                     nil)
                 (ui:ui-not-actionable (c) c))))
        (check (typep c 'ui:ui-error) t "ui-not-actionable is a ui-error")
        (out "  handled: ~A" (and c (report c)))
        (check (show "(ui-error-reason c)" (and c (ui:ui-error-reason c)))
               :not-draggable "the reason")
        (show "(ui-error-action c)" (and c (ui:ui-error-action c)))
        (show "(ui-error-key-path c)" (and c (ui:ui-error-key-path c))))
      (out "A node dropped on itself: the default rule refuses it with :drop. For the agent:")
      (let ((c (refusal (lambda ()
                          (ui:ui-act archive :drop :value (list archive :on) :run run)))))
        (out "(ui-act '(\"w\" \"folders\" \"archive\") :drop :value '((\"w\" \"folders\" \"archive\") :on) :run run)")
        (out "  signals ~A" (and c (report c)))
        (check (and c (ui:ui-error-reason c)) :drop "the agent's drop on itself"))
      (out "For a view, whose event names its source, with the reason explained:")
      (ui:ui-attach-view run :id "phone")
      (let* ((handle (ui:ui-handle run archive))
             (event (list :id 1 :handle handle :event :drop
                          :payload '((:folder "archive") :on nil) :source handle))
             (result (first (ui:ui-deliver run "phone" (list event))))
             (why (ui:ui-explain run "phone" 1))
             (text (ui:ui-refusal-text (getf why :reason) (getf why :because) run)))
        (check (show "(ui-deliver run \"phone\" '((:id 1 :handle <archive> :event :drop :payload ((:folder \"archive\") :on nil) :source <archive>)))"
                     (list result))
               '((:id 1 :status :refused :reason :drop)) "the view's drop on itself")
        (show "(getf (ui-explain run \"phone\" 1) :because)" (getf why :because))
        (check (show "(ui-refusal-text :drop <because> run)" text)
               "drop: w/folders/archive is not dropped on itself" "the refusal text")
        (check (getf why :text) text "ui-explain's :text is ui-refusal-text"))
      (headless:ui-step run)
      (check (show "(length (getf (ui-model run) :got))   ; only the drop that was taken"
                   (length (getf (ui:ui-model run) :got)))
             1 "the refused drops sent nothing")
      (progn
        (out "(ui-tree-text (ui-tree :run run :root '(\"w\" \"status\")))")
        (show-text (ui:ui-tree-text (ui:ui-tree :run run :root '("w" "status"))))))))

;;; 6. canvas-protocol 0.9.0 on its own --------------------------------------

(defun show-html (form-text component)
  (out "~A" form-text)
  (out "  => ~A" (canvas:to-html component)))

(defun demo-canvas ()
  (out "The components ui-protocol's nodes are made of, as canvas components: TO-HTML")
  (out "serializes what RENDER answers. No run and no backend.")
  (show-html "(to-html (radio-group \"size\" '((\"s\" . \"Small\") (\"l\" . \"Large\")) :legend \"Size\" :value \"l\"
                      :description \"Pick one\" :error (field-error \"size\" \"Large is out of stock\")))"
             (canvas:radio-group "size" '(("s" . "Small") ("l" . "Large"))
                                 :legend "Size" :value "l" :description "Pick one"
                                 :error (canvas:field-error "size" "Large is out of stock")))
  (let ((mixed (canvas:checkbox "all" :label "All files" :checked :mixed)))
    (show-html "(to-html (checkbox \"all\" :label \"All files\" :checked :mixed))" mixed)
    (check (and (search "aria-checked=\"mixed\"" (canvas:to-html mixed)) t) t
           "the mixed checkbox says so"))
  (show-html "(to-html (tree (list (tree-item \"src\" :open t :children (list (tree-item \"demo.lisp\" :selected t)))
                     (tree-item \"README.md\"))
               :label \"Files\"))"
             (canvas:tree (list (canvas:tree-item
                                 "src" :open t
                                 :children (list (canvas:tree-item "demo.lisp" :selected t)))
                                (canvas:tree-item "README.md"))
                          :label "Files"))
  (show-html "(to-html (slider \"zoom\" :label \"Zoom\" :min 50 :max 200 :step 10 :value 100))"
             (canvas:slider "zoom" :label "Zoom" :min 50 :max 200 :step 10 :value 100))
  (show-html "(to-html (progress :value 3 :max 10 :label \"Upload\"))"
             (canvas:progress :value 3 :max 10 :label "Upload"))
  (out "A failure path: a slider whose :min is above its :max is a CANVAS-ERROR.")
  (out "(handler-case (to-html (slider \"zoom\" :label \"Zoom\" :min 200 :max 50))")
  (out "  (canvas-error (c) ...))")
  (let ((c (handler-case
               (progn (canvas:to-html (canvas:slider "zoom" :label "Zoom" :min 200 :max 50))
                 nil)
             (canvas:canvas-error (c) c))))
    (check (typep c 'canvas:canvas-error) t "canvas-error is signalled")
    (out "  handled: ~A" (and c (report c)))))

;;; Entry point --------------------------------------------------------------

;;; 7. Where a drop comes from, and a text dropped on a window (0.23.0) ------

(defparameter +pinned-stays+
  '(logic:rule (:refused ?e 45 :pinned) :- (:drop ?e ?source ?position) (:handler ?source :drop))
  "This program's rule about drops: what takes drops itself is pinned and is not moved.")

(defun drops-view (model)
  (declare (ignore model))
  (ui:window (list (ui:button "Note" :key "note" :drag '(:note 1))
                   (ui:button "Folder" :key "folder" :drag '(:folder 1) :on-drop :into-folder)
                   (ui:stack nil :key "desk" :on-drop :onto-desk))
             :key "w" :title "Desk" :on-drop-text :pasted))

(defun drops-program ()
  (make-instance 'scripted :model '() :view #'drops-view
                           :update (lambda (model message)
                                     ;; the text is another program's: only its length is kept
                                     (cons (if (eq (first message) :pasted)
                                               (list :pasted (length (second message)))
                                               message)
                                           model))))

(defun person-drops (run source payload)
  "What a backend does when a person drops PAYLOAD on the desk. -> was it taken?"
  (let ((ui:*ui-drop-source* (and source (ui:ui-handle run (list "w" source)))))
    (and (headless:ui-fire run '("w" "desk") :drop payload :on nil) t)))

(defun demo-drop-sources ()
  (with-run (run (drops-program) :name "drops"
                                 :event-rules (append (ui:ui-event-rules) (list +pinned-stays+)))
    (let ((*package* (find-package '#:harness-demos-ui-vocabulary)))
      (out "The program's rule: ~(~{~S~^ ~}~)" (rest +pinned-stays+)))
    (check (show "the person drops the note, the backend names its handle"
                 (person-drops run "note" '(:note 1)))
           t "a drop the rule allows")
    (check (show "the person drops the folder" (person-drops run "folder" '(:folder 1)))
           nil "the rule judges the person's own drop")
    (check (show "a backend that does not name the source" (person-drops run nil '(:folder 1)))
           nil "a drop from nowhere does not pass the rule by")
    (ui:ui-attach-view run :id "phone")
    (ui:ui-deliver run "phone"
                   (list (list :id 1 :handle (ui:ui-handle run '("w" "desk")) :event :drop
                               :payload '((:folder 1) :on nil))))
    (check (show "(getf (ui-explain run \"phone\" 1) :text)"
                 (getf (ui:ui-explain run "phone" 1) :text))
           "drop: the program has rules about drops, and the source of this one is not known"
           "a view that names no source")
    (out "A text from another program, dropped on the window (:on-drop-text):")
    (headless:ui-fire run '("w") :drop-text "some text")
    (out "One that is too long is refused whole, and the program is told:")
    (let ((told nil))
      (handler-bind ((ui:ui-backend-warning (lambda (w)
                                              (setf told (princ-to-string w))
                                              (muffle-warning w))))
        (headless:ui-fire run '("w") :drop-text
                          (make-string (1+ ui:+ui-dropped-text-limit+) :initial-element #\x))
        (headless:ui-step run))
      (check (and (show "the ui-backend-warning" told) t) t "the warning"))
    (check (show "(ui-model run)" (ui:ui-model run))
           '((:pasted 9) (:onto-desk (:note 1) :on nil)) "what reached the program")))

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "ui-protocol ~A (ui-protocol/headless), canvas-protocol ~A, logic-protocol ~A, log-protocol ~A"
       (system-version "ui-protocol") (system-version "canvas-protocol")
       (system-version "logic-protocol") (system-version "log-protocol"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  (with-demo-log ()
    (section "1. The new nodes on headless" (demo-nodes))
    (section "2. One selection model" (demo-selection))
    (section "3. Node state across a re-parent and a restoration" (demo-node-state))
    (section "4. An agent on a tree and a listbox" (demo-agent))
    (section "5. A failure path: a refused drop" (demo-refused-drop))
    (section "6. canvas-protocol 0.9.0 on its own" (demo-canvas))
    (section "7. Where a drop comes from, and a text dropped on a window" (demo-drop-sources)))
  (out "~%== Summary ==")
  (out "~D self-check~:P, ~D mismatch~:*~[es~;~:;es~]; ~D section~:P stopped~@[: ~{~A~^, ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
