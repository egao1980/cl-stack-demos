(in-package #:harness-demos-mcp-http-stream)

;;; mcp-backend-streamable-http 0.8.0 (#11): the client reads SSE as it
;;; arrives. Three servers on loopback, each a small Clack app on
;;; http-server-backend-async:
;;;   1. a streamable HTTP server that asks the client for its roots in the
;;;      middle of a tools/call and waits for the answer before it goes on;
;;;   2. one that offers a GET stream (tools/list_changed, a ping);
;;;   3. a legacy 2024-11-05 HTTP+SSE server (GET stream + endpoint POSTs).
;;; The client is mcp-protocol's MCP-CONNECT over http-backend-async x libuv.

(defvar *checks* '() "(claim . ok) of every CHECK, newest first.")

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

(defmacro with-app ((url app) &body body)
  "BODY with URL naming APP served on a fresh loopback port."
  (let ((srv (gensym "SRV")))
    `(let* ((,srv (http-server-protocol:serve ,app :port 0
                                              :backend (http-server-backend-async:make-async-backend)))
            (,url (format nil "http://127.0.0.1:~D/" (http-server-protocol:server-port ,srv))))
       (unwind-protect (progn ,@body)
         (http-server-protocol:stop ,srv)))))

(defun obj (&rest kvs) (apply #'mcp:json-object kvs))

(defun sse (json)
  (sse-protocol:encode-sse-event (sse-protocol:make-sse-event :event "message" :data json)))

(defun seconds-since (start)
  (float (/ (- (get-internal-real-time) start) internal-time-units-per-second)))

(defun text-result (text id)
  (rpc-protocol:encode-response (obj "content" (vector (obj "type" "text" "text" text))) :id id))

(defun tool-text (result)
  (format nil "~{~A~}" (map 'list (lambda (c) (gethash "text" c)) (gethash "content" result))))

(defun make-server ()
  "A plain MCP server: one tool, `echo`."
  (let ((server (make-instance 'mcp:mcp-server :name "stream-demo" :version "0.1.0")))
    (mcp:register-tool
     server
     (mcp:make-mcp-tool "echo"
                        :description "-> its text argument."
                        :input-schema (obj "type" "object"
                                           "properties" (obj "text" (obj "type" "string")))
                        :handler (lambda (args) (format nil "echo: ~A" (gethash "text" args)))))
    server))

(defun client-answer-p (msg)
  "MSG is a client's answer to a server request: no method."
  (and (hash-table-p msg) (not (nth-value 1 (gethash "method" msg)))))

(defun streamable-app (&key on-call on-get on-answer)
  "MAKE-MCP-APP over MAKE-SERVER, except: a tools/call for `scan` is answered
by (funcall ON-CALL write id) on a streamed SSE 200; a GET, when ON-GET is
given, by (funcall ON-GET write); a client's answer calls ON-ANSWER, -> 202."
  (let ((inner (mbsh:make-mcp-app (make-server)
                                  :session-id-function (let ((n 0))
                                                         (lambda () (format nil "s-~D" (incf n)))))))
    (flet ((stream-with (fn)
             (lambda (responder)
               (let ((write (funcall responder '(200 (:content-type "text/event-stream"
                                                      :cache-control "no-cache")))))
                 (unwind-protect (funcall fn (lambda (json) (funcall write (sse json))))
                   (ignore-errors (funcall write "" :close t)))))))
      (lambda (env)
        (if (eq :get (getf env :request-method))
            (if on-get
                (stream-with on-get)
                (funcall inner env))
            (let* ((text (http-server-protocol:request-body-text env))
                   (msg (ignore-errors (rpc-protocol:decode-message text))))
              (cond
                ((client-answer-p msg)
                 (when on-answer (funcall on-answer msg))
                 '(202 () ("")))
                ((and on-call (hash-table-p msg)
                      (equal "tools/call" (gethash "method" msg))
                      (equal "scan" (gethash "name" (gethash "params" msg))))
                 (let ((id (gethash "id" msg)))
                   (stream-with (lambda (write) (funcall on-call write id)))))
                (t (funcall inner (list* :raw-body text env))))))))))

;;; 1. A server request answered while its POST stream is open

(defun section-post-stream ()
  (banner "1. A server request answered while its POST stream is still open")
  (let ((answered (cp:make-semaphore)) (answer nil) (events '()))
    (with-app (url (streamable-app
                    :on-call (lambda (write id)
                               (funcall write (rpc-protocol:encode-notification
                                               "notifications/message"
                                               (obj "level" "info" "data" "scan: asking for roots")))
                               (funcall write (rpc-protocol:encode-request "roots/list" (obj) :id "srv-1"))
                               ;; The server waits for the answer before it goes on.
                               (funcall write
                                        (text-result
                                         (if (cp:wait-on-semaphore answered :timeout 5)
                                             (format nil "scanned ~A"
                                                     (gethash "uri" (elt (gethash "roots" (gethash "result" answer)) 0)))
                                             "no answer from the client")
                                         id)))
                    :on-answer (lambda (msg) (setf answer msg) (cp:signal-semaphore answered))))
      (let ((client (mcp:mcp-connect :url url :name "demo-client" :era :legacy
                                     :roots (list (mcp:make-mcp-root "file:///home/demo/project"))
                                     :log-handler (lambda (m)
                                                    (declare (ignore m))
                                                    (push :log events)))))
        (mcp:mcp-initialize client)
        (say "transport: ~(~A~)" (mbsh:transport-kind (mcp:mcp-client-transport client)))
        (let* ((start (get-internal-real-time))
               (text (tool-text (mcp:call-tool client "scan" (obj))))
               (took (seconds-since start)))
          (say "scan -> ~A (~,2F s)" text took)
          (check "the server got roots/list's answer before it ended the stream"
                 (string= text "scanned file:///home/demo/project"))
          (check "the answer was POSTed at once (no wait for a timeout)" (< took 2.5))
          (check "the log notification reached the handler during the call" (equal events '(:log))))
        (say "echo still works on the same client -> ~A"
             (tool-text (mcp:call-tool client "echo" (obj "text" "hi"))))))))

;;; 2. The GET stream

(defun section-get-stream ()
  (banner "2. The GET stream: the server's messages between calls")
  (let ((changed (cp:make-semaphore)) (answered (cp:make-semaphore))
        (release (cp:make-semaphore)) (answer nil))
    (with-app (url (streamable-app
                    :on-get (lambda (write)
                              (funcall write (rpc-protocol:encode-notification
                                              "notifications/tools/list_changed" (obj)))
                              (funcall write (rpc-protocol:encode-request "ping" (obj) :id "g-1"))
                              (cp:wait-on-semaphore release :timeout 10))
                    :on-answer (lambda (msg) (setf answer msg) (cp:signal-semaphore answered))))
      (let ((client (mcp:mcp-connect :url url :name "demo-client" :era :legacy
                                     :on-tools-changed (lambda (c)
                                                         (declare (ignore c))
                                                         (cp:signal-semaphore changed)))))
        (mcp:mcp-initialize client)
        (let ((stream (mbsh:open-server-stream client)))
          (unwind-protect
               (progn
                 (say "open-server-stream -> ~(~A~), open: ~A" (type-of stream)
                      (mbsh:server-stream-open-p stream))
                 (check "tools/list_changed on the GET stream reached :on-tools-changed"
                        (cp:wait-on-semaphore changed :timeout 3))
                 (check "the server's ping on the GET stream was answered by POST"
                        (and (cp:wait-on-semaphore answered :timeout 3)
                             (equal "g-1" (gethash "id" answer))))
                 (let ((start (get-internal-real-time)))
                   (mbsh:close-server-stream stream)
                   (say "close-server-stream took ~,2F s; open: ~A"
                        (seconds-since start) (mbsh:server-stream-open-p stream))
                   (check "close does not wait for the server to end the stream"
                          (and (< (seconds-since start) 2)
                               (not (mbsh:server-stream-open-p stream))))))
            (cp:signal-semaphore release)
            (mbsh:close-server-stream stream))))))
  (with-app (url (mbsh:make-mcp-app (make-server) :session-id-function (constantly nil)))
    (let ((client (mcp:mcp-connect :url url :name "demo-client" :era :legacy)))
      (mcp:mcp-initialize client)
      (let ((stream (mbsh:open-server-stream client)))
        (say "a server without a GET stream (405) -> ~S" stream)
        (check "open-server-stream is NIL when the server offers none" (null stream))))))

;;; 3. Legacy HTTP+SSE (2024-11-05)

(defun legacy-app (server stopped)
  "A 2024-11-05 server for SERVER: POST / -> 405; GET / -> SSE whose first
event is `endpoint` (one session per GET), then that session's responses;
POST /messages?sessionId=N -> 202, the response queued on session N's stream.
Runs until (funcall STOPPED) is true. -> (values app posts), POSTS -> the
POST URIs seen, oldest first."
  (let ((sessions (make-hash-table :test 'equal)) ; id -> (queue . semaphore)
        (lock (cp:make-lock :name "legacy-sessions")) (n 0) (posts '()))
    (flet ((enqueue (sid json)
             (let ((s (cp:with-lock (lock) (gethash sid sessions))))
               (when s
                 (cp:with-lock (lock) (setf (car s) (append (car s) (list json))))
                 (cp:signal-semaphore (cdr s)))))
           (take (s) (cp:with-lock (lock) (pop (car s)))))
      (values
       (lambda (env)
         (let ((method (getf env :request-method)) (path (getf env :path-info)))
           (cond
             ((and (eq method :get) (equal path "/"))
              (let* ((sid (cp:with-lock (lock) (format nil "legacy-~D" (incf n))))
                     (s (cons '() (cp:make-semaphore))))
                (cp:with-lock (lock) (setf (gethash sid sessions) s))
                (lambda (responder)
                  (let ((write (funcall responder '(200 (:content-type "text/event-stream"
                                                         :cache-control "no-cache")))))
                    (funcall write (sse-protocol:encode-sse-event
                                    (sse-protocol:make-sse-event
                                     :event "endpoint"
                                     :data (format nil "/messages?sessionId=~A" sid))))
                    (loop until (funcall stopped)
                          do (when (cp:wait-on-semaphore (cdr s) :timeout 0.2)
                               (let ((json (take s)))
                                 (when (and json (not (ignore-errors (funcall write (sse json)) t)))
                                   (return)))))
                    (cp:with-lock (lock) (remhash sid sessions))
                    (ignore-errors (funcall write "" :close t))))))
             ((and (eq method :post) (equal path "/messages"))
              (let* ((uri (getf env :request-uri))
                     (sid (subseq uri (1+ (position #\= uri))))
                     (msg (rpc-protocol:decode-message (http-server-protocol:request-body-text env)))
                     (rpc-method (gethash "method" msg))
                     (id (gethash "id" msg)))
                (cp:with-lock (lock) (push uri posts))
                (when (and rpc-method (nth-value 1 (gethash "id" msg)))
                  (enqueue
                   sid
                   (handler-case
                       (let ((mcp:*mcp-session* sid))
                         (rpc-protocol:encode-response
                          (mcp:dispatch-mcp-method server rpc-method (or (gethash "params" msg) (obj)))
                          :id id))
                     (mcp:mcp-error (c)
                       (rpc-protocol:encode-error-response
                        (or (mcp:mcp-error-code c) rpc-protocol:+internal-error+)
                        (or (mcp:mcp-error-message c) "error")
                        :id id :data (mcp:mcp-error-data c))))))
                '(202 () (""))))
             (t '(405 (:content-type "text/plain" :allow "GET") ("Method Not Allowed"))))))
       (lambda () (cp:with-lock (lock) (reverse posts)))))))

(defun section-legacy (url posts)
  (banner "3. A legacy HTTP+SSE server (2024-11-05) is spoken")
  (let* ((client (mcp:mcp-connect :url url :name "demo-client"))
         (transport (mcp:mcp-client-transport client)))
    (mcp:mcp-initialize client)
    (say "POST / -> 405, GET probe -> endpoint; transport: ~(~A~)" (mbsh:transport-kind transport))
    (check "the client switched to HTTP+SSE" (eq :sse (mbsh:transport-kind transport)))
    (let ((names (mapcar #'mcp:mcp-tool-name (mcp:list-tools client)))
          (text (tool-text (mcp:call-tool client "echo" (obj "text" "over the old transport")))))
      (say "tools/list -> ~S" names)
      (say "echo -> ~A" text)
      (check "calls work, responses matched by id on the GET stream"
             (and (equal names '("echo")) (string= text "echo: over the old transport"))))
    (let ((uris (funcall posts)))
      (say "POSTs: ~D, all to ~S" (length uris) (first uris))
      (check "every message went to the endpoint, query kept"
             (and uris (every (lambda (u) (equal u "/messages?sessionId=legacy-1")) uris))))
    (rpc-protocol:rpc-close transport)
    (say "rpc-protocol:rpc-close closed the stream and its reader")
    client))

;;; 4. The failure path

(defun section-failure (legacy-url)
  (banner "4. No endpoint: MCP-TRANSPORT-UNSUPPORTED, and a restart that picks another URL")
  (with-app (bad-url (lambda (env)
                       (declare (ignore env))
                       '(405 (:content-type "text/plain") ("Method Not Allowed"))))
    (let ((attempts 0))
      (flet ((connect (url)
               (loop
                 (restart-case
                     (let ((client (mcp:mcp-connect :url url :name "demo-client")))
                       (mcp:mcp-initialize client)
                       (return client))
                   (use-url (new)
                     :report "Connect to another MCP server URL."
                     (setf url new))))))
        (let ((client
                (handler-bind ((mbsh:mcp-transport-unsupported
                                 (lambda (c)
                                   (incf attempts)
                                   (say "signalled ~S (an mcp-error: ~A)" (type-of c) (typep c 'mcp:mcp-error))
                                   (say "  status ~A, transport ~S"
                                        (mbsh:mcp-transport-unsupported-status c)
                                        (mbsh:mcp-transport-unsupported-transport c))
                                   (when (= attempts 1)
                                     (say "handler: invoke USE-URL with the legacy server")
                                     (invoke-restart 'use-url legacy-url)))))
                  (connect bad-url))))
          (check "405 with no endpoint signalled MCP-TRANSPORT-UNSUPPORTED once" (= attempts 1))
          (let ((text (tool-text (mcp:call-tool client "echo" (obj "text" "after the restart")))))
            (say "echo -> ~A" text)
            (check "after the restart the client talks to the legacy server"
                   (string= text "echo: after the restart")))
          (rpc-protocol:rpc-close (mcp:mcp-client-transport client)))))))

;;; 0.9.0: MCP-SERVE itself. The three sections below run a real server.

(defclass counting-server (mcp:mcp-server)
  ((ended :initform 0 :accessor ended-sessions))
  (:documentation "Counts the sessions that ended."))

(defmethod mcp:mcp-session-ended ((server counting-server) session)
  (declare (ignore session))
  (incf (ended-sessions server)))

(defun make-work-server ()
  "Tools: `count` reports progress while it works, `whoami` names its caller,
`query` has its region mirrored into a header."
  (let ((server (make-instance 'counting-server :name "work" :version "1")))
    (flet ((tool (name schema handler)
             (mcp:register-tool server (mcp:make-mcp-tool name :input-schema schema
                                                               :handler handler))))
      (tool "count" (obj "type" "object")
            (lambda (args)
              (declare (ignore args))
              (loop for i from 1 to 3
                    do (mcp:send-progress server i :progress-token "count")
                       (sleep 0.2))
              "counted to 3"))
      (tool "whoami" (obj "type" "object")
            (lambda (args)
              (declare (ignore args))
              (gethash "sub" rpc-protocol:*rpc-principal*)))
      (tool "query"
            (obj "type" "object"
                 "properties" (obj "region" (obj "type" "string" "x-mcp-header" "Region")))
            (lambda (args) (format nil "rows from ~A" (gethash "region" args)))))
    server))

(defmacro with-served ((url server &rest keys) &body body)
  "BODY with URL naming SERVER served by MCP-SERVE on a fresh loopback port."
  (let ((http (gensym "HTTP")))
    `(let ((,http (mcp:mcp-serve ,server :port 0 ,@keys)))
       (unwind-protect
            (let ((,url (format nil "http://127.0.0.1:~D/"
                                (http-server-protocol:server-port ,http))))
              ,@body)
         (http-server-protocol:stop ,http)))))

;;; 5. The server sends progress while the tool runs

(defun section-server-streams ()
  (banner "5. mcp-serve sends progress while the tool runs")
  (with-served (url (make-work-server))
    (let* ((start (get-internal-real-time))
           (arrivals '())
           (client (mcp:mcp-connect :url url
                                    :progress-handler
                                    (lambda (&rest args)
                                      (declare (ignore args))
                                      (let ((at (seconds-since start)))
                                        (push at arrivals)
                                        (say "progress ~D at ~,2F s" (length arrivals) at)))))
           (text (tool-text (mcp:call-tool client "count" (obj))))
           (end (seconds-since start)))
      (say "count -> ~A at ~,2F s" text end)
      (check "three progress messages arrived" (= 3 (length arrivals)))
      (check "the first one came at least 0.3 s before the result"
             (and arrivals (< (car (last arrivals)) (- end 0.3)))))))

;;; 6. A principal that is a fresh object per request, and the end of a session

(defun claims (env)
  "Stands for a JWT check: a fresh claims table for each request."
  (let ((header (http-server-protocol:request-header env "Authorization")))
    (when header
      (obj "sub" (subseq header (length "Bearer "))))))

(defun same-subject-p (opener caller)
  (equal (gethash "sub" opener) (gethash "sub" caller)))

(defun section-principals ()
  (banner "6. :principal-test, and a session that ends with its client")
  (let ((server (make-work-server)))
    (with-served (url server :authenticate #'claims :principal-test #'same-subject-p
                      ;; the demo loads no secrets backend; real servers do not
                      ;; hand out ids that can be guessed
                             :session-id-function (constantly "demo-session"))
      (flet ((connect (user)
               (mcp:mcp-connect :url url :era :legacy
                                :headers `(("Authorization" . ,(format nil "Bearer ~A" user))))))
        (let* ((ann (connect "ann"))
               (bob (connect "bob"))
               (ann-transport (mcp:mcp-client-transport ann)))
          (mcp:mcp-initialize ann)
          (say "ann opened session ~A" (mbsh:transport-session-id ann-transport))
          (say "whoami -> ~A" (tool-text (mcp:call-tool ann "whoami" (obj))))
          (check "ann's next request is still ann's, with a new claims table"
                 (equal "ann" (tool-text (mcp:call-tool ann "whoami" (obj)))))
          ;; bob got hold of the session id
          (setf (mbsh:transport-session-id (mcp:mcp-client-transport bob))
                (mbsh:transport-session-id ann-transport))
          (check "bob cannot use it"
                 (handler-case (progn (mcp:call-tool bob "whoami" (obj)) nil)
                   (mcp:mcp-error (c)
                     (say "bob with ann's session id: ~A" c)
                     t)))
          (rpc-protocol:rpc-close ann-transport)
          (check "rpc-close ended the session on the server (mcp-session-ended ran)"
                 (= 1 (ended-sessions server))))))))

;;; 7. A tool parameter in a header

(defun section-param-headers ()
  (banner "7. x-mcp-header: a gateway can route on a tool parameter")
  (let ((regions '()))
    (with-served (url (make-work-server)
                      ;; stands for the gateway: it reads headers, never the body
                      :authenticate (lambda (env)
                                      (push (http-server-protocol:request-header
                                             env "Mcp-Param-Region")
                                            regions)
                                      :anyone))
      (let ((client (mcp:mcp-connect :url url :era :modern)))
        (mcp:list-tools client)
        (dolist (region '("us-west1" "Köln"))
          (let ((text (tool-text (mcp:call-tool client "query" (obj "region" region)))))
            (say "query ~A -> ~A; Mcp-Param-Region: ~A" region text (first regions))))
        (check "the header has the argument, Base64 when it is not plain ASCII"
               (equal '("=?base64?S8O2bG4=?=" "us-west1") (subseq regions 0 2)))))))

(defun raw-call (version port)
  "The octets of a tools/call POST for the tool `work`."
  (let* ((params (obj "name" "work"
                      "_meta" (obj "io.modelcontextprotocol/protocolVersion" version
                                   "io.modelcontextprotocol/clientCapabilities" (obj))))
         (body (rpc-protocol:encode-request "tools/call" params :id 1)))
    (encoding-protocol:encode
     (format nil "~{~a~c~c~}~a"
             (loop for line in (list "POST / HTTP/1.1" (format nil "Host: 127.0.0.1:~d" port)
                                     "Content-Type: application/json"
                                     "Accept: application/json, text/event-stream"
                                     (format nil "MCP-Protocol-Version: ~a" version)
                                     "Mcp-Method: tools/call" "Mcp-Name: work"
                                     (format nil "Content-Length: ~d" (length body)) "")
                   append (list line #\Return #\Newline))
             body)
     :encoding :utf-8)))

(defun section-hang-up ()
  (banner "8. A client that hangs up")
  (dolist (row '(("2026-07-28" :cancelled) ("2025-11-25" :finished)))
    (destructuring-bind (version expected) row
      (let* ((started (cp:make-semaphore)) (ended (cp:make-semaphore)) (how nil) (start 0)
             (server (make-instance 'mcp:mcp-server :name "patient" :version "1")))
        (mcp:register-tool
         server (mcp:make-mcp-tool
                 "work" :handler (lambda (args)
                                   (declare (ignore args))
                                   (cp:signal-semaphore started)
                                   ;; two seconds of work that looks up now and then
                                   (setf how (loop repeat 40
                                                   when (mcp:mcp-request-cancelled-p)
                                                     return :cancelled
                                                   do (sleep 0.05)
                                                   finally (return :finished)))
                                   (cp:signal-semaphore ended)
                                   "done")))
        (let ((http (mcp:mcp-serve server :port 0)))
          (unwind-protect
               (let* ((port (http-server-protocol:server-port http))
                      (socket (io-socket:socket-connect "127.0.0.1" port :connect-timeout 5)))
                 (write-sequence (raw-call version port) socket)
                 (finish-output socket)
                 (cp:wait-on-semaphore started :timeout 5)
                 (setf start (get-internal-real-time))
                 (close socket)
                 (cp:wait-on-semaphore ended :timeout 5)
                 (say "~A: the client closed its connection; the tool ~(~A~) after ~,1F s"
                      version how (seconds-since start)))
            (http-server-protocol:stop http)))
        (check (format nil "~A: ~:[the request goes on~;the request is cancelled~]"
                       version (eq expected :cancelled))
               (eq how expected))))))

(defun run-demos ()
  "Run every section; T when every check passed."
  (setf *checks* '())
  (banner (format nil "mcp-backend-streamable-http ~A: MCP over HTTP, client and server"
                  (asdf:component-version (asdf:find-system "mcp-backend-streamable-http"))))
  (with-async-http ()
    (section-post-stream)
    (section-get-stream)
    (let ((stopped nil))
      (multiple-value-bind (app posts) (legacy-app (make-server) (lambda () stopped))
        (with-app (url app)
          (unwind-protect
               (progn (section-legacy url posts)
                      (section-failure url))
            (setf stopped t)))))
    (section-server-streams)
    (section-principals)
    (section-param-headers)
    (section-hang-up))
  (let ((failed (count nil *checks* :key #'cdr)))
    (banner (format nil "~D checks, ~D failed" (length *checks*) failed))
    (zerop failed)))
