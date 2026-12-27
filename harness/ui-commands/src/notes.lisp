;;;; The program: a list of notes whose commands are declared once. The view names
;;;; commands and not what they need; the buttons, the palette, the forms and the
;;;; agent's list all come from the declarations.

(in-package #:harness-demos-ui-commands)

;;; The rules ------------------------------------------------------------------------

(policy:defpolicy can-edit ()
  (forbid :id "locked" :when (mode "locked") :feedback "The notes are locked")
  (permit :id "else"))

(policy:defpolicy can-purge ()
  (forbid :id "locked" :when (mode "locked") :feedback "The notes are locked")
  (forbid :id "empty" :when (notes 0) :feedback "There is nothing to delete")
  (ask :id "else"))

;;; The commands ---------------------------------------------------------------------

(command:define-command-group notes () (:label "Notes"))

(command:define-command add-note
    ((title string :min-length 1 :description "What to remember")
     (urgent boolean :default nil))
  (:documentation "Add a note") (:groups notes) (:shortcut "F2")
  (:enabled-when (policy can-edit)))

(command:define-command purge-notes ()
  (:documentation "Delete every note") (:groups notes) (:effect :destructive)
  (:enabled-when (policy can-purge)))

(command:define-command lock-notes ()
  (:documentation "Nobody changes the notes") (:groups notes)
  (:enabled-when (policy can-edit)))

(command:define-command unlock-notes ((pin string :annotations (:ui (:secret t))))
  (:documentation "Change them again") (:groups notes))

;;; The model ------------------------------------------------------------------------

(defstruct (model (:conc-name model-))
  (mode "open") (notes '()) (by "") commands)

(defmethod command:context-facts ((model model))
  `((mode ,(model-mode model)) (notes ,(length (model-notes model)))))

(defmethod command:context-groups ((model model)) '(notes))

(defmethod cmd:model-command-state ((model model)) (model-commands model))

(defmethod cmd:model-with-command-state ((model model) state)
  (let ((new (copy-model model)))
    (setf (model-commands new) state)
    new))

;;; The program ----------------------------------------------------------------------

(defclass notes (cmd:command-program) ()
  (:default-initargs :surfaces-at '("main")))

(defmethod ui:ui-init ((program notes))
  (make-model))

(defmethod ui:ui-view ((program notes) model)
  (ui:window (list* (ui:text (format nil "~d note~:p, ~a~@[   last change: ~a~]"
                                     (length (model-notes model)) (model-mode model)
                                     (and (plusp (length (model-by model))) (model-by model)))
                             :key "state")
                    (ui:stack (loop for (title . urgent) in (reverse (model-notes model))
                                    for index from 0
                                    collect (ui:text (format nil "~:[-~;!~] ~a" urgent title)
                                                     :key index))
                              :key "list" :gap :none)
                    (ui:stack (list (cmd:command-button 'add-note)
                                    (cmd:command-button 'purge-notes)
                                    (cmd:command-button 'lock-notes))
                              :key "buttons" :direction :horizontal)
                    (cmd:command-surfaces model))
             :key "main" :title "Notes"))

(defun who ()
  "Who asked for the command that is being handled, also after a form or an approval."
  (destructuring-bind (&optional kind name) ui:*ui-event-principal*
    (if (eq kind :agent) (format nil "the agent ~a" name) "you")))

(defmethod ui:ui-update ((program notes) model message)
  (let ((new (copy-model model)))
    (setf (model-by new) (who))
    (destructuring-bind (name &key title urgent pin) message
      (ecase name
        (add-note (push (cons title urgent) (model-notes new)))
        (purge-notes (setf (model-notes new) '()))
        (lock-notes (setf (model-mode new) "locked"))
        (unlock-notes
         (unless (equal pin "4711") (ui:ui-refuse :wrong-pin))
         (setf (model-mode new) "open"))))
    new))
