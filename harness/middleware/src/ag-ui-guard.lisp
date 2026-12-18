;;;; Section 12 d, e: the same guard in AG-UI.
;;;;   d) ag-ui-protocol 0.6.1 MAKE-AG-UI-APP (ag-ui-protocol#22): GET 200,
;;;;      403 for a foreign Host / Origin, 413 past :MAX-BODY-BYTES, 415 for a
;;;;      non-JSON POST, refused before the agent runs. The accepted JSON run
;;;;      streams its events over HTTP (ag-ui-protocol#25, fixed in 0.6.1).
;;;;   e) ag-ui-backend-sse 0.3.0 SERVE-AG-UI passes :ALLOWED-HOSTS and
;;;;      :MAX-BODY-BYTES on (ag-ui-backend-sse#9); its client runs a full turn
;;;;      over HTTP, and meets a 413 as AG-UI-RUN-ERROR and goes on with the
;;;;      USE-VALUE restart.

(in-package #:harness-demos-middleware)

(defvar *agent-runs* 0 "Runs that reached the demo agent (server threads too).")
(defvar *agui-refusals* '() "ORIGIN-GUARD-REFUSED reports logged around the AG-UI app.")

(defun counting-agent ()
  "The echo agent, counting its runs."
  (agui:make-ag-ui-agent :name "demo"
                         :handler (lambda (input)
                                    (incf *agent-runs*)
                                    (agui:echo-handler input))))

(defun run-input (text)
  (agui:make-run-agent-input
   :thread-id "t" :run-id "r"
   :messages (list (agui:make-ag-ui-message :role "user" :content text))))

(defun run-input-json (text)
  (agui:encode-json (agui:encode-run-agent-input (run-input text))))

(defun agui-send (method port path headers &optional body)
  "METHOD over HTTP. Returns (values status first-line-of-body agent-ran-p body-text)."
  (let* ((before *agent-runs*)
         (r (apply #'http:request method (format nil "http://127.0.0.1:~d~a" port path)
                   :headers headers :timeout 10 :max-redirects 0
                   (and body (list :content body))))
         (b (hp:response-body r))
         (text (if (stringp b) b (encoding-protocol:decode b))))
    (values (hp:response-status r)
            (let ((line (subseq text 0 (or (position #\Newline text) (length text)))))
              (if (> (length line) 60) (concatenate 'string (subseq line 0 57) "...") line))
            (/= before *agent-runs*)
            text)))

(defun json-headers (&rest more)
  (append more (list (cons "Content-Type" "application/json")
                     (cons "Accept" "text/event-stream"))))

(defun demo-ag-ui-app ()
  (out "~%d) ag-ui-protocol ~a: MAKE-AG-UI-APP has the guard built in (ag-ui-protocol#22).~%"
       (version-of "ag-ui-protocol"))
  (out "   (agui:make-ag-ui-app agent :path \"/agui/\" :max-body-bytes 512), mounted at /agui/;~%")
  (out "   a HANDLER-BIND around it logs ORIGIN-GUARD-REFUSED. Over HTTP:~%")
  (setf *agui-refusals* '())
  (let ((app (agui:make-ag-ui-app (counting-agent) :path "/agui/" :max-body-bytes 512)))
    (setf (gethash "agui" *mounts*)
          (lambda (env)
            (handler-bind ((cors:origin-guard-refused
                             (lambda (c) (push (princ-to-string c) *agui-refusals*))))
              (funcall app env)))))
  (let ((rebound (format nil "evil.example:~d" *port*))
        (hello (run-input-json "hello"))
        (run-text nil))
    ;; (label method headers body expected agent-runs-p)
    (loop for (label method headers body expected runs) in
          (list (list "local GET capabilities" :get nil nil 200 nil)
                (list "local JSON run" :post (json-headers) hello 200 t)
                (list "DNS rebinding Host" :post
                      (json-headers (cons "Host" rebound)
                                    (cons "Origin" (format nil "http://~a" rebound)))
                      hello 403 nil)
                (list "body over 512 bytes" :post (json-headers)
                      (run-input-json (make-string 2000 :initial-element #\x)) 413 nil)
                (list "text/plain POST" :post (list (cons "Content-Type" "text/plain"))
                      hello 415 nil))
          do (multiple-value-bind (status line ran text)
                 (agui-send method *port* "/agui/" headers body)
               (out "  ~22a ~4a ~5d bytes -> ~d ~:[(agent not run)~;(agent ran)~] ~a~%"
                    label method (length body) status ran line)
               (when (equal label "local JSON run") (setf run-text text))
               (check status expected (format nil "ag-ui ~a" label))
               (check ran runs (format nil "ag-ui ~a: agent run" label))))
    ;; ag-ui-protocol#25 (fixed in 0.6.1): the run is a Clack response function,
    ;; so Hunchentoot streams it; before, the server answered 500.
    (let ((events (agui:decode-ag-ui-sse-stream run-text)))
      (out "   The local JSON run, as text/event-stream (ag-ui-protocol#25 fixed in 0.6.1):~%")
      (dolist (ev events)
        (out "     ~a~@[ ~s~]~%" (agui:ag-ui-event-type ev)
             (and (typep ev 'agui:text-message-content-event)
                  (agui:text-message-delta ev))))
      (check (mapcar #'agui:ag-ui-event-type events)
             '("RUN_STARTED" "TEXT_MESSAGE_START" "TEXT_MESSAGE_CONTENT"
               "TEXT_MESSAGE_END" "RUN_FINISHED")
             "ag-ui local JSON run: events")))
  (out "   ORIGIN-GUARD-REFUSED for the rebinding request:~%     ~a~%" (first *agui-refusals*))
  (check (length *agui-refusals*) 1 "ag-ui: one refusal logged"))

(defun demo-ag-ui-sse ()
  (out "~%e) ag-ui-backend-sse ~a: SERVE-AG-UI passes the guard options on (ag-ui-backend-sse#9).~%"
       (version-of "ag-ui-backend-sse"))
  (let* ((port (1+ *port*))
         (server (agui:serve-ag-ui (agui-sse:make-sse-ag-ui-backend :agent (counting-agent))
                                   :host "127.0.0.1" :port port :path "/"
                                   :allowed-hosts '("agent.example")
                                   :max-body-bytes 1024)))
    (out "   (agui:serve-ag-ui backend :port ~d :allowed-hosts '(\"agent.example\") :max-body-bytes 1024)~%" port)
    (unwind-protect
         (loop for (method host body expected why) in
               (list (list :get (format nil "agent.example:~d" port) nil 200 "listed in :allowed-hosts")
                     (list :get (format nil "127.0.0.1:~d" port) nil 200 "loopback names stay allowed")
                     (list :get (format nil "evil.example:~d" port) nil 403 "not listed")
                     (list :post (format nil "agent.example:~d" port)
                           (run-input-json (make-string 2000 :initial-element #\x)) 413
                           "over :max-body-bytes 1024"))
               do (multiple-value-bind (status line ran)
                      (agui-send method port "/" (json-headers (cons "Host" host)) body)
                    (out "  ~4a Host ~22a -> ~d ~:[(agent not run)~;(agent ran)~] ~a; ~a~%"
                         method host status ran line why)
                    (check status expected (format nil "sse serve-ag-ui ~a Host ~a" method host))))
      (let* ((client (agui-sse:make-sse-ag-ui-backend
                      :url (format nil "http://127.0.0.1:~d/" port)))
             (before *agent-runs*)
             (seen '())
             (events (agui:run-agent client (run-input "one full turn")
                                     :on-event (lambda (ev)
                                                 (push (agui:ag-ui-event-type ev) seen)))))
        (out "~%   The sse client (:url ~a) runs a full turn over HTTP:~%"
             (format nil "http://127.0.0.1:~d/" port))
        (out "     on-event: ~{~a~^ ~}~%" (reverse seen))
        (out "     reply: ~s~%" (agui:text-message-delta (third events)))
        (check (length events) 5 "sse client full turn: five events")
        (check (agui:text-message-delta (third events)) "one full turn"
               "sse client full turn: echo")
        (check (/= before *agent-runs*) t "sse client full turn: agent ran"))
      (srv:stop server)))
  (out "~%   The sse client (:url) against /agui/ (512-byte cap), input over the cap:~%")
  (let* ((client (agui-sse:make-sse-ag-ui-backend
                  :url (format nil "http://127.0.0.1:~d/agui/" *port*)))
         (fallback (list (agui:make-run-error-event :message "input too large, not sent")))
         (seen nil)
         (got (handler-bind ((agui:ag-ui-run-error
                               (lambda (c)
                                 (setf seen c)
                                 (out "   signalled ~(~a~): ~a~%   code ~s, restarts: ~{~a~^, ~}~%"
                                      (type-of c) c (agui:ag-ui-run-error-code c)
                                      (restart-names c))
                                 (use-value fallback c))))
                (agui:run-agent client (run-input (make-string 2000 :initial-element #\x))))))
    (out "   USE-VALUE: run-agent returns ~{~a~^ ~} ~s~%"
         (mapcar #'agui:ag-ui-event-type got) (agui:run-error-message (first got)))
    (check (and seen (agui:ag-ui-run-error-code seen)) 413 "sse client: 413 as ag-ui-run-error")
    (check got fallback "sse client: USE-VALUE")))

(defun demo-ag-ui-guard ()
  (setf *agent-runs* 0)
  (demo-ag-ui-app)
  (demo-ag-ui-sse))
