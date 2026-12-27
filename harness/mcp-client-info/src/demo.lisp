(in-package #:harness-demos-mcp-client-info)

;;; mcp-protocol 0.13.1 (egao1980/mcp-protocol#39, #45, #46, #47, #50) with
;;; mcp-backend-stdio 0.7.0. Server and client talk over in-memory pipes; the
;;; server runs in a thread of its own.

(defvar *checks* '() "(claim . ok) of every CHECK, newest first.")

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

(defun say (fmt &rest args)
  (format t "  ~?~%" fmt args))

(defun check (claim ok)
  (push (cons claim (and ok t)) *checks*)
  (format t "  ~:[FAIL~;ok~]  ~a~%" ok claim))

(defun tool-text (result)
  (gethash "text" (elt (gethash "content" result) 0)))

;;; --- the server ----------------------------------------------------------------

(defun delete-notes (server)
  "Ask before deleting, when there is somebody to ask."
  (let ((name (mcp:param (mcp:mcp-session-client-info server) "name")))
    (if (not (mcp:mcp-client-can-p "elicitation"))
        (format nil "~a cannot be asked: notes kept" name)
        (let ((action (gethash "action"
                               (mcp:request-elicitation
                                (mcp:make-mcp-elicit-request
                                 (format nil "~a, delete all notes?" name)
                                 :requested-schema (mcp:json-object "type" "object"))))))
          (format nil "~a said ~a: notes ~:[kept~;deleted~]"
                  name action (equal action "accept"))))))

(defun make-demo-server ()
  (let ((server (make-instance 'mcp:mcp-server :name "notes" :version "0.1.0")))
    (flet ((tool (name function)
             (mcp:register-tool
              server (mcp:make-mcp-tool name :input-schema (mcp:json-object "type" "object")
                                             :handler (lambda (args)
                                                        (declare (ignore args))
                                                        (funcall function))))))
      (tool "delete-notes" (lambda () (delete-notes server)))
      (tool "sync" (lambda ()
                     (mcp:mcp-log server "debug" "opening the store")
                     (mcp:mcp-log server "warning" "two notes have no title")
                     "synced"))
      (tool "broken" (lambda () (error "the store is locked"))))
    server))

(defun call-with-client (function &rest client-args)
  "Call FUNCTION with a client of a fresh server; CLIENT-ARGS go to MCP-CONNECT."
  (let ((backend (mcp-stdio:make-stdio-mcp-backend))
        (server (make-demo-server)))
    (multiple-value-bind (server-in client-out) (stdio:make-stdio-pipe)
      (multiple-value-bind (client-in server-out) (stdio:make-stdio-pipe)
        (let ((thread (bt2:make-thread
                       (lambda ()
                         (mcp:mcp-serve server :backend backend
                                               :input server-in :output server-out))
                       :name "demo server"))
              (client (apply #'mcp:mcp-connect :backend backend
                                               :input client-in :output client-out
                                               :probe t client-args)))
          (unwind-protect (funcall function client)
            (mcp-stdio:close-stdio-mcp-client client)
            (bt2:join-thread thread)))))))

(defmacro with-client ((client &rest client-args) &body body)
  `(call-with-client (lambda (,client) ,@body) ,@client-args))

(defun call (client tool)
  (tool-text (mcp:call-tool client tool (mcp:json-object) :timeout 10)))

;;; --- the sections --------------------------------------------------------------

(defun answer (action)
  (lambda (request)
    (say "client: asked ~s, answers ~a" (mcp:param request "message") action)
    (mcp:json-object "action" action)))

(defun section-ask ()
  (banner "1. A tool knows its client, and asks it when it can")
  (loop for (era version name handler expected)
          in `((:legacy "2025-11-25" "old-editor" ,(answer "accept") "old-editor said accept: notes deleted")
               (:unknown "2026-07-28" "new-editor" ,(answer "decline") "new-editor said decline: notes kept")
               (:legacy "2025-11-25" "old-script" nil "old-script cannot be asked: notes kept")
               (:unknown "2026-07-28" "new-script" nil "new-script cannot be asked: notes kept"))
        do (with-client (client :era era :name name :elicitation-handler handler)
             (let ((text (call client "delete-notes")))
               (say "~a (~a) -> ~s" name (mcp:mcp-client-protocol-version client) text)
               (check (format nil "~a speaks ~a and got its answer" name version)
                      (and (equal version (mcp:mcp-client-protocol-version client))
                           (equal expected text)))))))

(defun section-log-level ()
  (banner "2. Log messages: a 2026-07-28 client gets what it asks for")
  (loop for (level expected) in '((nil 0) ("warning" 1) ("debug" 2))
        do (let ((seen '()))
             (with-client (client :log-level level
                                  :notification-hook
                                  (lambda (client method params)
                                    (declare (ignore client))
                                    (when (equal method "notifications/message")
                                      (push (mcp:param params "data") seen))))
               (call client "sync"))
             (say ":log-level ~s -> ~s" level (reverse seen))
             (check (format nil "~d of the tool's 2 messages" expected)
                    (= expected (length seen))))))

(defun call-spans (trace-context tool)
  "The client's and the server's span of a call of TOOL."
  (let ((before tel:*telemetry-backend*)
        (recorder (tel:make-recording-telemetry-backend)))
    ;; SETF: the server's threads must see it too
    (setf tel:*telemetry-backend* recorder)
    (unwind-protect (with-client (client :trace-context trace-context) (call client tool))
      (setf tel:*telemetry-backend* before))
    (flet ((span (kind)
             (find-if (lambda (span)
                        (and (eq kind (tel:telemetry-span-kind span))
                             (equal (format nil "tools/call ~a" tool)
                                    (tel:telemetry-span-name span))))
                      (tel:recorded-spans recorder))))
      (values (span :client) (span :server)))))

(defun section-trace ()
  (banner "3. Spans on both sides, and one trace with :trace-context t")
  (dolist (trace-context '(nil t))
    (multiple-value-bind (client server) (call-spans trace-context "sync")
      (let ((same (equal (tel:telemetry-span-trace-id client) (tel:telemetry-span-trace-id server)))
            (child (equal (tel:telemetry-span-id client) (tel:telemetry-span-parent-id server))))
        (say ":trace-context ~s: client ~s, server ~s, same trace ~:[no~;yes~]" trace-context
             (tel:telemetry-span-name client) (tel:telemetry-span-name server) same)
        (if trace-context
            (check "the server's span is a child of the client's" (and same child))
            (check "off by default: two traces" (not same))))))
  (let ((server (nth-value 1 (call-spans t "broken"))))
    (say "broken: ~s" (tel:telemetry-span-attributes server))
    (check "a tool that fails marks its span, without the text of the error"
           (let ((text (prin1-to-string (tel:telemetry-span-attributes server))))
             (and (search "tool_error" text) (not (search "locked" text)))))))

(defun section-failure ()
  (banner "4. A question nobody answers: an error, or a restart")
  (let* ((server (make-instance 'mcp:mcp-server :name "same-image" :version "0.1.0"))
         (ask (lambda (args)
                (declare (ignore args))
                (gethash "action" (mcp:request-elicitation
                                   (mcp:make-mcp-elicit-request "Sure?"))))))
    (mcp:register-tool server (mcp:make-mcp-tool "ask" :handler ask))
    (handler-case (mcp:call-tool server "ask" (mcp:json-object))
      (mcp:mcp-error (c)
        (say "no handler: ~a, code ~a: ~a" (type-of c) (mcp:mcp-error-code c)
             (mcp:mcp-error-message c))
        (check "the error names the question"
               (mcp:param (mcp:param (mcp:mcp-error-data c) "inputRequests") "elicit"))))
    (let ((text (tool-text
                 (handler-bind ((mcp:mcp-input-required
                                  (lambda (c)
                                    (say "restarts: ~{~a~^, ~}"
                                         (remove-duplicates (mapcar #'restart-name (compute-restarts c))
                                                            :from-end t))
                                    (mcp:invoke-provide-input (mcp:json-object "action" "accept") c))))
                   (mcp:call-tool server "ask" (mcp:json-object))))))
      (say "PROVIDE-INPUT -> ~s" text)
      (check "the tool went on with the answer" (equal "accept" text)))))

(defun run-demos ()
  "Run every section. → T when every check passed."
  (setf *checks* '())
  (section-ask)
  (section-log-level)
  (section-trace)
  (section-failure)
  (banner "Versions")
  (dolist (system '("mcp-protocol" "mcp-backend-stdio" "telemetry-protocol"))
    (format t "  ~a ~a~%" system (asdf:component-version (asdf:find-system system))))
  (let ((failed (count nil *checks* :key #'cdr)))
    (format t "~%~d checks, ~d failed~%" (length *checks*) failed)
    (zerop failed)))
