(in-package #:harness-demos-ui-energy)

;;;; The assistant: a script, not a model. It reads the tree and acts on it as any agent would, through
;;;; the public agent functions, and never sees the home.

(defparameter *assistant* "assistant" "The name the assistant acts under.")

(defun assistant-access ()
  "What an agent may do: read all, and change the two settings of the plan, which the program makes a
question of. Everything else, the answer to that question first of all, is a person's."
  (policy:make-policy
   :name "energy-assistant" :default :forbid
   :rules '((permit :id "may-read" :action "read" :resource "*")
            (permit :id "may-ask-for-a-deadline" :action "change" :resource "*/planner/deadline")
            (permit :id "may-ask-for-the-battery" :action "change" :resource "*/planner/grid-battery"))))

(defun ask-the-assistant (run)
  "Turn on the switch that lets the battery buy, when it is off. The program makes a question of it."
  (let* ((ui:*ui-agent* *assistant*)
         (switch (first (ui:ui-find :run run :role :switch))))
    (unless (getf (ui:ui-tree :root switch :run run) :checked)
      (ui:ui-act switch :change :value t :run run))))
