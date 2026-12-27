;;;; ui-backend-webview 0.8.0: an agent edits a letter beside the person who writes
;;;; it, and the layout follows the width. The driver is page.lisp's.

(in-package #:harness-demos-ui-webview/page)

;;; The program ----------------------------------------------------------------

(defclass letter () ()
  (:documentation "The model is a plist: :LETTER and :TO are the texts, :WIDE says whether the facts are beside the letter."))

(defparameter *beside*
  '((= (left "to") 0) (= (top "to") 0) (= (right "to") (- (left "send") 8))
    (= (bottom "send") (bottom "to")) (= (right "send") (- (left "facts") 24))
    (= (left "letter") 0) (= (right "letter") (right "send")) (= (top "letter") (+ (bottom "to") 8))
    (= (left "pin") 0) (= (right "pin") (right "send")) (= (top "pin") (+ (bottom "letter") 8))
    (= (top "facts") 0) (= (right "facts") (width :self)) (= (width "facts") 260)))

(defparameter *below*
  '((= (left "to") 0) (= (top "to") 0) (= (right "to") (- (left "send") 8))
    (= (bottom "send") (bottom "to")) (= (right "send") (width :self))
    (= (left "letter") 0) (= (right "letter") (width :self)) (= (top "letter") (+ (bottom "to") 8))
    (= (left "pin") 0) (= (right "pin") (width :self)) (= (top "pin") (+ (bottom "letter") 8))
    (= (left "facts") 0) (= (right "facts") (width :self)) (= (top "facts") (+ (bottom "pin") 16))))

(defmethod ui:ui-init ((app letter))
  (list :caption "A letter" :letter "" :to "" :wide t))

(defmethod ui:ui-update ((app letter) model message)
  (destructuring-bind (what . more) message
    (ecase what
      (:caption (list* :caption (first more) model))
      (:width (list* :wide (>= (or (second more) 0) 640) model))
      ((:letter :to) (list* :last message what (first more) model))
      ((:pin :send) model))))

(defmethod ui:ui-subscriptions ((app letter) model)
  (declare (ignore model))
  (list (ui:view-fact (layout:layout-fact-name '("main" "form") :width) '(:width))))

(defmethod ui:ui-view ((app letter) model)
  (ui:window
   (list
    (ui:heading (getf model :caption) :level 3 :key "caption")
    (layout:constrained
     (list (ui:text-input "to" :label "To" :value (getf model :to) :on-change '(:to) :key "to")
           (ui:button "Send" :on-click '(:send) :key "send")
           (ui:textarea "letter" :label "Letter" :value (getf model :letter) :on-change '(:letter) :key "letter")
           (ui:text-input "pin" :label "PIN" :on-change '(:pin) :a11y '(:secret t :label "PIN") :key "pin")
           (ui:kv-list '(("Name" "Ada Lovelace") ("City" "London") ("Since" "1843")) :key "facts"))
     :key "form"
     :constraints (if (getf model :wide) *beside* *below*)))
   :title "Letter" :key "main"))

;;; The person and the agent ---------------------------------------------------

(defun type-text (text)
  (loop for char across text
        do (dolist (type '("keyDown" "keyUp"))
             (browser:cdp-call *browser* "Input.dispatchKeyEvent"
                               (append (list :type type :key (string char))
                                       (when (string= type "keyDown") (list :text (string char))))))
           (picture 0.09)))

(defun field (key)
  (format nil "~A textarea, ~:*~A input" (node "form" key)))

(defun told (key)
  "What the agent reads of the field KEY."
  (let ((node (ui:ui-tree :run *run* :root (list "main" "form" key))))
    (loop for name in '(:value :caret :selection :actions)
          when (getf node name) collect name and collect (getf node name))))

(defun agent-reads (key)
  (format t "~&    the agent reads ~S~%" (told key)))

(defun agent (key action value)
  (format t "~&    the agent: ~S ~S~%" action value)
  (ui:ui-act (list "main" "form" key) action :value value :run *run*)
  (picture 0.4))

(defun place (key)
  "(left top) of the child KEY of the form in the page."
  (js "(function () { var a = document.querySelector('~A').getBoundingClientRect(), b = document.querySelector('~A').getBoundingClientRect(); return Math.round(a.left - b.left) + ' ' + Math.round(a.top - b.top); })()"
      (node "form" key) (node "form")))

(defun widen (from to)
  "The window goes from one width to another."
  (loop with step = (if (< from to) 20 -20)
        for width = from then (+ width step)
        do (size-page width 600)
           (sleep 0.05)
           (picture 0.05)
        until (= width to)))

(defun editing-steps ()
  (step-by-step
    ("The person writes. The agent reads where the caret is"
     (equal "Dear ," (model :letter))
     (click (field "letter"))
     (type-text "Dear ,")
     (press "ArrowLeft" 37)
     (wait-until (lambda () (eql 5 (getf (told "letter") :caret))))
     (agent-reads "letter"))
    ("The agent puts the name in, at the caret"
     (equal "Dear Ada," (model :letter))
     (agent "letter" :insert-text "Ada"))
    ("One undo by the person takes it back"
     (equal "Dear ," (model :letter))
     (press "z" 90 :modifiers 2))
    ("A letter typed after the agent has read is not lost"
     (equal "Dear dr Ada," (model :letter))
     (agent-reads "letter")
     (type-text "dr ")
     (agent "letter" :insert-text "Ada"))
    ("The agent selects, the person types over it"
     (equal "Dear Dr Ada," (model :letter))
     (agent "letter" :select-text '(5 6))
     (agent-reads "letter")
     (picture 0.6)
     (type-text "D"))
    ("Both at once: the person fills in To, the agent goes on with the letter"
     (and (equal "Ada Lovelace" (model :to))
          (equal "Dear Dr Ada, your notes on the engine are splendid." (model :letter))
          (js "document.activeElement.matches('~A')" (field "to")))
     (click (field "to"))
     (agent "letter" :select-text '(12 12))
     (loop for char across "Ada Lovelace"
           for word in '(" your" " notes" " on" " the" " engine" " are" " splendid." nil nil nil nil nil)
           do (type-text (string char))
              (when word (ui:ui-act '("main" "form" "letter") :insert-text :value word :run *run*))))
    ("Of a secret field the agent is told no text, no caret and no length"
     (equal '(:actions (:change :focus :insert-text)) (told "pin"))
     (click (field "pin"))
     (type-text "1843")
     (agent-reads "pin"))
    ("A narrow window: the facts go below the letter"
     (and (not (model :wide)) (eql 0 (search "0 " (place "facts"))))
     (widen 960 480))
    ("And back beside it"
     (and (model :wide) (search " 0" (place "facts")))
     (widen 480 960))))

(defun run-editing (&key frames)
  "A person and an agent write a letter. -> true when every step did what it says."
  (use-program (make-instance 'letter) #'editing-steps :frames frames :height 600 :agent-access :act))
