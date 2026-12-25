(in-package #:harness-demos-mcp-http-auth)

;;; mcp-backend-streamable-http 0.7.0 (#27): one MCP server on the LAN, one
;;; bearer token per machine. MCP-SERVE's :AUTHENTICATE turns the token into a
;;; principal, and tool handlers read it as RPC-PROTOCOL:*RPC-PRINCIPAL*. With
;;; no HTTP server backend bound it serves on http-server-backend-async (#26).
;;; The clients are mcp-protocol's streamable HTTP client over
;;; http-backend-async x libuv.

(defvar *checks* '() "(claim . ok) of every CHECK, newest first.")
(defvar *port* nil)

(defparameter *tokens*
  '(("mac-token-not-a-secret-0123456789" . "mac")
    ("win-token-not-a-secret-0123456789" . "win"))
  "Token -> principal, one per machine.")

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title "")
  (finish-output))

(defun say (fmt &rest args)
  (format t "  ~?~%" fmt args)
  (finish-output))

(defun check (claim ok)
  (push (cons claim (and ok t)) *checks*)
  (format t "  ~:[FAIL~;ok  ~] ~a~%" ok claim)
  (finish-output)
  ok)

(defmacro with-async-http (() &body body)
  "BODY with http-protocol's client on http-backend-async over a libuv loop."
  (let ((eb (gensym "EB")))
    `(let* ((,eb (event-backend-libuv:make-libuv-backend))
            (http-backend-async:*event-backend-maker* (lambda () ,eb))
            (event-protocol:*event-backend* ,eb))
       (event-protocol:with-event-loop-var ((event-protocol:make-event-loop ,eb))
         (let ((hp:*http-backend* (http-backend-async:make-async-backend)))
           ,@body)))))

(defun url () (format nil "http://127.0.0.1:~D/" *port*))

;;; The server: whoami, and a note board that keeps each machine's notes apart.

(defun make-server ()
  (let ((server (make-instance 'mcp:mcp-server :name "lan-coordinator" :version "0.1.0"))
        (notes (make-hash-table :test 'equal)))
    (mcp:register-tool
     server
     (mcp:make-mcp-tool "whoami"
                        :description "The caller, as the token named it."
                        :handler (lambda (args)
                                   (declare (ignore args))
                                   (format nil "you are ~A" rpc-protocol:*rpc-principal*))))
    (mcp:register-tool
     server
     (mcp:make-mcp-tool "note"
                        :description "Add a note to the caller's own list; -> that list."
                        :input-schema (mcp:json-object "type" "object"
                                                       "properties" (mcp:json-object
                                                                     "text" (mcp:json-object "type" "string")))
                        :handler (lambda (args)
                                   (let ((who rpc-protocol:*rpc-principal*))
                                     (push (gethash "text" args) (gethash who notes))
                                     (format nil "~A's notes: ~{~A~^, ~}" who
                                             (reverse (gethash who notes)))))))
    server))

(defun connect (token)
  "A 2025-11-25 (legacy era) session: those carry Mcp-Session-Id."
  (let ((client (mcp:mcp-connect :url (url) :name "demo-client" :era :legacy
                                 :headers (and token `(("Authorization" . ,(format nil "Bearer ~A" token)))))))
    (mcp:mcp-initialize client)
    client))

