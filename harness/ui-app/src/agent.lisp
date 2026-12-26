(in-package #:harness-demos-ui-app)

;;;; An agent at the desk. It has two tools over the run's public agent
;;;; functions (UI-TREE to read, UI-ACT to act), the run's access is a policy
;;;; that asks a person before a delete, and the same tools are used twice:
;;;; by a scripted list of calls that needs no model, and by Claude.

(defparameter *agent-policy-rules*
  '((permit :id "work" :action "*")
    (ask :id "ask-before-delete" :action "click"
     :resource "desk/ticket/actions/delete"))
  "What the agent may do at the desk: everything, but the Delete button of the
ticket form is asked of a person first.")

(defun agent-policy ()
  (policy:make-policy :name "desk-agent" :rules *agent-policy-rules*))

(defvar *approvals* 0 "How often the person was asked, in the stage running.")

(defvar *side-browser* nil
  "The browser whose two-pane page shows the transcript, while a film runs. Set,
not bound: tool handlers run on other threads.")

(defvar *side-lock* (bt:make-lock "transcript"))

(defun say (kind label text)
  "One line of the agent's transcript: printed, and added to the film's right
pane when there is one. KIND is goal, call, reply, person or says."
  (out "    ~a: ~a~%" label text)
  (let ((browser *side-browser*))
    (when browser
      (bt:with-lock-held (*side-lock*)
        (ignore-errors
          (browser:eval-js browser (format nil "say(~a,~a,~a)"
                                           (json-protocol:encode kind)
                                           (json-protocol:encode label)
                                           (json-protocol:encode text))))))))

(defun call-as-agent (function)
  "Call FUNCTION; an action the policy asks about is put to the demo's person,
who approves it. A refused or impossible action is returned as text, which is
what a model is told."
  (handler-case
      (handler-bind ((ui:ui-action-needs-approval
                       (lambda (condition)
                         (incf *approvals*)
                         (say "person" "person asked"
                              (format nil "~a -> approve" (condition-line condition)))
                         (invoke-restart 'ui:approve))))
        (funcall function))
    (ui:ui-not-actionable (condition)
      (format nil "refused (~(~a~)): ~a" (ui:ui-error-reason condition)
              (condition-line condition)))
    (error (condition)
      (format nil "failed: ~a" (condition-line condition)))))

(defun tool-read (run)
  "The desk as text, with what the run's rules chose for this view."
  (say "call" "desk_read" "")
  (let ((text (format nil "~achosen: ~a~%" (desk-text run) (choices-line run))))
    (say "reply" "desk" (format nil "the window as text, ~d lines" (count #\Newline text)))
    text))

(defparameter *agent-actions* '("click" "change" "activate" "dismiss"))

(defun tool-act (run key-path action value)
  "UI-ACT for a tool call. -> a line for the caller."
  (say "call" "desk_act" (format nil "~{~a~^/~} ~a~@[ ~s~]" key-path action value))
  (let ((answer
          (call-as-agent
           (lambda ()
             (unless (member action *agent-actions* :test #'equal)
               (error "unknown action ~s: one of ~{~a~^, ~}" action *agent-actions*))
             (let ((keyword (intern (string-upcase action) :keyword)))
               (if value
                   (ui:ui-act key-path keyword :value value :run run)
                   (ui:ui-act key-path keyword :run run)))
             (format nil "done. ~a"
                     (getf (ui:ui-tree :run run :root '("desk" "note")) :name))))))
    (say "reply" "desk" answer)
    answer))

(defun tool-arguments (arguments)
  "A tool call's arguments as a string-keyed hash table."
  (if (stringp arguments)
      (if (string= (string-trim " " arguments) "")
          (make-hash-table :test #'equal)
          (json-protocol:decode arguments))
      arguments))

(defun desk-act-resources (arguments)
  "What a desk_act call touches for permission rules: the control's key path, as
in *AGENT-POLICY-RULES*."
  (let ((path (gethash "path" (tool-arguments arguments))))
    (list (if path (format nil "~{~a~^/~}" (coerce path 'list)) "*"))))

(defun desk-tools (run)
  "The two function tools a model is given for RUN."
  (let ((output *standard-output*))
    (list (agent:make-function-tool
           :name "desk_read"
           :description "Read the ticket desk window: every control with its key path in brackets, its value, whether it is disabled, the rows of the tickets table, and the hint that says why a button is disabled."
           :parameters (json-protocol:decode "{\"type\":\"object\",\"properties\":{}}")
           :permission-resources
           (constantly '("desk_read"))
           :handler (lambda (arguments)
                      (declare (ignore arguments))
                      (let ((*standard-output* output))
                        (tool-read run))))
          (agent:make-function-tool
           :name "desk_act"
           :description "Act on one control of the ticket desk. path is the control's key path as desk_read prints it in brackets, one string per element. action is click (a button), change (a textbox or combobox, with value), activate (the tickets table, with value = the row's index from 0) or dismiss (an alert, with value = the button's label). Returns the desk's note after the action, or why it was refused."
           :parameters (json-protocol:decode "{\"type\":\"object\",\"properties\":{\"path\":{\"type\":\"array\",\"items\":{\"type\":\"string\"}},\"action\":{\"type\":\"string\",\"enum\":[\"click\",\"change\",\"activate\",\"dismiss\"]},\"value\":{\"type\":[\"string\",\"integer\"]}},\"required\":[\"path\",\"action\"]}")
           :permission-resources
           #'desk-act-resources
           :handler (lambda (arguments)
                      (let ((table (tool-arguments arguments))
                            (*standard-output* output))
                        (tool-act run (coerce (gethash "path" table) 'list)
                                  (gethash "action" table)
                                  (nth-value 0 (gethash "value" table)))))))))

;;; The work both agents are given -------------------------------------------

(defparameter *agent-goal*
  "Ticket #4 (Payroll export fails) is urgent. Assign it to a person who can take one more open ticket, then resolve it. After that delete ticket #6, which is already resolved, and answer the desk's own confirmation question yourself with Delete. Read the desk first, act only through the tools, and finish with one sentence on what you did.")

(defparameter *scripted-calls*
  '(("desk" "tickets") "activate" 3
    ("desk" "ticket" "assignee") "change" "Ada"
    ("desk" "tickets") "activate" 4
    ("desk" "ticket" "assignee") "change" "Ada"
    ("desk" "tickets") "activate" 3
    ("desk" "ticket" "actions" "resolve") "click" nil
    ("desk" "tickets") "activate" 5
    ("desk" "ticket" "actions" "delete") "click" nil
    ("desk" "confirm") "dismiss" "Delete")
  "The tool calls of an agent without a model, as (path action value) triples.
The fourth call asks for a third open ticket for Ada: the desk's capacity rule
does not give it to her.")

(defun goal-reached-p (run)
  "True when ticket #4 is resolved with an assignee and ticket #6 is gone."
  (let ((rows (getf (ui:ui-tree :run run :root '("desk" "tickets")) :rows)))
    (flet ((row (id) (find id rows :key #'second :test #'equal)))
      (let ((four (row "4")))
        (and four
             (equal (fifth four) "resolved")
             (string/= (sixth four) "-")
             (null (row "6")))))))

(defun call-with-agent-desk (name title function)
  "The desk on the webview backend, its agent access the policy, filmed as the
left pane of a page whose right pane, titled TITLE, is the agent's transcript.
The layout is set to the table so both agents read rows. FUNCTION gets the run."
  (setf *approvals* 0)
  (let ((*film-beside* title))
    (call-with-filmed-page
     name
     (lambda (run chrome)
       (unwind-protect
            (progn
              (setf *side-browser* chrome)
              (tell-facts run (backend-facts :webview))
              (ui:ui-act '("desk" "bar" "layout") :change :value "table" :run run)
              (say "goal" "goal" *agent-goal*)
              (sleep *frame-seconds*)
              (funcall function run)
              (sleep (* 2 *frame-seconds*))
              (let ((reached (goal-reached-p run)))
                (check reached (format nil "~a: ticket #4 resolved and ticket #6 deleted" name))
                (check (= *approvals* 1) (format nil "~a: the person was asked once" name))
                (out "  ~a: goal ~:[missed~;reached~]; the person was asked ~d time~:p~%"
                     name reached *approvals*)
                reached))
         (setf *side-browser* nil)))
     :agent-access (agent-policy))))

(defun stage-scripted-agent ()
  (call-with-agent-desk
   "agent-scripted" "Agent: scripted tool calls"
   (lambda (run)
     (tool-read run)
     (loop for (key-path action value) on *scripted-calls* by #'cdddr
           do (tool-act run key-path action value)
              (sleep (/ *frame-seconds* 2)))
     (say "says" "script" "Ticket #4 is resolved and ticket #6 is deleted."))))

;;; Claude ---------------------------------------------------------------------

(defparameter *agent-model* "claude-opus-5-6")

(defun stage-claude-agent ()
  "Claude with the two tools. -> true when the goal was reached, :SKIPPED
without ANTHROPIC_API_KEY."
  (if (zerop (length (uiop:getenv "ANTHROPIC_API_KEY")))
      (progn (out "  ANTHROPIC_API_KEY is not set: the Claude run is skipped~%")
             :skipped)
      (progn
        ;; Tool handlers run off the event loop: both are set, not bound.
        (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend
              http-protocol:*http-backend* (http-backend-async:make-async-backend))
        (call-with-agent-desk
         "agent-claude"
         (format nil "Agent: ~a" *agent-model*)
         (lambda (run)
           (let* ((event-backend (event-backend-libuv:make-libuv-backend))
                  (event-loop (event-protocol:make-event-loop event-backend)))
             (event-protocol:with-event-backend (event-backend)
               (event-protocol:with-event-loop-var (event-loop)
                 (let ((claude (agent:make-ai-agent
                                :name "desk-agent"
                                :backend (stack-llm-anthropic:make-anthropic-backend)
                                :model *agent-model*
                                :instructions "You operate a ticket desk application through two tools. The desk enforces its own rules: a refused action tells you why, and the hint in the ticket form says what a disabled button needs. A person approves deletes."
                                :tools (desk-tools run))))
                   (say "says" *agent-model*
                        (string-trim '(#\Space #\Newline)
                                     (agent:agent-run-text
                                      (agent:run-ai-agent claude *agent-goal*)))))))))))))
