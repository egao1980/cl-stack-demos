(in-package #:harness-demos-ui-layout)

;;;; 10. A mail program whose panes are arranged by rules (ui-layout 0.5.0).
;;;; Section 10 prints it and film.lisp draws it.

;;; The program ------------------------------------------------------------------

(defparameter *mail-rules*
  (layout-rules
   :breakpoints '((:width (narrow 0) (medium 560 24) (wide 900 24)))
   :rules '((rule (:apply columns) :- (:width wide))
            (rule (:apply rail) :- (:width medium))
            (rule (:apply bar) :- (:width narrow))
            ;; a narrow window has room for the list or the letter
            (rule (:reading) :- (:open ?mail))
            (rule (:shown "letter") :- (:reading))
            (rule (:shown "list") :- (not (:reading)))
            (rule (:apply alone ?pane) :- (:width narrow) (:content ?pane) (:shown ?pane))
            (rule (:apply gone ?pane) :- (:width narrow) (:content ?pane) (not (:shown ?pane)))
            ;; the person has pinned a pane at a width
            (rule (:apply pinned ?pane ?width) :- (:pin ?pane ?width)))
   :constraints
   (let ((side-by-side '((= (left "folders") 0)
                         (= (left "list") (+ (right "folders") 8))
                         (= (left "letter") (+ (right "list") 8))
                         (= (right "letter") (width :self))
                         (= (top "folders") 0) (= (bottom "folders") (height :self))
                         (= (top "list") 0) (= (bottom "list") (height :self))
                         (= (top "letter") 0) (= (bottom "letter") (height :self)))))
     `((columns ,@side-by-side
                (:constraint folders-names (= (width "folders") 180) :strength :weak)
                (:constraint list-wish (= (width "list") 280) :strength :weak)
                (:constraint letter-room (>= (width "letter") 360)))
       (rail ,@side-by-side
             (:constraint folders-icons (= (width "folders") 56) :strength :weak)
             (:constraint list-least (>= (width "list") 200))
             (:constraint list-least-wish (= (width "list") 200) :strength :weak)
             (:constraint letter-least (>= (width "letter") 296)))
       (bar (= (left "folders") 0) (= (width "folders") (width :self))
            (= (height "folders") 48) (= (bottom "folders") (height :self)))
       ((alone ?pane)
        (= (left ?pane) 0) (= (width ?pane) (width :self))
        (= (top ?pane) 0) (= (bottom ?pane) (- (top "folders") 8)))
       ((gone ?pane)
        (= (left ?pane) 0) (= (top ?pane) 0) (= (width ?pane) 0) (= (height ?pane) 0))
       ((pinned ?pane ?width)
        (= (width ?pane) ?width)))))
  "Which constraints hold for the panes \"folders\", \"list\" and \"letter\".")

(defclass mail () ()
  (:documentation "The model is a plist: the letter that is OPEN or NIL, the PINS
((PANE WIDTH) ...), and the RULES of the panes, an element of a constraint list."))

(defmethod ui:ui-init ((program mail))
  (list :open nil :pins '() :rules *mail-rules*))

(defmethod ui:ui-update ((program mail) model message)
  (destructuring-bind (what value) message
    (list* what value model)))

(defun mail-facts (model)
  "What the rules are told of MODEL."
  (append '((:content "list") (:content "letter"))
          (when (getf model :open)
            `((:open ,(getf model :open))))
          (loop for pin in (getf model :pins) collect (cons :pin pin))))

