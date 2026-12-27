;;;; An agent asks to run commands that delete; a person answers at the keyboard
;;;; (ui-backend-tui 0.8.1). The question is the approval alert of
;;;; ui-protocol/commands. The demo and the recorder play the same script.

(in-package #:harness-demos-ui-tui)

(policy:defpolicy can-delete ()
  (ask :id "always"))

(command:define-command-group folders () (:label "Folders"))

(command:define-command delete-folder ((name string))
  (:documentation "Delete a folder") (:groups folders) (:effect :destructive)
  (:enabled-when (policy can-delete)))

(defstruct (shelf (:conc-name shelf-))
  (folders '("build" "photos" "letters")) (note "") commands)

(defmethod command:context-facts ((model shelf))
  `((folders ,(length (shelf-folders model)))))

(defmethod command:context-groups ((model shelf)) '(folders))

(defmethod cmd:model-command-state ((model shelf)) (shelf-commands model))

(defmethod cmd:model-with-command-state ((model shelf) state)
  (let ((new (copy-shelf model)))
    (setf (shelf-commands new) state)
    new))

(defclass housekeeping (cmd:command-program) ())

(defmethod ui:ui-init ((program housekeeping)) (make-shelf))

(defmethod ui:ui-view ((program housekeeping) model)
  (ui:window (list* (ui:text (format nil "Folders: ~{~a~^, ~}" (shelf-folders model)) :key "folders")
                    (ui:text-input "note" :key "note" :label "Note" :value (shelf-note model)
                                          :on-change '(:note))
                    (cmd:command-surfaces model))
             :key "main" :title "Housekeeping"))

(defmethod ui:ui-update ((program housekeeping) model message)
  (let ((new (copy-shelf model)))
    (ecase (first message)
      (delete-folder (setf (shelf-folders new)
                           (remove (getf (rest message) :name) (shelf-folders model)
                                   :test #'string=)))
      (:note (setf (shelf-note new) (second message))))
    new))

(defun start-housekeeping ()
  (start (make-instance 'housekeeping) :cols 60 :rows 14 :agent-access :act))

(defun bo-asks (run folder)
  "The agent Bo wants to delete FOLDER -> what it is told."
  (let ((ui:*ui-agent* "Bo"))
    (getf (cmd:ui-run-command (list 'delete-folder :name folder) :run run) :status)))

(defun play-approvals (run stage)
  "Play the script on RUN; call STAGE with a line that says what was done, after it."
  (flet ((stage (label) (funcall stage label)))
    (stage "Three folders")
    (bo-asks run "build")
    (stage "The agent Bo asks to delete build. The safe answer is chosen")
    (press run :tab)
    (stage "The person presses Tab: the mark and the colours move to Run")
    (press run :tab :modifiers '(:shift))
    (stage "Shift+Tab: back to Do not run")
    (bo-asks run "photos")
    (stage "Bo asks for photos too. That question waits, nothing moves here")
    (press run :arrow-right)
    (stage "The person decides: build may go")
    (press run :enter)
    (stage "Enter: build is gone. The next question starts at Do not run again")
    (press run :enter)
    (stage "One Enter more keeps the photos")))

(defun choice-row (run)
  "The row of the answers, without the box; NIL when nothing is asked."
  (let ((row (find-if (lambda (row) (search "[ Run ]" row)) (uit:ui-tui-screen run))))
    (and row (string-trim "│ " (subseq row (position #\│ row))))))

(defun folders-row (run)
  (find-if (lambda (row) (search "Folders:" row)) (uit:ui-tui-screen run)))

(defun demo-approvals ()
  (with-quiet-log ()
    (let ((run (start-housekeeping))
          (rows '()))
      (play-approvals run (lambda (label)
                            (push (choice-row run) rows)
                            (out "~%  ~a~%" label)
                            (show-screen (trim-screen (uit:ui-tui-screen run)))))
      (let ((safe "> [ Do not run ]   [ Run ]")
            (moved "[ Do not run ] > [ Run ]"))
        (check (reverse rows) (list nil safe moved safe safe moved safe nil) "the chosen answer"))
      (check (folders-row run) "Folders: photos, letters" "what is left")
      (out "~%  Two equal questions need two answers:~%")
      (bo-asks run "letters")
      (bo-asks run "letters")
      (press run :tab)
      (press run :enter)
      (check (show "the second one, after a yes to the first" (choice-row run))
             "> [ Do not run ]   [ Run ]" "the equal question")
      (press run :enter)
      (ui:ui-stop run))))

(defun demo-whole-characters ()
  "An emoji of several code points is one character in a field (tui-protocol 0.12.0)."
  (with-quiet-log ()
    (let ((run (start-housekeeping)))
      (flet ((note () (getf (ui:ui-tree :run run :root '("main" "note")) :value)))
        (type-text run "ok 👍🏽👨‍👩‍👧🇩🇪")
        (out "  typed: ok, a thumb with a skin tone, a family, a flag: ~d code points~%"
             (length (note)))
        (loop for expected in '("ok 👍🏽👨‍👩‍👧" "ok 👍🏽" "ok ")
              do (press run :backspace)
                 (check (note) expected "one Backspace")
                 (out "    Backspace => ~a~%" (note)))
        (type-text run "👍🏽")
        (press run :arrow-left)
        (type-text run "x")
        (out "  ArrowLeft goes over the whole thumb; then x => ~a~%"
             (check (note) "ok x👍🏽" "ArrowLeft")))
      (ui:ui-stop run))))
