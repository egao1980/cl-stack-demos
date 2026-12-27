;;;; harness-demos-http-server-async: http-server-backend-async 0.1.0
;;;; (http-server-protocol#49) over real loopback connections.

(in-package #:harness-demos-http-server-async)

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *log* nil "The server's log stream for the current section.")

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun check (got want what)
  (incf *checks*)
  (unless (equal got want)
    (incf *mismatches*)
    (out "  MISMATCH ~a: got ~s, want ~s~%" what got want)))

(defmacro section (title &body body)
  `(progn (out "~%== ~a ==~%" ,title)
     (handler-case (progn ,@body)
       (error (e)
         (incf *mismatches*)
         (out "  SECTION FAILED: ~a~%" e)))))

(defun log-lines ()
  "The server log since the last call, one string per line."
  (let ((text (get-output-stream-string *log*)))
    (loop for start = 0 then (1+ end)
          for end = (position #\Newline text :start start)
          for line = (subseq text start end)
          unless (string= line "") collect line
          while end)))

(defun show-log ()
  (dolist (line (log-lines))
    (out "  server log: ~a~%" line)))

;;; Clients -------------------------------------------------------------------

(defun octets (string)
  (enc:encode-utf-8 string))

(defun wire (&rest lines)
  "LINES joined with CR LF, ending in an empty line."
  (format nil "~{~a~c~c~}~c~c"
          (loop for l in lines append (list l #\Return #\Newline))
          #\Return #\Newline))

(defun visible (octets)
  "OCTETS as text with CR LF shown as \\r\\n."
  (with-output-to-string (s)
    (loop for o across octets
          do (case o
               (13 (write-string "\\r" s))
               (10 (write-string "\\n" s) (terpri s) (write-string "    " s))
               (t (write-char (code-char o) s))))))

(defun raw-exchange (port request &key (wait 2))
  "Send REQUEST (a string) on a fresh io-socket connection and read until the
server closes or WAIT seconds pass.  → octets, and :CLOSED or :OPEN."
  (let ((stream (io:socket-connect "127.0.0.1" port :read-timeout wait :write-timeout wait))
        (got (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
    (unwind-protect
         (progn
           (write-sequence (octets request) stream)
           (finish-output stream)
           (let ((state (handler-case
                            (loop for b = (read-byte stream nil nil)
                                  while b do (vector-push-extend b got)
                                  finally (return :closed))
                          (io:io-timeout () :open))))
             (values (coerce got '(simple-array (unsigned-byte 8) (*))) state)))
      (close stream))))

(defun show-raw (port request &key (wait 1) note)
  (multiple-value-bind (got state) (raw-exchange port request :wait wait)
    (out "  ~@[~a~%  ~]reply (~d octets, connection ~(~a~)):~%    ~a~%"
         note (length got) state (visible got))
    (values got state)))

(defun count-of (needle octets)
  (let ((text (map 'string #'code-char octets)))
    (loop for start = 0 then (+ pos (length needle))
          for pos = (search needle text :start2 start)
          while pos count t)))

(defun body-text (body)
  (cond ((null body) "")
        ((stringp body) body)
        (t (enc:decode-utf-8-strict body))))

(defun fetch (method url &rest keys)
  "METHOD URL through the stack client.  → status, body text, response."
  (let ((r (apply #'http:request method url :timeout 10 :max-redirects 0 keys)))
    (values (hp:response-status r) (body-text (hp:response-body r)) r)))

;;; The app -------------------------------------------------------------------

(defun read-all (stream)
  (if (null stream)
      #()
      (let ((buf (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
        (loop for b = (read-byte stream nil nil) while b do (vector-push-extend b buf))
        buf)))

(defun demo-app (env)
  (let ((path (getf env :path-info)))
    (cond
      ((string= path "/hello")
       '(200 (:content-type "text/plain") ("hello from the async backend")))
      ((string= path "/echo")
       (let ((body (read-all (getf env :raw-body))))
         (list 200 '(:content-type "text/plain")
               (list (format nil "~a ~a: ~d octets, content-length ~s, ~s"
                             (getf env :request-method) path (length body)
                             (getf env :content-length)
                             (enc:decode-utf-8-strict (coerce body '(simple-array (unsigned-byte 8) (*)))))))))
      ((string= path "/stream")
       (lambda (respond)
         (let ((writer (funcall respond '(200 (:content-type "text/plain")))))
           (dolist (part '("one " "two " "three"))
             (funcall writer part))
           (funcall writer "" :close t))))
      ((string= path "/early")
       (error "the app failed before its head"))
      ((string= path "/late")
       (lambda (respond)
         (let ((writer (funcall respond '(200 (:content-type "text/plain")))))
           (funcall writer "partial ")
           (error "the app failed after its head"))))
      ((string= path "/slow")
       (sleep 0.6)
       '(200 (:content-type "text/plain") ("slow reply done")))
      ((string= path "/large")
       (list 200 '(:content-type "application/octet-stream")
             (make-array (* 32 1024 1024) :element-type '(unsigned-byte 8)
                                          :initial-element 120)))
      ((string= path "/env")
       (list 200 '(:content-type "text/plain")
             (list (format nil "~s ~s ~s ~s" (getf env :url-scheme) (getf env :server-protocol)
                           (getf env :request-uri) (getf env :query-string)))))
      (t (list 404 '(:content-type "text/plain") (list (format nil "no ~a" path)))))))

(defun serve-async (&rest keys &key (backend (async:make-async-backend)) &allow-other-keys)
  (let ((keys (copy-list keys)))
    (remf keys :backend)
    (apply #'srv:serve #'demo-app :backend backend :host "127.0.0.1" :port 0 :log *log* keys)))

;;; Sections -----------------------------------------------------------------

(defun url (port path &optional (scheme "http"))
  (format nil "~a://127.0.0.1:~d~a" scheme port path))

(defun demo-basics (port)
  (multiple-value-bind (status body) (fetch :get (url port "/hello"))
    (out "  GET /hello → ~d ~s~%" status body)
    (check status 200 "hello status"))
  (multiple-value-bind (status body) (fetch :post (url port "/echo") :content "café au lait")
    (out "  POST /echo with a Content-Length body → ~d ~s~%" status body)
    (check status 200 "echo status"))
  (multiple-value-bind (status body) (fetch :get (url port "/env?q=1"))
    (out "  GET /env?q=1 → ~d ~a  (url-scheme, protocol, request-uri, query)~%" status body))
  (multiple-value-bind (status body) (fetch :get (url port "/nope"))
    (out "  GET /nope → ~d ~s~%" status body)
    (check status 404 "404 status")))

(defun demo-keep-alive (port)
  (out "Three requests written in one go on one connection (pipelining).~%")
  (out "The server answers them in order on the same socket; the last one asks to close.~%")
  (let ((got (show-raw port (concatenate 'string
                                         (wire "GET /hello HTTP/1.1" "Host: x")
                                         (wire "POST /echo HTTP/1.1" "Host: x" "Content-Length: 3")
                                         "abc"
                                         (wire "GET /hello HTTP/1.1" "Host: x" "Connection: close")))))
    (check (count-of "HTTP/1.1 200 OK" got) 3 "three replies on one connection"))
  (out "~%A chunked request body, read by the app as :raw-body (:content-length is NIL):~%")
  (show-raw port (concatenate 'string
                              (wire "POST /echo HTTP/1.1" "Host: x" "Transfer-Encoding: chunked"
                                    "Connection: close")
                              (format nil "4~c~cWiki~c~c5~c~cpedia~c~c0~c~c~c~c"
                                      #\Return #\Newline #\Return #\Newline #\Return #\Newline
                                      #\Return #\Newline #\Return #\Newline #\Return #\Newline)))
  (out "~%HTTP/1.0: no keep-alive, the reply ends the connection:~%")
  (show-raw port (wire "GET /hello HTTP/1.0")))

(defun demo-streaming (port)
  (out "A delayed (function) response: the writer sends each chunk as it comes,~%")
  (out "and (funcall writer \"\" :close t) writes the last chunk 0\\r\\n\\r\\n.~%")
  (let ((got (show-raw port (wire "GET /stream HTTP/1.1" "Host: x" "Connection: close"))))
    (check (count-of (format nil "0~c~c~c~c" #\Return #\Newline #\Return #\Newline) got) 1
           "last chunk")))

(defun demo-errors (port)
  (out "An app error before the head: one 500, the connection stays usable.~%")
  (let ((got (show-raw port (concatenate 'string (wire "GET /early HTTP/1.1" "Host: x")
                                         (wire "GET /hello HTTP/1.1" "Host: x" "Connection: close")))))
    (check (count-of "HTTP/1.1 500" got) 1 "500 before the head")
    (check (count-of "HTTP/1.1 200" got) 1 "next request served"))
  (show-log)
  (out "~%An app error after the head: no last chunk, the connection is closed,~%")
  (out "so the client cannot take a cut body for a whole one.~%")
  (let ((got (show-raw port (wire "GET /late HTTP/1.1" "Host: x"))))
    (check (count-of (format nil "0~c~c~c~c" #\Return #\Newline #\Return #\Newline) got) 0
           "no last chunk after a late failure"))
  (show-log)
  (out "~%Bad framing (http-protocol's codec refuses it): 400, Connection: close, the app never runs.~%")
  (dolist (case '(("Content-Length and Transfer-Encoding"
                   "POST /echo HTTP/1.1" "Host: x" "Content-Length: 3" "Transfer-Encoding: chunked")
                  ("two Content-Length fields"
                   "POST /echo HTTP/1.1" "Host: x" "Content-Length: 3" "Content-Length: 3")
                  ("no Host on HTTP/1.1" "GET /hello HTTP/1.1")
                  ("HTTP/2 preface on the HTTP/1.1 port" "PRI * HTTP/2.0")))
    (multiple-value-bind (got state) (raw-exchange port (apply #'wire (rest case)))
      (let ((line (subseq (map 'string #'code-char got) 0 (or (position 13 got) 0))))
        (out "  ~38a → ~a, connection ~(~a~)~%" (first case) line state)))))

(defun demo-workers ()
  (out "(make-async-backend :max-workers 1): one connection is served at a time;~%")
  (out "the second waits in the listen backlog until the first ends.~%")
  (let ((s (serve-async :backend (async:make-async-backend :max-workers 1 :read-timeout 5))))
    (unwind-protect
         (let* ((port (srv:server-port s))
                (t0 (get-internal-real-time))
                (times '())
                (lock (cc:make-lock :name "demo"))
                (threads
                  (loop for i below 2
                        collect (cc:make-thread
                                 (lambda ()
                                   (raw-exchange port (wire "GET /slow HTTP/1.1" "Host: x" "Connection: close"))
                                   (cc:with-lock (lock)
                                     (push (/ (- (get-internal-real-time) t0)
                                              internal-time-units-per-second 1.0)
                                           times)))
                                 :name "demo client"))))
           (mapc #'cc:join-thread threads)
           (setf times (sort times #'<))
           (out "  two clients, each GET /slow (0.6 s): done after ~{~,1f s~^ and ~}~%" times)
           (check (> (second times) 1.1) t "second client waited for the first"))
      (srv:stop s)))
  (out "The default is 100 workers, so the same two clients finish together:~%")
  (let ((s (serve-async)))
    (unwind-protect
         (let* ((port (srv:server-port s))
                (t0 (get-internal-real-time))
                (threads (loop repeat 2
                               collect (cc:make-thread
                                        (lambda ()
                                          (raw-exchange port (wire "GET /slow HTTP/1.1" "Host: x" "Connection: close")))
                                        :name "demo client"))))
           (mapc #'cc:join-thread threads)
           (let ((elapsed (/ (- (get-internal-real-time) t0) internal-time-units-per-second 1.0)))
             (out "  both done after ~,1f s~%" elapsed)
             (check (< elapsed 1.1) t "parallel with the default cap")))
      (srv:stop s))))

(defun make-certificate (dir)
  (let ((crt (merge-pathnames "server.crt" dir))
        (key (merge-pathnames "server.key" dir)))
    (ensure-directories-exist crt)
    (uiop:run-program (list "openssl" "req" "-new" "-nodes" "-x509" "-days" "1"
                            "-newkey" "rsa:2048" "-subj" "/CN=127.0.0.1"
                            "-keyout" (namestring key) "-out" (namestring crt))
                      :error-output nil)
    (values crt key)))

(defun demo-tls ()
  (let ((dir (uiop:ensure-directory-pathname
              (merge-pathnames (format nil "harness-async-tls-~d/" (random 1000000))
                               (uiop:temporary-directory)))))
    (unwind-protect
         (multiple-value-bind (crt key) (make-certificate dir)
           (out "A throwaway self-signed certificate from the openssl CLI; :ssl-cert / :ssl-key on serve.~%")
           (let ((s (serve-async :ssl-cert crt :ssl-key key)))
             (unwind-protect
                  (let ((port (srv:server-port s))
                        (hp:*http-client* (hp:make-http-client hp:*http-backend* :verify nil)))
                    (multiple-value-bind (status body) (fetch :get (url port "/env" "https"))
                      (out "  GET https://127.0.0.1:~d/env (client :verify nil) → ~d ~a~%" port status body)
                      (check status 200 "TLS status"))
                    (multiple-value-bind (got state) (raw-exchange port (wire "GET /hello HTTP/1.1" "Host: x"))
                      (out "  plain HTTP on the TLS port → ~d reply octets, connection ~(~a~)~%"
                           (length got) state))
                    (show-log))
               (srv:stop s)))
           (out "~%Half a TLS config is refused before anything binds:~%")
           (handler-case (serve-async :ssl-cert crt)
             (srv:http-server-start-error (e)
               (out "  serve :ssl-cert only → ~a: ~a~%" (type-of e) e))))
      (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore))))

(defun demo-soft-stop ()
  (out "(stop server :soft t) while a request is running: the reply finishes, then the server ends.~%")
  (let* ((s (serve-async))
         (port (srv:server-port s))
         (reply nil)
         (client (cc:make-thread
                  (lambda ()
                    (setf reply (raw-exchange port (wire "GET /slow HTTP/1.1" "Host: x"))))
                  :name "demo client")))
    (sleep 0.2)
    (let ((t0 (get-internal-real-time)))
      (srv:stop s :soft t)
      (out "  stop :soft t returned after ~,1f s, running-p ~s~%"
           (/ (- (get-internal-real-time) t0) internal-time-units-per-second 1.0)
           (srv:running-p s)))
    (cc:join-thread client)
    (out "  the running request still got: ~s~%"
         (let* ((text (map 'string #'code-char reply))
                (end (search (format nil "~c~c~c~c" #\Return #\Newline #\Return #\Newline) text)))
           (if end (subseq text (+ end 4)) text)))
    (check (count-of "slow reply done" reply) 1 "soft stop finished the reply")
    (out "  start again binds the same port: ")
    (srv:start s)
    (out "~d, running-p ~s~%" (srv:server-port s) (srv:running-p s))
    (check (srv:server-port s) port "same port after restart")
    (srv:stop s)))

(defun serve-on (port)
  "SERVE on PORT, with a USE-OTHER-PORT restart around the bind."
  (restart-case (srv:serve #'demo-app :backend (async:make-async-backend)
                                      :host "127.0.0.1" :port port :log *log*)
    (use-other-port (other)
      :report "Listen on another port."
      (serve-on other))))

(defun demo-bind-failure ()
  (let ((first (serve-async)))
    (unwind-protect
         (let ((taken (srv:server-port first)))
           (out "Port ~d is taken by a running async server. SERVE on it again:~%" taken)
           (let ((second
                   (handler-bind ((srv:http-server-bind-error
                                    (lambda (e)
                                      (out "  signalled ~a: ~a~%" (type-of e) e)
                                      (out "  restarts: ~{~(~a~)~^, ~}~%"
                                           (mapcar #'restart-name (compute-restarts e)))
                                      (out "  handler-bind invokes USE-OTHER-PORT 0~%")
                                      (invoke-restart 'use-other-port 0))))
                     (serve-on taken))))
             (unwind-protect
                  (progn
                    (out "  the second server listens on ~d; GET /hello → ~d~%"
                         (srv:server-port second) (fetch :get (url (srv:server-port second) "/hello")))
                    (check (/= (srv:server-port second) taken) t "other port"))
               (srv:stop second))))
      (srv:stop first))))

(defun demo-write-timeout ()
  (out "(make-async-backend :max-workers 1 :write-timeout 1): client A asks for 32 MiB and~%")
  (out "reads nothing, so it holds the only worker. Client B asks for /hello.~%")
  (log-lines)
  (let* ((s (serve-async :backend (async:make-async-backend :max-workers 1 :write-timeout 1)))
         (port (srv:server-port s))
         (a (io:socket-connect "127.0.0.1" port :connect-timeout 5 :write-timeout 5)))
    (unwind-protect
         (progn
           (write-sequence (octets (wire "GET /large HTTP/1.1" "Host: x")) a)
           (finish-output a)
           (sleep 0.2)
           (let* ((t0 (get-internal-real-time))
                  (reply (raw-exchange port (wire "GET /hello HTTP/1.1" "Host: x" "Connection: close")
                                       :wait 10))
                  (elapsed (/ (- (get-internal-real-time) t0) internal-time-units-per-second 1.0)))
             (out "  B got its reply after ~,1f s: A's connection was dropped~%" elapsed)
             (check (count-of "hello from" reply) 1 "the second client was served")
             (check (< elapsed 5) t "the worker came back in time"))
           (show-log))
      (close a :abort t)
      (srv:stop s)))
  (out "The default is 20 s; NIL is no limit. Hunchentoot and HTTP/2 have the same option.~%"))

;;; Entry -----------------------------------------------------------------------

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun run-demos ()
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
  (let* ((*checks* 0) (*mismatches* 0)
         (*print-pretty* nil)
         (*log* (make-string-output-stream))
         (hp:*http-backend* (http-backend-async:make-async-backend))
         (hp:*http-client* (hp:make-http-client hp:*http-backend*)))
    (out "http-server-backend-async ~a, http-server-protocol ~a,~%"
         (version-of "http-server-backend-async") (version-of "http-server-protocol"))
    (out "http-protocol ~a, io-socket ~a, event-backend-libuv ~a; client http-backend-async ~a~%"
         (version-of "http-protocol") (version-of "io-socket")
         (version-of "event-backend-libuv") (version-of "http-backend-async"))
    (out "(~a ~a)~%" (lisp-implementation-type) (lisp-implementation-version))
    (let ((s (serve-async)))
      (unwind-protect
           (let ((port (srv:server-port s)))
             (section "1. serve :backend (make-async-backend) on port 0"
               (out "  ~s on ~a:~d (the port the OS chose), running-p ~s~%"
                    (type-of s) (srv:server-host s) port (srv:running-p s))
               (demo-basics port))
             (section "2. Keep-alive, pipelining, chunked request bodies" (demo-keep-alive port))
             (section "3. Streaming a reply" (demo-streaming port))
             (section "4. Error rules" (demo-errors port)))
        (srv:stop s)))
    (section "5. The worker cap" (demo-workers))
    (section "6. TLS" (demo-tls))
    (section "7. Soft stop and restart" (demo-soft-stop))
    (section "8. Bind failure: condition and restart" (demo-bind-failure))
    (section "9. A client that stops reading" (demo-write-timeout))
    (out "~%~d checks, ~d mismatches~%" *checks* *mismatches*)
    (zerop *mismatches*)))
