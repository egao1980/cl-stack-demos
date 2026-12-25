(in-package #:harness-demos-tls-handshake)

(defvar *good* nil)
(defvar *rogue* nil)
(defvar *junk* nil)
(defvar *ctx* nil "A client SSL_CTX that trusts the demo CA (and nothing else).")

(defun demo-context ()
  (banner "1. with-global-context and current-global-context")
  (let ((default (ssl:current-global-context)))
    (setf *ctx* (cl+ssl:make-context :verify-location (tmp-file "ca.pem")
                                     :verify-mode cl+ssl:+ssl-verify-none+))
    (ssl:apply-tls-defaults :context *ctx*)
    (note "*ctx*: cl+ssl:make-context :verify-location ca.pem, TLS defaults applied")
    (check "outside: current-global-context is the process default (system trust store)"
           (and default (not (eq default *ctx*))))
    (cl+ssl:with-global-context (*ctx*)
      (check "inside with-global-context: current-global-context is *ctx*"
             (eq *ctx* (ssl:current-global-context)))
      (let ((ctx (ssl:current-global-context)))
        (check "another thread sees the default until it binds the context again"
               (equal '(nil t)
                      (bt2:join-thread
                       (bt2:make-thread
                        (lambda ()
                          (list (eq ctx (ssl:current-global-context))
                                (cl+ssl:with-global-context (ctx)
                                  (eq ctx (ssl:current-global-context)))))
                        :name "context hand-off"))))))
    (check "after with-global-context: the default again"
           (eq default (ssl:current-global-context)))))

(defun demo-handshake ()
  (banner "2. Handshake on memory BIOs: SNI + ALPN, peer certificate as DER")
  (cl+ssl:with-global-context (*ctx*)
    (with-link (l (peer-port *good*) :hostname +host+ :alpn '("h2" "http/1.1"))
      (check "ssl-connect driven to 1 through the BIOs" (eql 1 (handshake l)))
      (let ((ssl (link-ssl l)))
        (note "ALPN offered (h2 http/1.1), server chose ~s" (ssl:ssl-selected-alpn-protocol ssl))
        (note "~a, ~a, key share ~a" (ssl:ssl-version-name ssl) (ssl:ssl-cipher-name ssl)
              (ssl:ssl-group-name ssl))
        (let ((saw (peer-saw *good*)))
          (note "Python server saw: ~a" saw)
          (check "the server got SNI api.demo.test" (search "\"sni\": \"api.demo.test\"" saw))
          (check "both ends agree on ALPN h2"
                 (and (equal "h2" (ssl:ssl-selected-alpn-protocol ssl))
                      (search "\"alpn\": \"h2\"" saw)))
          (check "both ends agree on version and cipher"
                 (and (search (ssl:ssl-version-name ssl) saw)
                      (search (ssl:ssl-cipher-name ssl) saw))))
        (check "ping → pong through the BIOs" (equal "pong" (ping l)))
        (note "ciphertext the demo carried: ~d octets out, ~d in" (link-out l) (link-in l))
        (section "ssl-peer-certificate")
        (multiple-value-bind (der verified) (ssl:ssl-peer-certificate ssl)
          (let ((cert (cp:load-certificate der))
                (fp (fingerprint der)))
            (note "~d DER octets, verified-p ~a" (length der) verified)
            (note "subject ~a; DNS names ~{~a~^, ~}" (cp:certificate-subject-string cert)
                  (cp:certificate-dns-names cert))
            (note "SHA-256 ~a" fp)
            (check "verified-p is T: the chain ends at the demo CA" (eq t verified))
            (check "DER = server.pem's DER" (equalp der (pem-der "server.pem")))
            (let ((openssl (openssl-fingerprint "server.pem")))
              (note "openssl x509 -fingerprint -sha256: ~a" openssl)
              (check "fingerprint = openssl CLI's" (equal fp openssl)))))
        (section "ssl-verify-peer")
        (check "ssl-verify-peer ssl \"api.demo.test\" → T" (eq t (ssl:ssl-verify-peer ssl +host+)))
        (let ((e (handler-case (ssl:ssl-verify-peer ssl "evil.test")
                   (ssl:ssl-verify-error (e) e))))
          (note "\"evil.test\" → ~a" (describe-condition e))
          (check "wrong host: ssl-verify-error, hostname evil.test, no X509 code"
                 (and (typep e 'ssl:ssl-verify-error)
                      (equal "evil.test" (ssl:ssl-verify-error-hostname e))
                      (null (ssl:ssl-verify-error-code e))))))))
  (cl+ssl:with-global-context (*ctx*)
    (with-link (l (peer-port *good*) :hostname +host+ :alpn '("spdy/3"))
      (handshake l)
      (let ((saw (peer-saw *good*)))
        (note "ALPN offered (spdy/3) → ~s; server: ~a" (ssl:ssl-selected-alpn-protocol (link-ssl l)) saw)
        (check "no common ALPN protocol: NIL, the handshake still completes"
               (null (ssl:ssl-selected-alpn-protocol (link-ssl l))))))))

(defun openssl-fingerprint (pem)
  "The SHA-256 fingerprint of <tmp>/PEM by the openssl CLI."
  (multiple-value-bind (code out)
      (proc:run (list "openssl" "x509" "-in" (tmp-file pem) "-noout" "-fingerprint" "-sha256")
                :output :string :error-output :string :timeout 30)
    (and (eql code 0)
         (let ((at (position #\= out)))
           (and at (string-trim '(#\Newline #\Space) (subseq out (1+ at))))))))

(defun demo-untrusted ()
  (banner "3. Untrusted chains, and a pin restart")
  (section "The process default context (system trust store) does not know the demo CA")
  (with-link (l (peer-port *good*) :hostname +host+)
    (handshake l)
    (peer-saw *good*)
    (multiple-value-bind (der verified) (ssl:ssl-peer-certificate (link-ssl l))
      (note "ssl-peer-certificate: ~d octets, verified-p ~a" (length der) verified)
      (check "the DER still comes back; verified-p NIL" (and der (null verified))))
    (let ((e (handler-case (ssl:ssl-verify-peer (link-ssl l) +host+)
               (ssl:ssl-verify-error (e) e))))
      (note "→ ~a" (describe-condition e))
      (check "ssl-verify-error with an X509 code, its reason = verify-error-string"
             (and (typep e 'ssl:ssl-verify-error)
                  (integerp (ssl:ssl-verify-error-code e))
                  (equal (ssl:verify-error-string (ssl:ssl-verify-error-code e))
                         (ssl:ssl-verify-error-reason e))))))
  (section "rogue.pem: same names, another CA, under *ctx*")
  (let ((pin (fingerprint (pem-der "rogue.pem"))))
    (note "pinned SHA-256 (from rogue.pem): ~a" pin)
    (cl+ssl:with-global-context (*ctx*)
      (with-link (l (peer-port *rogue*) :hostname +host+)
        (handshake l)
        (peer-saw *rogue*)
        (let ((result (handler-bind
                          ((ssl:ssl-verify-error
                             (lambda (e)
                               (note "handler: ~a" (describe-condition e))
                               (note "handler: restarts ~{~(~a~)~^, ~}"
                                     (mapcar #'restart-name (compute-restarts e)))
                               (when (equal pin (peer-fingerprint l))
                                 (note "handler: fingerprint matches the pin → accept-pinned")
                                 (invoke-restart 'accept-pinned)))))
                        (verify l +host+))))
          (check "verify → :accepted-by-pin" (eq :accepted-by-pin result))
          (check "and the connection works: ping → pong" (equal "pong" (ping l))))))
    (cl+ssl:with-global-context (*ctx*)
      (with-link (l (peer-port *rogue*) :hostname +host+)
        (handshake l)
        (peer-saw *rogue*)
        (let ((e (handler-case
                     (handler-bind ((ssl:ssl-verify-error
                                      (lambda (e)
                                        (declare (ignore e))
                                        (when (equal (fingerprint (pem-der "server.pem"))
                                                     (peer-fingerprint l))
                                          (invoke-restart 'accept-pinned)))))
                       (verify l +host+))
                   (ssl:ssl-verify-error (e) e))))
          (note "pin = server.pem's fingerprint instead → ~a" (describe-condition e))
          (check "another pin: the handler declines, ssl-verify-error goes on"
                 (typep e 'ssl:ssl-verify-error)))))))

(defun junk-handshake ()
  "A handshake with the plain-HTTP peer. → the SSL-IO-ERROR, or NIL."
  (cl+ssl:with-global-context (*ctx*)
    (handler-case (with-link (l (junk-port *junk*) :hostname +host+)
                    (handshake l)
                    nil)
      (ssl:ssl-io-error (e) e))))

(defun ssl-reason-p (e)
  "E is an SSL-IO-ERROR with code :ssl and OpenSSL's reason in its queue."
  (and (typep e 'ssl:ssl-io-error)
       (eq :ssl (ssl:ssl-error-name (ssl:ssl-io-error-code e)))
       (some (lambda (line) (search "wrong version number" (princ-to-string line)))
             (ssl:ssl-io-error-queue e))
       t))

(defun demo-io-error ()
  (banner "4. A peer that speaks no TLS: ssl-io-error")
  (let ((e (junk-handshake)))
    (note "→ ~a" (describe-condition e))
    (when (typep e 'ssl:ssl-io-error)
      (note "operation ~a, ret ~a, code ~a (~(~a~))" (ssl:ssl-io-error-operation e)
            (ssl:ssl-io-error-ret e) (ssl:ssl-io-error-code e)
            (ssl:ssl-error-name (ssl:ssl-io-error-code e)))
      (note "queue ~{~a~^ | ~}" (ssl:ssl-io-error-queue e)))
    (check "ssl-io-error from SSL_connect, code :ssl, OpenSSL says wrong version number"
           (and (ssl-reason-p e) (equal "SSL_connect" (ssl:ssl-io-error-operation e))))
    (section "Flushing the write BIO before ssl-get-error")
    (note "the driver flushes the alert first, then asks ssl-get-error")
    (known-bug "cl-stack-ssl#54" "bio-read keeps the error queue: still :ssl with its reason"
               (ssl-reason-p e))))

(defun cl+ssl-connect (port hostname)
  "cl+ssl's own client stream with :verify :required over an io-socket
connection. → the reply to ping and the peer DER, or the condition."
  (let ((raw (ios:socket-connect "127.0.0.1" port :connect-timeout 5 :read-timeout 10)))
    (unwind-protect
         (handler-case
             (let ((s (cl+ssl:make-ssl-client-stream (ios:deadline-stream-fd raw)
                                                     :hostname hostname :verify :required)))
               (unwind-protect
                    (let ((in (make-array 4 :element-type '(unsigned-byte 8))))
                      (write-sequence (octets "ping") s)
                      (finish-output s)
                      (list (text in (read-sequence in s))
                            (ssl:ssl-peer-certificate (ssl:ssl-stream-handle s))))
                 (ignore-errors (close s))))
           (ssl:cl+ssl-error (e) e))
      (ignore-errors (close raw)))))

(defun demo-cl+ssl-error ()
  (banner "5. cl+ssl-error: every cl+ssl condition, no cl+ssl:: symbol")
  (note "(handler-case (cl+ssl:make-ssl-client-stream fd :hostname h :verify :required …)")
  (note "  (cl-stack-ssl:cl+ssl-error (e) e))")
  (cl+ssl:with-global-context (*ctx*)
    (let ((ok (cl+ssl-connect (peer-port *good*) +host+)))
      (peer-saw *good*)
      (check "good chain and name: ping → pong, peer DER = server.pem"
             (and (consp ok) (equal "pong" (first ok)) (equalp (second ok) (pem-der "server.pem")))))
    (flet ((case-of (label port hostname peer)
             (let ((e (cl+ssl-connect port hostname)))
               (note "~a → ~a" label (describe-condition e))
               (when peer (note "  server saw: ~a" (peer-saw peer)))
               (check (format nil "~a: caught as cl+ssl-error (~s)" label (type-of e))
                      (typep e 'ssl:cl+ssl-error)))))
      (case-of "untrusted chain (rogue)" (peer-port *rogue*) +host+ *rogue*)
      (case-of "another host name" (peer-port *good*) "evil.test" *good*)
      (case-of "no TLS (junk)" (junk-port *junk*) +host+ nil)))
  (check "ssl-io-error and ssl-verify-error are cl-stack-ssl's own, not cl+ssl-error"
         (and (not (subtypep 'ssl:ssl-io-error 'ssl:cl+ssl-error))
              (not (subtypep 'ssl:ssl-verify-error 'ssl:cl+ssl-error)))))

(defun client-stream-ping (port &rest args)
  "MAKE-TLS-CLIENT-STREAM with ARGS over an io-socket connection to PORT, then
ping. → the reply, or the condition."
  (let ((raw (ios:socket-connect "127.0.0.1" port :connect-timeout 5 :read-timeout 10)))
    (unwind-protect
         (handler-case
             (let ((s (apply #'ssl:make-tls-client-stream (ios:deadline-stream-fd raw) args)))
               (unwind-protect
                    (let ((in (make-array 4 :element-type '(unsigned-byte 8))))
                      (write-sequence (octets "ping") s)
                      (finish-output s)
                      (text in (read-sequence in s)))
                 (ignore-errors (close s))))
           (error (e) e))
      (ignore-errors (close raw)))))

(defun connect-or-trust (port hostname)
  "A caller's policy: connect with the OS trust store; offer the restart
TRUST-CA-FILE, which retries trusting only a CA file. → the reply."
  (loop
    (restart-case
        (let ((r (client-stream-ping port :hostname hostname)))
          (if (typep r 'ssl:ssl-verify-error) (error r) (return r)))
      (trust-ca-file (ca-file)
        :report "Retry, trusting only the certificates of a CA file."
        (return (client-stream-ping port :hostname hostname :ca-file ca-file))))))

(defun demo-client-stream ()
  (banner "6. make-tls-client-stream: a verified client stream, TLS conditions")
  (note "(cl-stack-ssl:make-tls-client-stream fd :hostname h [:ca-file f] [:verify :chain | nil])")
  (let ((ca (tmp-file "ca.pem")))
    (section "Verified by default")
    (let ((r (client-stream-ping (peer-port *good*) :hostname +host+ :ca-file ca)))
      (note "server saw: ~a" (peer-saw *good*))
      (check "CA file + host name: ping → pong" (equal "pong" r)))
    (let ((r (client-stream-ping (peer-port *good*) :hostname "127.0.0.1" :ca-file ca)))
      (note "server saw: ~a" (peer-saw *good*))
      (check "IP literal 127.0.0.1: matched by the IP address entry, no SNI sent" (equal "pong" r)))
    (section "Refused: ssl-verify-error, a tls-error")
    (flet ((refused (label e &optional code)
             (note "~a → ~a" label (describe-condition e))
             (check (format nil "~a: ssl-verify-error~@[ code ~d~], tls-error-hostname set" label code)
                    (and (typep e 'ssl:ssl-verify-error) (typep e 'ssl:tls-error)
                         (ssl:tls-error-hostname e)
                         (or (null code) (eql code (ssl:ssl-verify-error-code e)))))))
      (refused "another host name"
               (prog1 (client-stream-ping (peer-port *good*) :hostname "evil.test" :ca-file ca)
                 (peer-saw *good*)))
      (refused "rogue CA under the demo CA file"
               (prog1 (client-stream-ping (peer-port *rogue*) :hostname +host+ :ca-file ca)
                 (peer-saw *rogue*))
               20)
      (refused "demo CA under the OS trust store"
               (prog1 (client-stream-ping (peer-port *good*) :hostname +host+)
                 (peer-saw *good*))
               20))
    (section "Refused: tls-handshake-error")
    (let ((e (client-stream-ping (junk-port *junk*) :hostname +host+ :ca-file ca)))
      (note "plain-HTTP peer → ~a" (describe-condition e))
      (note "  cause: ~a" (describe-condition (ssl:tls-error-cause e)))
      (check "tls-handshake-error, a tls-error, cl+ssl's condition as its cause"
             (and (typep e 'ssl:tls-handshake-error)
                  (typep (ssl:tls-error-cause e) 'ssl:cl+ssl-error))))
    (section "Checking off only when asked")
    (let ((e (prog1 (client-stream-ping (peer-port *good*))
               (peer-saw *good*))))
      (note "no host name, verify on → ~a" (describe-condition e))
      (check "refused before any I/O, a call error (not a tls-error)"
             (and (typep e 'error) (not (typep e 'ssl:tls-error)))))
    (let ((r (client-stream-ping (peer-port *rogue*) :verify nil)))
      (note "server saw: ~a" (peer-saw *rogue*))
      (check ":verify nil: the rogue server is accepted, as asked" (equal "pong" r)))
    (section "Chain only: :verify :chain (3.5.9.20)")
    (note "chain checked against the trust store or :ca-file; host name not checked")
    (note "for a private CA that signs one service (MySQL's auto-generated ca.pem)")
    (let ((r (client-stream-ping (peer-port *good*) :hostname "evil.test" :verify :chain
                                                    :ca-file ca)))
      (note "server saw: ~a" (peer-saw *good*))
      (check "good chain, wrong name (evil.test): accepted under :chain" (equal "pong" r)))
    (let ((r (client-stream-ping (peer-port *good*) :verify :chain :ca-file ca)))
      (note "server saw: ~a" (peer-saw *good*))
      (check "no host name needed under :chain" (equal "pong" r)))
    (flet ((refused (label e)
             (note "~a → ~a" label (describe-condition e))
             (check (format nil "~a: ssl-verify-error code 20" label)
                    (and (typep e 'ssl:ssl-verify-error) (eql 20 (ssl:ssl-verify-error-code e))))))
      (refused ":chain, rogue CA under the demo CA file"
               (prog1 (client-stream-ping (peer-port *rogue*) :hostname +host+ :verify :chain
                                                              :ca-file ca)
                 (peer-saw *rogue*)))
      (refused ":chain, demo CA under the OS trust store"
               (prog1 (client-stream-ping (peer-port *good*) :verify :chain)
                 (peer-saw *good*))))
    (section "A restart: trust the demo CA file and retry")
    (let ((r (handler-bind ((ssl:ssl-verify-error
                              (lambda (e)
                                (note "handler: ~a" (describe-condition e))
                                (invoke-restart 'trust-ca-file ca))))
               (connect-or-trust (peer-port *good*) +host+))))
      (peer-saw *good*)
      (peer-saw *good*)
      (check "ssl-verify-error under the OS store → trust-ca-file → pong" (equal "pong" r)))))

(defun call-with-cl+ssl-stream (bio function)
  "cl+ssl's client stream (:verify :required, the demo CA) to the good peer,
over a descriptor BIO (BIO :descriptor: cl+ssl gets the io-socket descriptor)
or cl+ssl's Lisp BIO (BIO :lisp: it gets the io-socket Lisp stream, with
:unwrap-stream-p nil, as on ABCL). → FUNCTION's value on the stream, or the
condition."
  (let ((raw (ios:socket-connect "127.0.0.1" (peer-port *good*) :connect-timeout 5 :read-timeout 10)))
    (unwind-protect
         (handler-case
             (cl+ssl:with-global-context (*ctx*)
               (let ((s (ecase bio
                          (:descriptor (cl+ssl:make-ssl-client-stream
                                        (ios:deadline-stream-fd raw)
                                        :hostname "api.demo.test" :verify :required))
                          (:lisp (cl+ssl:make-ssl-client-stream
                                  raw :hostname "api.demo.test" :verify :required
                                  :unwrap-stream-p nil)))))
                 (unwind-protect (funcall function s)
                   (ignore-errors (close s)))))
           (error (e) e))
      (ignore-errors (close raw)))))

(defun read-at-once (ssl)
  "One SSL-READ before anything was sent. → its return, the SSL_get_error name
and the seconds it took."
  (let* ((buf (make-array 16 :element-type '(unsigned-byte 8)))
         (start (get-internal-real-time))
         (ret (ssl:ssl-read ssl buf))
         (err (ssl:ssl-error-name (ssl:ssl-get-error ssl ret)))
         (seconds (/ (- (get-internal-real-time) start) internal-time-units-per-second 1.0)))
    (list ret err seconds)))

(defun raw-ping (ssl)
  "ping with SSL-WRITE, the reply with SSL-READ, retried while OpenSSL wants
the socket (a descriptor BIO is non-blocking). → the reply."
  (flet ((retrying (fn)
           (loop repeat 500
                 for ret = (funcall fn)
                 when (plusp ret) return ret
                 unless (member (ssl:ssl-error-name (ssl:ssl-get-error ssl ret))
                                '(:want-read :want-write))
                   return ret
                 do (sleep 0.01))))
    (retrying (lambda () (ssl:ssl-write ssl (octets "ping"))))
    (let* ((in (make-array 4 :element-type '(unsigned-byte 8)))
           (n (retrying (lambda () (ssl:ssl-read ssl in)))))
      (if (plusp n) (text in n) n))))

(defun demo-stream-io ()
  (section "9. Raw SSL calls on a cl+ssl stream: with-ssl-stream-io (3.5.9.28)")
  (note "cl+ssl given a descriptor reads it through a descriptor BIO; given a Lisp stream")
  (note "(ABCL always) through its Lisp BIO, whose callbacks need the socket cl+ssl binds")
  (note "only inside its own stream methods (cl-stack-ssl#69)")
  (dolist (bio '(:descriptor :lisp))
    (let ((early (call-with-cl+ssl-stream
                  bio (lambda (s) (ssl:with-ssl-stream-io (ssl s :blocking nil) (read-at-once ssl)))))
          (reply (call-with-cl+ssl-stream
                  bio (lambda (s) (ssl:with-ssl-stream-io (ssl s) (raw-ping ssl))))))
      (note "~(~a~) BIO, :blocking nil, nothing sent yet: ssl-read ~s ~s~:[~; (under 1 s)~]"
            bio (first early) (second early) (and (consp early) (< (third early) 1)))
      (check (format nil "~(~a~) BIO: a read with no input answers :want-read at once" bio)
             (and (consp early) (<= (first early) 0) (eq :want-read (second early))
                  (< (third early) 1)))
      (note "~(~a~) BIO, ssl-write ping / ssl-read: ~s" bio reply)
      (check (format nil "~(~a~) BIO: raw ssl-write / ssl-read inside the wrapper: pong" bio)
             (equal "pong" reply))))
  (let ((bare (call-with-cl+ssl-stream
               :lisp (lambda (s) (read-at-once (ssl:ssl-stream-handle s))))))
    (note "lisp BIO, no wrapper: ssl-read ~s ~s" (first bare) (second bare))
    (check "lisp BIO, no wrapper: the read fails with :ssl (why the wrapper exists)"
           (and (consp bare) (eq :ssl (second bare)))))
  (let* ((raw (ios:socket-connect "127.0.0.1" (peer-port *good*) :connect-timeout 5))
         (e (unwind-protect
                 (handler-case (ssl:call-with-ssl-stream-io raw (lambda (ssl) ssl))
                   (type-error (c) c))
              (ignore-errors (close raw)))))
    (note "not a cl+ssl stream: ~a, expected type ~s" (type-of e)
          (and (typep e 'type-error) (type-error-expected-type e)))
    (check "an io-socket stream is refused with a TYPE-ERROR before FUNCTION runs"
           (and (typep e 'type-error) (eq raw (type-error-datum e))))))

(defun run-demos ()
  (let ((*checks* 0) (*failures* '()) (*known-bugs* '())
        (*tmp* (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "tls-handshake-~d/" (random 1000000 (make-random-state t)))
                                 (uiop:temporary-directory)))))
    (ensure-directories-exist *tmp*)
    (banner "TLS client handshake with cl-stack-ssl")
    (note "cl-stack-ssl ~a (OpenSSL ~a), crypto-protocol ~a, io-socket ~a"
          (version-of "cl-stack-ssl") ssl:+openssl-version+ (version-of "crypto-protocol")
          (version-of "io-socket"))
    (dolist (which '(:ssl :crypto))
      (let ((library (ssl:openssl-library which))
            (path (ssl:openssl-library-pathname which)))
        (note "~a loaded from ~a" library (file-namestring path))
        (check (format nil "~a has a loaded library pathname" which)
               (and library (pathnamep path) (plusp (length (file-namestring path)))))))
    (section "PKI (crypto-protocol, P-256)")
    (make-pki)
    (setf *good* (start-python-peer "good" "server.pem" "server-key.pem" "h2,http/1.1")
          *rogue* (start-python-peer "rogue" "rogue.pem" "rogue-key.pem" "h2,http/1.1")
          *junk* (start-junk))
    (note "peers: two Python ssl servers (server.pem, rogue.pem), one plain-HTTP peer")
    (unwind-protect
         (progn (demo-context)
           (demo-handshake)
           (demo-untrusted)
           (demo-io-error)
           (progn (demo-cl+ssl-error) (demo-client-stream) (demo-stream-io)))
      (stop-python-peer *good*)
      (stop-python-peer *rogue*)
      (stop-junk *junk*)
      (when *ctx* (cl+ssl:ssl-ctx-free *ctx*) (setf *ctx* nil))
      (uiop:delete-directory-tree *tmp* :validate t :if-does-not-exist :ignore))
    (banner "Summary")
    (note "~d checks, ~d failed~{~%  FAIL ~a~}" *checks* (length *failures*) (reverse *failures*))
    (note "known bugs: ~:[none~;~:*~{~a~^, ~}~]" (reverse *known-bugs*))
    (zerop (length *failures*))))
