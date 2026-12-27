;;;; An agent edits a text field beside the person who types in it (ui-backend-tui
;;;; 0.6.0). The agent reads :caret and :selection in the tree and acts with
;;;; :select-text and :insert-text; the person has the keyboard, and Ctrl+z.
;;;; The demo and the recorder play the same script.

(in-package #:harness-demos-ui-tui)

(defclass invitation () ()
  (:documentation "The model is a plist: the text of the note and a door code."))

(defmethod ui:ui-init ((program invitation))
  (list :note "" :code ""))

(defmethod ui:ui-update ((program invitation) model message)
  (destructuring-bind (name value) message
    (let ((model (copy-list model)))
      (setf (getf model name) value)
      model)))

(defmethod ui:ui-view ((program invitation) model)
  (ui:window (list (ui:text-input "note" :key "note" :label "Note" :value (getf model :note)
                                         :on-change :note)
                   (ui:text-input "code" :key "code" :label "Door code" :value (getf model :code)
                                         :a11y '(:secret t) :on-change :code))
             :key "main" :title "Invitation"))

(defun start-invitation ()
  (start (make-instance 'invitation) :cols 60 :rows 6 :agent-access :act))

(defun note-node (run)
  (ui:ui-tree :run run :root '("main" "note")))

(defun agent-act (run key action value)
  "The agent acts on the field KEY; the batch runs."
  (ui:ui-act (list "main" key) action :value value :run run)
  (ui:ui-run-step run))

(defun agent-selects (run word)
  "The agent reads the note and selects WORD in it."
  (let ((start (search word (getf (note-node run) :value))))
    (agent-act run "note" :select-text (list start (+ start (length word))))))

(defun play-invitation (run stage)
  "Play the script on RUN; call STAGE with a line that says what was done, after it."
  (flet ((stage (control &rest arguments)
           (funcall stage (apply #'format nil control arguments))))
    (stage "An empty note")
    (loop for word in '("Meet " "Zoe 🎉 " "on " "Monday")
          for typed = word then (concatenate 'string typed word)
          do (type-text run word)
             (stage "The person types: ~a" typed))
    (agent-selects run "Monday")
    (stage "The agent selects the word Monday")
    (agent-act run "note" :insert-text "Friday evening")
    (stage "The agent inserts: Friday evening")
    (press run :z :modifiers '(:ctrl))
    (stage "The person presses Ctrl+z once: the whole insert is undone")
    (press run :y :modifiers '(:ctrl))
    (stage "Ctrl+y: they agree, it is Friday evening")
    (press run :end)
    (let ((caret (getf (note-node run) :caret)))
      (stage "The person goes to the end; the agent reads the caret: ~d" caret))
    (type-text run "!")
    (stage "Before the agent acts, the person types one more character: !")
    (agent-act run "note" :insert-text " Bring cake.")
    (stage "The agent inserts at the caret as it is now: the ! stays")
    (press run :tab)
    (type-text run "4711")
    (stage "The person types a door code. The agent is told no text, caret or length")))

(defun demo-pair ()
  (with-quiet-log ()
    (let ((run (start-invitation)))
      (play-invitation run
                       (lambda (label)
                         (let ((node (note-node run)))
                           (out "~%  ~a~%" label)
                           (out "    the agent reads: ~s~%"
                                (list :value (getf node :value) :caret (getf node :caret)
                                      :selection (getf node :selection)))
                           (show-screen (trim-screen (uit:ui-tui-screen run))))))
      (check (getf (note-node run) :value) "Meet Zoe 🎉 on Friday evening! Bring cake."
             "both hands are in the note")
      (let ((code (ui:ui-tree :run run :root '("main" "code"))))
        (check (show "the door code in the agent's tree"
                     (list :value (getf code :value) :caret (getf code :caret :none)
                           :actions (getf code :actions)))
               '(:value :redacted :caret :none :actions (:change :focus :insert-text))
               "the secret field"))
      (out "  A failure path: a selection in the secret field would tell its length.~%")
      (handler-bind ((ui:ui-not-actionable
                       (lambda (c)
                         (check (show "(ui-act '(\"main\" \"code\") :select-text :value '(0 2)) signals"
                                      (type-of c))
                                'ui:ui-not-actionable "the refusal")
                         (invoke-restart (find-restart 'ui:skip-action c)))))
        (ui:ui-act '("main" "code") :select-text :value '(0 2) :run run))
      (ui:ui-stop run))))
