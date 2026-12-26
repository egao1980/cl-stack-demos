(in-package #:harness-demos-agent-guardrails)

(defun section (title)
  (format t "~%== ~a ==~2%" title))

(defparameter *key* (concatenate 'string "AKIA" "ABCDEFGHIJKLMNOP")
  "A made-up key.")

(define-tool move-file (:description "Move or copy a file.")
  ((from string :min-length 1 :description "The file to move.")
   (to string :min-length 1 :description "Where it goes.")
   (mode (member :copy :rename) :default :rename))
  (format nil "~a -> ~a (~(~a~))" from to mode))

(define-tool look-up (:description "Look up a customer's record.")
  ((name string :min-length 1 :description "Whose record."))
  (format nil "~a, ada@example.org, key ~a" name *key*))

(defun say (text &rest calls)
  "A model reply: TEXT, and a tool call for each (NAME ARGUMENTS-JSON) of CALLS."
  (make-llm-response
   :parts (append (and text (list (make-llm-text-part :text text)))
                  (loop for (name arguments) in calls
                        for i from 1
                        collect (make-llm-tool-call-part
                                 :id (format nil "call-~d" i) :name name :arguments arguments)))
   :finish-reason (if calls :tool-calls :stop)))

(defun show-turns (turns)
  (dolist (turn turns)
    (dolist (part (llm-turn-parts turn))
      (cond ((llm-text-part-p part)
             (format t "    ~(~a~): ~a~%" (llm-turn-role turn) (llm-text-part-text part)))
            ((llm-tool-result-part-p part)
             (format t "    tool result: ~a~%" (llm-tool-result-part-content part)))))))

(defun run (input replies &key tools extra restart)
  "Run a scripted model that gives REPLIES. Shows what it is sent, the guardrail
events and the end. RESTART answers AGENT-CONTENT-FLAGGED."
  (let* ((step 0)
         (backend (make-mock-llm-backend
                   :handler (lambda (backend turns &key &allow-other-keys)
                              (declare (ignore backend))
                              (format t "  the model reads, step ~d:~%" (incf step))
                              (show-turns turns)
                              (pop replies))))
         (agent (make-ai-agent :name "clerk" :backend backend :tools tools
                               :settings (make-agent-settings :extra extra))))
    (handler-bind ((agent-content-flagged
                     (lambda (c)
                       (when restart
                         (let ((r (find-restart restart c)))
                           (when r
                             (format t "  flagged: ~a~%  answer: ~(~a~)~%" c restart)
                             (invoke-restart r)))))))
      (handler-case
          (let ((result (run-ai-agent
                         agent input
                         :on-event (lambda (kind payload)
                                     (when (eq kind :guardrail)
                                       (format t "  guardrail: ~(~a~) ~(~a~), found ~{~a~^, ~}, rule ~a~%"
                                               (getf payload :point) (getf payload :outcome)
                                               (mapcar #'content-finding-kind
                                                       (getf payload :findings))
                                               (getf payload :rule)))))))
            (format t "  answer: ~a~%" (agent-run-text result)))
        (agent-content-refused (c)
          (format t "  the run failed: ~a~%" c))))))

(defun demo-typed-tool ()
  (section "A typed tool: one parameter list gives the schema and the checks")
  (let ((tool (move-file)))
    (format t "  schema: ~a~2%" (json-protocol:encode (llm-tool-parameters tool)))
    (run "Copy a.txt to b.txt."
         (list (say nil (list (llm-tool-name tool) "{\"from\":\"a.txt\"}"))
               (say nil (list (llm-tool-name tool)
                              "{\"from\":\"a.txt\",\"to\":\"b.txt\",\"mode\":\"copy\"}"))
               (say "Copied to b.txt."))
         :tools (list tool))))

(defun demo-permission-explained ()
  (section "Permission rules are a policy: which rule refused, and for what")
  (let ((rules (list (make-permission-rule "shell" "git *" :allow)
                     (make-permission-rule "shell" "git push*" :deny
                                           :feedback "Pushing is for people."))))
    (dolist (command '("git status" "git push origin main"))
      (multiple-value-bind (effect rule decision)
          (permission-rules-effect rules "shell" (list command))
        (declare (ignore rule))
        (format t "  ~a: ~(~a~)~%~{    ~a~%~}" command effect
                (uiop:split-string (policy-protocol:policy-explain decision)
                                   :separator '(#\Newline)))))))

(defun demo-guardrails ()
  (let* ((tool (look-up))
         (name (llm-tool-name tool))
         (extra (list :guardrails (make-guardrails))))
    (section "Guardrails: a key in the prompt and in a tool's output is redacted")
    (run (format nil "My key is ~a. Who is Ada?" *key*)
         (list (say nil (list name "{\"name\":\"Ada\"}")) (say "Ada is a customer."))
         :tools (list tool) :extra extra)
    (section "A key in the reply is refused")
    (run "What is the key?" (list (say (format nil "It is ~a." *key*))) :extra extra)
    (section "The same reply, and the host picks the restart REDACT")
    (run "What is the key?" (list (say (format nil "It is ~a." *key*)))
         :extra extra :restart 'redact)
    (section "A host's own policy: no e-mail addresses to tools, everything else redacted")
    (run "Who is Ada?"
         (list (say nil (list name "{\"name\":\"ada@example.org\"}"))
               (say nil (list name "{\"name\":\"Ada\"}"))
               (say "Ada is a customer."))
         :tools (list tool)
         :extra (list :guardrails
                      (make-guardrails
                       :policy (policy-protocol:make-policy
                                :name "host"
                                :rules '((forbid :id "no-pii-to-tools" :action "tool-arguments"
                                                 :when (flag pii) :feedback "Use the customer's name.")
                                         (permit :id "redact-the-rest" :action "*"
                                                 :obligation (redact)))))))))

(defun run-demos ()
  (format t "ai-agent-protocol ~a, policy-protocol ~a~%"
          (asdf:component-version (asdf:find-system "ai-agent-protocol"))
          (asdf:component-version (asdf:find-system "policy-protocol")))
  (let* ((eb (event-backend-libuv:make-libuv-backend))
         (el (event-protocol:make-event-loop eb)))
    (unwind-protect
         (event-protocol:with-event-backend (eb)
           (event-protocol:with-event-loop-var (el)
             (demo-typed-tool)
             (demo-permission-explained)
             (demo-guardrails)))
      (event-protocol:close-event-loop eb el)))
  (terpri))