(defun with-parts (element &rest parts)
  "The rules ELEMENT with PARTS (:facts, :rules ...) in place of its own."
  ;; of a keyword given twice the first counts
  (apply #'layout-rules (append parts (rest element))))

(defmethod ui:ui-view ((program mail) model)
  (list (ui:window
         (list (constrained (list (ui:text "Folders" :key "folders")
                                  (ui:text "Mails" :key "list")
                                  (ui:text (or (getf model :open) "") :key "letter"))
                            :key "panes"
                            :constraints (list (with-parts (getf model :rules) :facts (mail-facts model)))))
         :key "mail" :title "Mail")))

(defclass open-mail (mail) ()
  (:documentation "One in which an agent may change the rules."))

(defmethod layout-change-message ((program open-mail) key-path constraints)
  (when (and (equal key-path '("mail" "panes")) (= (length constraints) 1))
    (list :rules (first constraints))))

;;; The display ------------------------------------------------------------------

(defun shown-constraints (run)
  (getf (ui:ui-node-props '("mail" "panes") :run run) :constraints))

(defun show-panes (run width height &optional session)
  "What a display does: the panes of RUN at WIDTH by HEIGHT, as a session. SESSION
is the one before; its layout knows which class of width the window was in."
  (headless:ui-step run)
  (let ((constraints (shown-constraints run)))
    (cond ((null session)
           (make-layout-session
            (make-layout :children '("folders" "list" "letter") :constraints constraints
                         :width width :height height)))
          ((equal constraints (layout-constraints (layout-session-layout session)))
           (layout-resize session width height)
           session)
          (t (make-layout-session
              (layout-with (layout-session-layout session)
                           :constraints constraints :width width :height height))))))

(defun arrangement (layout)
  "The arrangement whose constraints are in LAYOUT."
  (find :applies '(columns rail bar)
        :key (lambda (set) (getf (layout-why layout (list :apply set)) :status))))

(defun agent-rules (constraints)
  "CONSTRAINTS, one element of rules, with a rule and a set of the agent's: a wide
window whose letter is not open gives the list the room."
  (destructuring-bind (element) constraints
    (let ((parts (rest element)))
      (list (with-parts element
              :rules (append (getf parts :rules)
                             '((rule (:apply broad-list) :- (:width wide) (not (:reading)))))
              :constraints (append (getf parts :constraints)
                                   '((broad-list
                                      (:constraint list-broad (= (width "list") 440)
                                       :strength :medium)))))))))

;;; Section 10 -------------------------------------------------------------------

(defun rectangles-at (run width session)
  "-> the session at WIDTH, solved, and what moved."
  (let ((session (show-panes run width 600 session)))
    (values session (update-layout session))))

(defun widths-table (run session widths expected)
  "Take the window through WIDTHS. -> the last session."
  (out "  width   arrangement   folders           list              letter")
  (loop for width in widths
        for arrangement in expected
        do (setf session (rectangles-at run width session))
           (out "  ~5D   ~11A~{   ~15A~}" width
                (text (check (arrangement (layout-session-layout session)) arrangement
                             (format nil "the arrangement at ~D" width)))
                (loop for (nil . rectangle) in (layout-session-rectangles session)
                      collect (format nil "~{~A~^ ~}" rectangle))))
  session)

(defun demo-crossings (run)
  "Down through both breakpoints. -> the session."
  (out "The program's view has one constrained node with one list of constraints: rules~%that say which of six named sets apply. The window narrows:")
  (let ((session (widths-table run nil '(1100 900 899 560 559 400)
                               '(columns columns rail rail bar bar))))
    (out "A letter is opened. The program knows of no arrangement, it states a fact:")
    (ui:ui-send '(:open "Rent") run)
    (setf session (widths-table run session '(400) '(bar)))
    (check (rest (assoc "list" (layout-session-rectangles session) :test #'equal))
           '(0 0 0 0) "the list is gone")
    session))

(defun demo-settling (run session)
  (out "~%An edge that trembles on the breakpoint 560. The class medium is entered 24 later~%than it is left, so the panes change once:")
  (widths-table run session '(558 561 559 562 583 584 561 559)
                '(bar bar bar bar bar rail rail bar)))

(defun demo-why (session)
  (let ((layout (layout-session-layout session)))
    (out "~%Why a constraint is there, and why one is not:")
    (out "(layout-why-text layout '|GONE.list-2|)")
    (let ((id (find "GONE.list-2" (mapcar #'second (layout-ruled-constraints layout))
                    :key #'symbol-name :test #'equal)))
      (show-text (layout-why-text layout id))
      (check (getf (layout-why layout id) :status) :applies "the list is gone by a rule"))
    (out "(layout-why-text layout '(:apply columns))")
    (show-text (layout-why-text layout '(:apply columns)))
    (check (getf (layout-why layout '(:apply columns)) :status) :absent "no columns")))

(defun demo-pinned (run session)
  (out "~%The person pins the folders at 220, and the window is 640 wide:")
  (ui:ui-send '(:pins (("folders" 220))) run)
  (setf session (show-panes run 640 600 session))
  (handler-bind ((layout-infeasible
                   (lambda (c)
                     (show-text (princ-to-string c))
                     (let ((report (layout-infeasible-report c)))
                       (check (and (search "pinned" (string-downcase (layout-report-text report))) t)
                              t "the report names the rule of the pin")
                       (continue c)))))
    (check (nth-value 1 (update-layout session)) :infeasible "no room for the pin"))
  (out "A display goes on with the rectangles it has. At 924 there is room:")
  (widths-table run session '(924) '(columns))
  (ui:ui-send '(:pins ()) run))

(defun demo-agent (run closed-run)
  (out "~%An agent reads the rules as data, adds a rule and a set, and sends them back:")
  (ui:ui-send '(:open nil) run)
  (headless:ui-step run)
  (let* ((before (shown-constraints run))
         (after (agent-rules before))
         (session (widths-table run nil '(1100) '(columns))))
    (flet ((rules (constraints) (getf (rest (first constraints)) :rules)))
      (out "its rules:")
      (show-lines (rules before))
      (out "the agent's:")
      (show-lines (nthcdr (length (rules before)) (rules after)))
      (show "(agent-change-constraints '(\"mail\" \"panes\") rules :run run)"
            (check (agent-change-constraints '("mail" "panes") after :run run) t "sent"))
      (setf session (widths-table run session '(1100 700) '(columns rail)))
      (check (rules (shown-constraints run)) (rules after) "the program has the agent's rule"))
    (ui:ui-send '(:open "Rent") run)
    (out "With a letter open the agent's rule does not apply:")
    (widths-table run session '(1100) '(columns))
    (flet ((refused (run constraints)
             (handler-case (agent-change-constraints '("mail" "panes") constraints :run run)
               (layout-syntax-error (c) (layout-syntax-error-reason c))
               (ui:ui-not-actionable (c) (ui:ui-error-reason c)))))
      (out "What is refused, and nothing is changed:")
      (show "a rule that says what the width is, which it reads"
            (check (refused run '((:rules :rules ((rule (:width wide) :- (:open ?mail))))))
                   :rule "a rule may not set the width"))
      (show "a program that takes no change of its layout"
            (check (refused closed-run after) :program "the program has no message for it")))))

(defun demo-rules ()
  (let ((run (headless:make-headless-ui (make-instance 'open-mail)
                                        :agent-access :act :name "mail-demo"))
        (closed-run (headless:make-headless-ui (make-instance 'mail)
                                               :agent-access :act :name "mail-demo-closed")))
    (unwind-protect
         (let ((session (demo-crossings run)))
           (setf session (demo-settling run session))
           (demo-why session)
           (demo-pinned run session)
           (demo-agent run closed-run))
      (ui:ui-stop run)
      (ui:ui-stop closed-run))))
