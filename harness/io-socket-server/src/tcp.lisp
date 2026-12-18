(in-package #:harness-demos-io-socket-server)

;;; TCP listeners (io-socket 0.5.0, io-protocol#19): demos 1 to 5.

(defun echo-reply (line) (format nil "echo: ~a" line))

(defun echo-session (stream &key (guard t))
  "Answer each line on STREAM with ECHO-REPLY until end of file. → (values
lines error): the lines served, and the error that ended the session, if any.
GUARD NIL: errors pass to the caller's handlers."
  (let ((lines '()))
    (flet ((serve ()
             (loop for line = (read-line-octets stream)
                   while line
                   do (push line lines)
                      (write-line-octets (echo-reply line) stream))))
      (if guard
          (handler-case (serve)
            (error (e) (return-from echo-session (values (nreverse lines) e))))
          (serve)))
    (values (nreverse lines) nil)))

(defun peer-port (stream)
  (usocket:get-peer-port (ios:deadline-stream-socket stream)))

(defun local-port (stream)
  (usocket:get-local-port (ios:deadline-stream-socket stream)))

(defun echo-client (host port lines)
  "Connect, send LINES, read a reply to each. → (local-port replies)."
  (let ((c (ios:socket-connect host port :connect-timeout 5 :read-timeout 5 :write-timeout 5)))
    (unwind-protect
         (list (local-port c)
               (loop for line in lines
                     collect (progn (write-line-octets line c)
                                    (read-line-octets c))))
      (close c :abort t))))

;;; ------------------------------------------------------------------
;;; Demo 1: WITH-LISTENER + SOCKET-ACCEPT, an echo server for 4 client threads

(defun demo-1 ()
  (banner "Demo 1: with-listener + socket-accept serve an echo protocol to 4 client threads")
  (let (listener-seen)
    (ios:with-listener (l "127.0.0.1" 0 :backlog 16)
      (setf listener-seen l)
      (let ((port (ios:socket-listener-port l)))
        (note "listener ~a, host ~a, port ~a (port 0 → picked by the OS)"
              (class-name (class-of l)) (address-string (ios:socket-listener-host l)) port)
        (check "open-listener-p inside with-listener" (ios:open-listener-p l))
        (let* ((clients
                 (loop for k from 1 to 4
                       collect (let ((k k))
                                 (spawn (format nil "echo client ~d" k)
                                        (lambda ()
                                          (echo-client "127.0.0.1" port
                                                       (loop for j from 1 to 3
                                                             collect (format nil "client ~d line ~d" k j))))))))
               (handlers
                 (loop repeat 4
                       collect (let ((s (ios:socket-accept l :timeout 5 :read-timeout 5 :write-timeout 5)))
                                 (let ((peer (peer-port s)))
                                   (spawn (format nil "echo handler for ~d" peer)
                                          (lambda ()
                                            (unwind-protect (list peer (echo-session s) (type-of s))
                                              (close s)))))))))
          (section "server side: one handler thread per accepted deadline-stream")
          (let ((served (mapcar (lambda (h) (join-within h 10)) handlers)))
            (loop for (peer lines type) in served
                  for i from 1
                  do (note "conn ~d  ~a from peer port ~d  served ~d lines"
                           i type peer (length lines)))
            (section "client side: each thread's replies")
            (let ((results (mapcar (lambda (c) (join-within c 10)) clients)))
              (loop for (lport replies) in results
                    for k from 1
                    do (note "client ~d (port ~d): ~{~s~^, ~}" k lport replies))
              (check "every client got 3 replies, each \"echo: <its line>\""
                     (loop for (nil replies) in results
                           for k from 1
                           always (equal replies
                                         (loop for j from 1 to 3
                                               collect (echo-reply (format nil "client ~d line ~d" k j))))))
              (check "the server saw the same 4 client ports"
                     (equal (sort (mapcar #'first served) #'<)
                            (sort (mapcar #'first results) #'<))))))))
    (check "with-listener closed the listener on exit (open-listener-p → NIL)"
           (not (ios:open-listener-p listener-seen)))
    (note "printed after exit: ~a" listener-seen))

  (section "an accepted connection whose client stays silent: its read-timeout")
  (ios:with-listener (l "127.0.0.1" 0)
    (let* ((port (ios:socket-listener-port l))
           (release (list nil))
           (client (spawn "silent client"
                          (lambda ()
                            (let ((c (ios:socket-connect "127.0.0.1" port :connect-timeout 5)))
                              (unwind-protect
                                   (loop until (car release) repeat 400 do (sleep 0.01))
                                (close c :abort t))
                              :closed))))
           (s (ios:socket-accept l :timeout 5 :read-timeout 0.5)))
      (unwind-protect
           (multiple-value-bind (r secs) (timed (read-byte s))
             (note "read-byte on the accepted stream (read-timeout 0.5) → ~a after ~,2f s"
                   (describe-condition r) secs)
             (check "IO-READ-TIMEOUT, operation :READ, 0.5 s"
                    (and (typep r 'ios:io-read-timeout)
                         (eq :read (ios:io-timeout-operation r))
                         (eql 0.5 (ios:io-timeout-seconds r)))))
        (setf (car release) t)
        (close s :abort t)
        (join-within client 5)))))

;;; ------------------------------------------------------------------
;;; Demo 2: IO-ACCEPT-TIMEOUT and the EXTEND-DEADLINE restart

(defun late-client (port delay)
  "A client that connects after DELAY seconds and sends octet 42."
  (spawn "late client"
         (lambda ()
           (sleep delay)
           (let ((c (ios:socket-connect "127.0.0.1" port :connect-timeout 5)))
             (unwind-protect (progn (write-byte 42 c) (force-output c) (sleep 0.3) t)
               (close c :abort t))))))

(defun demo-2 ()
  (banner "Demo 2: io-accept-timeout and the extend-deadline restart")
  (ios:with-listener (l "127.0.0.1" 0)
    (section "no client, (socket-accept l :timeout 0.3)")
    (multiple-value-bind (r secs) (timed (ios:socket-accept l :timeout 0.3))
      (note "→ ~a" (describe-condition r))
      (note "after ~,3f s; operation ~s, seconds ~s" secs
            (ignore-errors (ios:io-timeout-operation r)) (ignore-errors (ios:io-timeout-seconds r)))
      (check "IO-ACCEPT-TIMEOUT is an IO-TIMEOUT, an io-protocol IO-ERROR and a STREAM-ERROR"
             (and (typep r 'ios:io-accept-timeout) (typep r 'ios:io-timeout)
                  (typep r 'io-protocol:io-error) (typep r 'stream-error)))
      (check "it came after about 0.3 s" (< 0.25 secs 0.8)))

    (section "client arrives after 1.0 s; accept :timeout 0.3; handler invokes extend-deadline 0.5")
    (let* ((t0 (now))
           (client (late-client (ios:socket-listener-port l) 1.0))
           (extensions '())
           (s (handler-bind ((ios:io-accept-timeout
                               (lambda (c)
                                 (push (- (now) t0) extensions)
                                 (note "timeout #~d at ~,2f s: ~a → (extend-deadline 0.5 c)"
                                       (length extensions) (- (now) t0) c)
                                 (ios:extend-deadline 0.5 c))))
                (ios:socket-accept l :timeout 0.3 :read-timeout 5))))
      (unwind-protect
           (let ((b (read-byte s)))
             (note "accepted at ~,2f s after ~d extension~:p; first octet ~d"
                   (- (now) t0) (length extensions) b)
             (check "two extensions, then the connection" (and (= 2 (length extensions)) (eql 42 b))))
        (close s :abort t))
      (check "late client finished" (eq t (join-within client 5))))

    (section "with-io-deadline 0.4 around an accept with no timeout of its own")
    (multiple-value-bind (r secs) (timed (ios:with-io-deadline (0.4) (ios:socket-accept l)))
      (note "→ ~a after ~,3f s" (describe-condition r) secs)
      (check "IO-ACCEPT-TIMEOUT with seconds 0.4" (and (typep r 'ios:io-accept-timeout)
                                                       (eql 0.4 (ios:io-timeout-seconds r)))))

    (section "extend-deadline outside a timeout")
    (note "(extend-deadline 1) with no such restart active → ~s" (ios:extend-deadline 1))))

;;; ------------------------------------------------------------------
;;; Demo 3: CLOSE-LISTENER from another thread wakes a blocked acceptor

(defun demo-3 ()
  (banner "Demo 3: close-listener from another thread wakes blocked acceptors")
  (section "one acceptor blocked in (socket-accept l) with no timeout")
  (let* ((l (ios:socket-listen "127.0.0.1" 0))
         (acceptor (spawn "blocked acceptor" (lambda () (list :returned (ios:socket-accept l))))))
    (sleep 0.3)
    (note "after 0.3 s the acceptor is ~(~a~)" (task-state acceptor))
    (let ((t0 (now)))
      (multiple-value-bind (r secs) (timed (ios:close-listener l))
        (note "close-listener → ~s in ~d ms" r (ms secs)))
      (let* ((r (join-within acceptor 3))
             (woke (- (now) t0)))
        (note "acceptor returned ~s, ~d ms after close-listener was called" r (ms woke))
        (check "socket-accept returned NIL" (equal r '(:returned nil)))
        (check (format nil "woken in ~d ms, under the 500 ms fallback slice" (ms woke)) (< woke 0.45))))
    (multiple-value-bind (r secs) (timed (ios:socket-accept l :timeout 5))
      (note "socket-accept after close → ~s in ~d ms" r (ms secs)))
    (note "close-listener again → ~s (idempotent)" (ios:close-listener l)))

  (section "three acceptors on one listener")
  (let* ((l (ios:socket-listen "127.0.0.1" 0))
         (tasks (loop for i from 1 to 3
                      collect (spawn (format nil "acceptor ~d" i)
                                     (lambda () (list :returned (ios:socket-accept l)))))))
    (sleep 0.3)
    (let ((t0 (now)))
      (ios:close-listener l)
      (loop for task in tasks for i from 1
            do (let ((r (join-within task 3)))
                 (note "acceptor ~d → ~s at +~d ms" i r (ms (- (now) t0))))))
    (check "all three returned NIL" (every (lambda (task) (equal '(:returned nil) (task-result task))) tasks)))

  (section "a connection accepted before close-listener stays open")
  (let* ((l (ios:socket-listen "127.0.0.1" 0))
         (port (ios:socket-listener-port l))
         (go (list nil))
         (client (spawn "client across close"
                        (lambda ()
                          (let ((c (ios:socket-connect "127.0.0.1" port :connect-timeout 5 :read-timeout 5)))
                            (unwind-protect
                                 (progn (loop until (car go) repeat 500 do (sleep 0.01))
                                        (write-line-octets "still here" c)
                                        (read-line-octets c))
                              (close c :abort t))))))
         (s (ios:socket-accept l :timeout 5 :read-timeout 5)))
    (ios:close-listener l)
    (note "listener closed: ~a" l)
    (setf (car go) t)
    (unwind-protect (echo-session s) (close s))
    (let ((r (join-within client 5)))
      (note "client reply after the close: ~s" r)
      (check "the accepted connection still echoes" (equal r (echo-reply "still here"))))))

;;; ------------------------------------------------------------------
;;; Demo 4: TLS-ACCEPT with a self-signed certificate made at run time

(defun openssl (&rest args)
  (multiple-value-bind (code out err)
      (proc:run (cons "openssl" args) :output :string :error-output :string :timeout 30)
    (unless (zerop code)
      (error "openssl ~{~a~^ ~} failed (~d): ~a" args code err))
    (string-trim '(#\Newline #\Space) out)))

(defun make-self-signed (name)
  "→ (values cert-path key-path): an EC P-256 certificate for localhost, 1 day."
  (let ((cert (tmp-file (format nil "~a.crt" name)))
        (key (tmp-file (format nil "~a.key" name))))
    (openssl "req" "-x509" "-newkey" "ec" "-pkeyopt" "ec_paramgen_curve:prime256v1"
             "-nodes" "-keyout" key "-out" cert "-days" "1" "-subj" "/CN=localhost"
             "-addext" "subjectAltName=DNS:localhost,IP:127.0.0.1,IP:::1")
    (values cert key)))

(defvar *cert* nil)
(defvar *key* nil)

(defun tls-client-stream (port ca-file)
  "Connect and make a TLS client stream that verifies the server against
CA-FILE and the name localhost. → a TLS-STREAM."
  (let ((raw (ios:socket-connect "127.0.0.1" port :connect-timeout 5 :read-timeout 5 :write-timeout 5))
        (ok nil))
    (unwind-protect
         (prog1 (cl+ssl:with-global-context ((cl+ssl:make-context :verify-location ca-file
                                                                  :verify-mode cl+ssl:+ssl-verify-peer+)
                                             :auto-free-p t)
                  (ios:wrap-tls (ios:with-io-deadline (5)
                                  (cl+ssl:make-ssl-client-stream (ios:deadline-stream-fd raw)
                                                                 :hostname "localhost"
                                                                 :verify :required))
                                raw))
           (setf ok t))
      (unless ok (close raw :abort t)))))

(defun ssl-summary (thing)
  "A condition's type and its OpenSSL reason (no handle addresses)."
  (if (not (typep thing 'condition))
      (princ-to-string thing)
      (let* ((msg (substitute #\Space #\Newline (princ-to-string thing)))
             (at (search "SSL routines:" msg))
             (reason (if at
                         (let* ((tail (subseq msg (+ at (length "SSL routines:"))))
                                (colon (position #\: tail))
                                (rest (if colon (subseq tail (1+ colon)) tail))
                                (end (position #\: rest)))
                           (subseq rest 0 end))
                         msg))
             (verify (search "X509_V_ERR" msg)))
        (format nil "~s: ~a~@[ (~a)~]" (type-of thing) reason
                (and verify (subseq msg verify (position #\Space msg :start verify)))))))

(defun peer-common-names (tls)
  (cl+ssl:certificate-subject-common-names
   (cl+ssl:ssl-stream-x509-certificate (ios:tls-stream-ssl-stream tls))))

(defun read-from-silent-peer (port ca-file)
  (with-open-stream (raw (ios:socket-connect "127.0.0.1" port :connect-timeout 5))
    (cl+ssl:with-global-context ((cl+ssl:make-context :verify-location ca-file
                                                      :verify-mode cl+ssl:+ssl-verify-peer+)
                                 :auto-free-p t)
      (with-open-stream
          (tls (ios:with-io-deadline (5)
                 (ios:with-tls-io
                     (cl+ssl:make-ssl-client-stream raw :unwrap-stream-p nil
                                                        :hostname "localhost" :verify :required))))
        (ios:with-io-deadline (1)
          (ios:with-tls-io (read-byte tls)))))))

(defun demo-4 ()
  (banner "Demo 4: tls-accept with a self-signed certificate made at run time")
  (multiple-value-bind (cert key) (make-self-signed "server")
    (setf *cert* cert *key* key)
    (note "openssl ~a" (openssl "version"))
    (note "made ~a and ~a" (shown-path cert) (shown-path key))
    (note "~a" (openssl "x509" "-in" cert "-noout" "-subject"))
    (note "~a" (substitute #\Space #\Newline
                           (openssl "x509" "-in" cert "-noout" "-ext" "subjectAltName"))))

  (ios:with-listener (l "127.0.0.1" 0)
    (let ((port (ios:socket-listener-port l)))
      (section "a verified TLS handshake followed by a silent server")
      (let ((client (spawn "bounded TLS read"
                           (lambda () (read-from-silent-peer port *cert*)))))
        (with-open-stream (server (ios:tls-accept l :certificate *cert* :key *key*
                                                    :timeout 5 :handshake-timeout 5))
          (let ((result (join-within client 4)))
            (note "client read → ~a" (type-of result))
            (check "the Lisp BIO preserved the one-second read timeout"
                   (and (typep result 'ios:io-read-timeout)
                        (= 1 (ios:io-timeout-seconds result)))))))
      (section "a Lisp TLS client that verifies the certificate (CA = the cert itself, host localhost)")
      (let* ((client (spawn "tls client"
                            (lambda ()
                              (let ((tls (tls-client-stream port *cert*)))
                                (unwind-protect
                                     (list (peer-common-names tls)
                                           (progn (write-line-octets "hello over tls" tls)
                                                  (read-line-octets tls)))
                                  (close tls))))))
             (s (ios:tls-accept l :certificate *cert* :key *key* :timeout 5 :handshake-timeout 5
                                  :read-timeout 5 :write-timeout 5)))
        (note "tls-accept → ~a" (type-of s))
        (multiple-value-bind (lines err) (unwind-protect (echo-session s) (close s))
          (note "server read ~s, then ~:[end of file (the client sent close_notify)~;~:*~a~]"
                lines (and err (describe-condition err)))
          (check "the server's session ended at end of file" (null err)))
        (let ((r (join-within client 10)))
          (if (typep r 'condition)
              (note "client → ~a" (describe-condition r))
              (destructuring-bind (cns reply) r
                (note "client verified the server; certificate CN ~s; reply ~s" cns reply)))
          (check "TLS echo round trip with a verified certificate"
                 (and (consp r) (equal (second r) (echo-reply "hello over tls"))))))

      (section "a client that closes with (close tls :abort t): no close_notify (default: end of file)")
      (let* ((client (spawn "aborting tls client"
                            (lambda ()
                              (let ((tls (tls-client-stream port *cert*)))
                                (prog1 (progn (write-line-octets "bye" tls) (read-line-octets tls))
                                  (close tls :abort t))))))
             (s (ios:tls-accept l :certificate *cert* :key *key* :timeout 5 :handshake-timeout 5
                                  :read-timeout 5)))
        (multiple-value-bind (lines err) (unwind-protect (echo-session s) (close s))
          (join-within client 10)
          (note "server read ~s, then ~a" lines (if err (ssl-summary err) "end of file"))
          (note "tls-stream-ragged-eof-p → ~s (the end had no close_notify)"
                (ios:tls-stream-ragged-eof-p s))
          (check "a ragged EOF reads as end of file by default (io-protocol#27 fixed)" (null err))
          (check "tls-stream-ragged-eof-p tells it from a clean close" (ios:tls-stream-ragged-eof-p s))))

      (section "the same with :strict-eof t: tls-ragged-eof-error, then CONTINUE")
      (let* ((client (spawn "aborting tls client 2"
                            (lambda ()
                              (let ((tls (tls-client-stream port *cert*)))
                                (prog1 (progn (write-line-octets "bye" tls) (read-line-octets tls))
                                  (close tls :abort t))))))
             (s (ios:tls-accept l :certificate *cert* :key *key* :timeout 5 :handshake-timeout 5
                                  :read-timeout 5 :strict-eof t))
             (seen nil))
        (unwind-protect
             (multiple-value-bind (lines end)
                 (handler-bind ((ios:tls-ragged-eof-error
                                  (lambda (c)
                                    (setf seen c)
                                    (note "handler-bind saw ~s" (type-of c))
                                    (note "  a tls-io-error: ~:[no~;yes~]; an io-socket-error: ~:[no~;yes~]; an io-protocol io-error: ~:[no~;yes~]; a cl-stack-ssl:ssl-io-error: ~:[no~;yes~]"
                                          (typep c 'ios:tls-io-error) (typep c 'ios:io-socket-error)
                                          (typep c 'io-protocol:io-error) (typep c 'cl-stack-ssl:ssl-io-error))
                                    (note "  restarts: ~{~(~a~)~^, ~}; invoking CONTINUE"
                                          (mapcar #'restart-name (compute-restarts c)))
                                    (continue c))))
                   (echo-session s :guard nil))
               (note "server read ~s, then ~a" lines (if end (ssl-summary end) "end of file"))
               (let ((again (read-byte s nil :eof)))
                 (note "next read-byte → ~s (end of file from then on, no new signal)" again)
                 (check "strict: tls-ragged-eof-error signalled, an io-socket-error"
                        (and (typep seen 'ios:tls-ragged-eof-error) (typep seen 'ios:io-socket-error)))
                 (check "CONTINUE reads end of file, now and after"
                        (and (null end) (equal lines '("bye")) (eq again :eof)))))
          (close s)
          (join-within client 10)))

      (section "a client that trusts another CA: tls-handshake-error, the listener stays open")
      (let* ((other (make-self-signed "other"))
             (client (spawn "untrusting tls client"
                            (lambda () (tls-client-stream port other))))
             (r (timed (ios:tls-accept l :certificate *cert* :key *key* :timeout 5 :handshake-timeout 5)))
             (cr (join-within client 10)))
        (note "client:     ~a" (ssl-summary cr))
        (note "server:     ~s" (type-of r))
        (when (typep r 'ios:io-socket-error)
          (note "  cause:    ~a" (ssl-summary (ios:io-socket-error-cause r))))
        (note "server's condition is an io-socket-error: ~:[no~;yes~]; an io-protocol io-error: ~:[no~;yes~]"
              (typep r 'ios:io-socket-error) (typep r 'io-protocol:io-error))
        (check "the client refused the certificate"
               (and (typep cr 'condition) (search "certificate verify failed" (princ-to-string cr))))
        (check "the server's tls-accept signalled tls-handshake-error (io-protocol#27 fixed)"
               (typep r 'ios:tls-handshake-error))
        (check "the cl+ssl condition is kept as its cause"
               (and (typep r 'ios:io-socket-error)
                    (typep (ios:io-socket-error-cause r) 'condition)
                    (search "unknown ca" (princ-to-string (ios:io-socket-error-cause r)))))
        (check "the listener is still open" (ios:open-listener-p l)))

      (section "a client that connects and never says hello: handshake-timeout 0.5")
      (let ((c (ios:socket-connect "127.0.0.1" port :connect-timeout 5)))
        (unwind-protect
             (multiple-value-bind (r secs)
                 (timed (ios:tls-accept l :certificate *cert* :key *key* :timeout 5 :handshake-timeout 0.5))
               (note "tls-accept → ~a after ~,2f s" (describe-condition r) secs)
               (check "IO-TIMEOUT (operation :WAIT) after about 0.5 s"
                      (and (typep r 'ios:io-timeout) (eq :wait (ios:io-timeout-operation r))
                           (< 0.4 secs 1.5))))
          (close c :abort t)))

      (section "and the same listener still serves a good client")
      (let* ((client (spawn "tls client 2"
                            (lambda ()
                              (let ((tls (tls-client-stream port *cert*)))
                                (unwind-protect (progn (write-line-octets "again" tls)
                                                       (read-line-octets tls))
                                  (close tls))))))
             (s (ios:tls-accept l :certificate *cert* :key *key* :timeout 5 :handshake-timeout 5
                                  :read-timeout 5)))
        (unwind-protect (echo-session s) (close s))
        (let ((r (join-within client 10)))
          (note "client reply ~s" r)
          (check "TLS echo after the failures" (equal r (echo-reply "again"))))))))

;;; ------------------------------------------------------------------
;;; Demo 5: IPv4 and IPv6

(defun demo-5 ()
  (banner "Demo 5: IPv4 and IPv6 listeners")
  (dolist (host '("127.0.0.1" "::1"))
    (let ((v6 (find #\: host)))
      (section (format nil "listen on ~a" host))
      (let ((ready (if v6 (ipv6-loopback-p) t)))
        (if (not (eq ready t))
            (note "SKIPPED: this host cannot listen on ::1: ~a" ready)
            (ios:with-listener (l host 0)
              (let* ((addr (ios:socket-listener-host l))
                     (port (ios:socket-listener-port l))
                     (client (spawn "client" (lambda () (echo-client host port (list (format nil "via ~a" host))))))
                     (s (ios:socket-accept l :timeout 5 :read-timeout 5)))
                (note "bound to ~a (~d octets) port ~d" (address-string addr) (length addr) port)
                (note "peer address ~a" (address-string (usocket:get-peer-address (ios:deadline-stream-socket s))))
                (unwind-protect (echo-session s) (close s))
                (let ((r (join-within client 5)))
                  (note "client reply ~s" (second r))
                  (check (format nil "~a round trip, address length ~d" host (if v6 16 4))
                         (and (= (length addr) (if v6 16 4))
                              (equal (second r) (list (echo-reply (format nil "via ~a" host)))))))
                (let ((acceptor (spawn "v-acceptor" (lambda () (list :returned (ios:socket-accept l))))))
                  (sleep 0.2)
                  (let ((t0 (now)))
                    (ios:close-listener l)
                    (let ((r (join-within acceptor 3)))
                      (note "close-listener woke a blocked acceptor in ~d ms → ~s" (ms (- (now) t0)) r)
                      (check (format nil "~a acceptor woken" host) (equal r '(:returned nil)))))))))))))