(defun call (client tool &rest kvs)
  (let ((result (mcp:call-tool client tool (apply #'mcp:json-object kvs))))
    (format nil "~{~A~}" (map 'list (lambda (c) (gethash "text" c)) (gethash "content" result)))))

(defun raw (&key token session (body "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}")
              (content-type "application/json"))
  "One plain POST; -> the response."
  (http:request :post (url)
                :headers (append (and token `(("Authorization" . ,(format nil "Bearer ~A" token))))
                                 (and session `(("Mcp-Session-Id" . ,session)))
                                 `(("Content-Type" . ,content-type)
                                   ("Accept" . "application/json, text/event-stream")))
                :content body))

(defun header (response name)
  (let ((headers (hp:response-headers response)))
    (if (hash-table-p headers)
        (gethash name headers)
        (cdr (assoc name headers :test #'string-equal)))))

(defun session-id (client)
  (mbsh:transport-session-id (mcp:mcp-client-transport client)))

;;; Sections

(defun section-principals ()
  (banner "1. One token per machine, one principal each")
  (let ((mac (connect (car (first *tokens*))))
        (win (connect (car (second *tokens*)))))
    (let ((a (call mac "whoami")) (b (call win "whoami")))
      (say "mac whoami -> ~A" a)
      (say "win whoami -> ~A" b)
      (check "each token reaches the tool as its own principal"
             (and (string= a "you are mac") (string= b "you are win"))))
    (say "mac note build green -> ~A" (call mac "note" "text" "build green"))
    (let ((text (call win "note" "text" "tests on windows")))
      (say "win note tests on windows -> ~A" text)
      (check "state keyed by principal stays apart" (string= text "win's notes: tests on windows")))
    (values mac win)))

(defun section-refused ()
  (banner "2. Refused callers: 401 before the body is read")
  (loop for (label token body content-type) in
        '(("no Authorization header" nil nil "application/json")
          ("a wrong token" "guess" nil "application/json")
          ("a wrong token and a body that is not JSON" "guess" "{oops" "text/plain"))
        do (let* ((response (apply #'raw :token token :content-type content-type
                                   (and body (list :body body))))
                  (status (hp:response-status response)))
             (say "~A -> ~A, WWW-Authenticate: ~A" label status (header response "www-authenticate"))
             (check (format nil "~A is 401 with a Bearer challenge" label)
                    (and (eql 401 status) (equal "Bearer" (header response "www-authenticate")))))))

(defun section-sessions (mac win)
  (banner "3. A session belongs to the machine that opened it")
  (let ((sid (session-id mac)))
    (say "mac's session: a ~D-character Mcp-Session-Id" (length sid))
    (let ((status (hp:response-status (raw :token (car (second *tokens*)) :session sid))))
      (say "win sends mac's Mcp-Session-Id -> ~A" status)
      (check "another principal cannot use the session (404, as for an unknown id)" (eql 404 status)))
    (let ((status (hp:response-status (raw :token (car (first *tokens*)) :session sid))))
      (say "mac sends its own Mcp-Session-Id -> ~A" status)
      (check "its owner still can" (eql 200 status)))
    (check "win's own session is untouched" (string= "you are win" (call win "whoami")))))

(defun section-failure ()
  (banner "4. A client without a token: the condition, and a restart that supplies one")
  (let ((attempts 0))
    (flet ((connect-with-retry (token)
             ;; mcp-protocol's own RETRY / USE-VALUE would resend on the same
             ;; transport, whose headers are fixed: a new token means a new client.
             (loop
               (restart-case (return (connect token))
                 (use-token (new)
                   :report "Connect again with another bearer token."
                   (setf token new))))))
      (let ((client
              (handler-bind ((mcp:mcp-error
                               (lambda (c)
                                 (incf attempts)
                                 (say "signalled ~S: ~A" (type-of c) c)
                                 (say "restarts: ~{~(~A~)~^, ~}"
                                      (remove-duplicates (mapcar #'restart-name (compute-restarts c))
                                                         :from-end t))
                                 (when (= attempts 1)
                                   (say "handler: invoke USE-TOKEN with the mac token")
                                   (invoke-restart 'use-token (car (first *tokens*)))))))
                (connect-with-retry nil))))
        (check "the first connect signalled MCP-ERROR, the restart connected" (= attempts 1))
        (let ((text (call client "whoami")))
          (say "whoami -> ~A" text)
          (check "after the restart the caller is mac" (string= text "you are mac")))))))

(defun run-demos ()
  "Run every section; T when every check passed."
  (setf *checks* '())
  (let* ((http-server-protocol:*http-server-backend* nil)
         (handle (mcp:mcp-serve (make-server)
                                :backend (mbsh:make-streamable-http-mcp-backend)
                                :port 0
                                :authenticate (mbsh:bearer-authenticator *tokens*)))
         (*port* (http-server-protocol:server-port handle)))
    (banner (format nil "mcp-backend-streamable-http ~A: MCP over HTTP with bearer tokens"
                    (asdf:component-version (asdf:find-system "mcp-backend-streamable-http"))))
    (say "no *http-server-backend* bound: served on ~(~A~)" (type-of handle))
    (check "mcp-serve picked http-server-backend-async"
           (typep handle 'http-server-backend-async:async-server))
    (unwind-protect
         (with-async-http ()
           (multiple-value-bind (mac win) (section-principals)
             (section-refused)
             (section-sessions mac win))
           (section-failure))
      (http-server-protocol:stop handle))
    (let ((failed (count nil *checks* :key #'cdr)))
      (banner (format nil "~D checks, ~D failed" (length *checks*) failed))
      (zerop failed))))
