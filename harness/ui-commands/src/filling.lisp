;;;; The second script: a person types in a form and the agent tries to close it
;;;; (ui-protocol 0.28.0).

(in-package #:harness-demos-ui-commands)

(defparameter *form* '("main" "command-form"))

(defun agent-acts (run path action &optional answer)
  "The agent \"Bo\" does ACTION at PATH. ANSWER, a restart, is what the person says when
Bo's harness puts the question to them -> :DONE, or the reason and the text of the refusal."
  (let ((ui:*ui-agent* "Bo"))
    (handler-case
        (handler-bind ((ui:ui-action-needs-approval
                         (lambda (condition)
                           (when answer (invoke-restart (find-restart answer condition))))))
          (ui:ui-act path action :run run)
          (ui:ui-run-step run)
          :done)
      (ui:ui-not-actionable (condition)
        (list (ui:ui-error-reason condition) (ui:ui-error-text condition))))))

(defun open-form (run)
  (open-palette run)
  (type-text run "add")
  (press run :enter))

(defun play-filling (run stage)
  "STAGE as in PLAY-SCRIPT."
  (flet ((stage (label &optional told) (funcall stage label told)))
    (open-form run)
    (stage "The person opens the form of add-note")
    (type-text run "Call Zo")
    (stage "and types. Nothing is sent yet")
    (stage "The agent Bo closes the form: refused, the text stays"
           (agent-acts run *form* :close))
    (stage "The agent Bo sends the form: refused as well"
           (agent-acts run (append *form* '("form")) :submit))
    (stage "The agent Bo asks first, and the person says no"
           (agent-acts run *form* :close 'ui:deny))
    (type-text run "e")
    (stage "The person types on where they were")
    (press run :enter)
    (stage "and sends it")
    (open-form run)
    (stage "A form nobody has typed in")
    (stage "The agent Bo may close that one" (agent-acts run *form* :close))
    (open-form run)
    (type-text run "Never mind")
    (stage "The person types again")
    (stage "The agent Bo asks, and this time the person says yes"
           (agent-acts run *form* :close 'ui:approve))
    (open-form run)
    (type-text run "My own")
    (stage "Once more")
    (press run :escape)
    (stage "The person can always close their own form")))
