(in-package #:harness-demos-tls-handshake)

;;;; The demo PKI (crypto-protocol, made at run time) and the peers:
;;;;   good   Python ssl server, server.pem for api.demo.test, ALPN h2 / http/1.1
;;;;   rogue  the same with rogue.pem: same names, another CA
;;;;   junk   an io-socket listener that answers with plain HTTP, no TLS

(defparameter +host+ "api.demo.test")

(defun make-ca (cn)
  (let ((k (cp:generate-key-pair :ec :curve :p-256)))
    (values (cp:make-self-signed-certificate k :subject `(("O" . "tls-handshake demo") ("CN" . ,cn))
                                               :ca t :path-length 0
                                               :key-usage '(:key-cert-sign :crl-sign :digital-signature)
                                               :days 2)
            k)))

(defun issue (ca ca-key subject)
  "A server leaf for SUBJECT (and 127.0.0.1) signed by CA → (values certificate key)."
  (let ((k (cp:generate-key-pair :ec :curve :p-256)))
    (values (cp:make-certificate :subject `(("O" . "tls-handshake demo") ("CN" . ,subject))
                                 :issuer ca
                                 :public-key (cp:private-key-public-key k)
                                 :signing-key ca-key
                                 :subject-alt-names `((:dns ,subject) (:ip "127.0.0.1"))
                                 :key-usage '(:digital-signature)
                                 :extended-key-usage '(:server-auth)
                                 :days 2)
            k)))

(defun write-pair (name cert key)
  (save (format nil "~a.pem" name) (cp:encode-certificate cert))
  (save (format nil "~a-key.pem" name) (cp:encode-private-key key)))

(defun make-pki ()
  "Write ca.pem, server.pem / server-key.pem, rogue-ca.pem, rogue.pem / rogue-key.pem."
  (multiple-value-bind (ca ca-key) (make-ca "tls-handshake demo CA")
    (multiple-value-bind (rogue-ca rogue-ca-key) (make-ca "rogue CA")
      (save "ca.pem" (cp:encode-certificate ca))
      (save "rogue-ca.pem" (cp:encode-certificate rogue-ca))
      (multiple-value-call #'write-pair "server" (issue ca ca-key +host+))
      (multiple-value-call #'write-pair "rogue" (issue rogue-ca rogue-ca-key +host+))
      (note "ca.pem      ~a" (cp:certificate-subject-string ca))
      (note "server.pem  ~a, SAN ~a + 127.0.0.1, signed by the demo CA" +host+ +host+)
      (note "rogue.pem   ~a again, signed by ~a" +host+ (cp:certificate-subject-string rogue-ca)))))

(defun pem-der (name)
  "The DER octets of <tmp>/NAME."
  (cp:certificate-der (cp:load-certificate (pathname (tmp-file name)))))

;;; --- Python ssl peers -----------------------------------------------------------

(defstruct peer label process port)

(defun start-python-peer (label cert key alpn)
  "python/tls_server.py through uv, serving CERT / KEY with ALPN (comma list)."
  (let* ((script (asdf:system-relative-pathname "harness-demos-tls-handshake" "python/tls_server.py"))
         (h (proc:launch (list "uv" "run" "-q" "--no-project" "python" "-I" (namestring script)
                               (tmp-file cert) (tmp-file key) alpn)
                         :input :stream :output :stream :error-output nil :process-group t))
         (first (read-line (proc:stdout h))))
    (unless (eql 0 (search "port " first))
      (error "~a: tls_server.py said ~s" label first))
    (make-peer :label label :process h :port (parse-integer first :start 5))))

(defun peer-saw (peer)
  "The JSON line PEER printed for its last connection."
  (read-line (proc:stdout (peer-process peer))))

(defun stop-python-peer (peer)
  (ignore-errors (close (proc:stdin (peer-process peer))))
  (unless (ignore-errors (proc:wait (peer-process peer) :timeout 5))
    (ignore-errors (proc:kill (peer-process peer) :tree t))))

;;; --- a peer that speaks no TLS ----------------------------------------------------

(defstruct junk listener thread)

(defun start-junk ()
  (let* ((l (ios:socket-listen "127.0.0.1" 0))
         (j (make-junk :listener l)))
    (setf (junk-thread j)
          (bt2:make-thread
           (lambda ()
             (loop for s = (ignore-errors (ios:socket-accept l :read-timeout 5))
                   while s
                   do (ignore-errors
                       (write-sequence (octets (format nil "HTTP/1.1 400 Bad Request~c~c~c~c"
                                                       #\Return #\Newline #\Return #\Newline))
                                       s)
                       (finish-output s))
                      (ignore-errors (close s))))
           :name "junk peer"))
    j))

(defun junk-port (j) (ios:socket-listener-port (junk-listener j)))

(defun stop-junk (j)
  (ios:close-listener (junk-listener j))
  (bt2:join-thread (junk-thread j)))
