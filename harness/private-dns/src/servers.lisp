(in-package #:harness-demos-private-dns)

;;;; Loopback servers for the fake zone corp.test, all answering from one
;;;; zone and writing every query they see to one log:
;;;;   DoH   an http-server-protocol router on Hunchentoot with TLS from the
;;;;         demo CA: /dns-query (open), /private/dns-query (bearer token),
;;;;         /not-dns (HTML); Hunchentoot listeners that ask for a client
;;;;         certificate (mutual TLS: on the whole listener, or per route);
;;;;         one on the HTTP/2 backend (also with a per-route mTLS path)
;;;;   DoT   io-socket tls-accept, two-octet frames (RFC 7858)
;;;;   plain UDP on 127.0.0.1 (the cleartext fallback, and a trap for leaks)

(defparameter +token+ "demo-token-7f3a" "The bearer token /private/dns-query wants (made up).")

;;; --- the zone ---------------------------------------------------------------------

(defvar *zone* (make-hash-table :test 'equal))

(defun load-zone ()
  (clrhash *zone*)
  (dolist (r (list (make-record :a "intranet.corp.test" :ttl 300 :address "10.0.0.10")
                   (make-record :aaaa "intranet.corp.test" :ttl 300 :address "fd00::10")
                   (make-record :cname "wiki.corp.test" :ttl 300 :target "intranet.corp.test")
                   (make-record :mx "corp.test" :ttl 300 :preference 10 :exchange "mail.corp.test")
                   (make-record :a "mail.corp.test" :ttl 300 :address "10.0.0.25")
                   (make-record :a "nas.corp.test" :ttl 300 :address "10.0.0.8")
                   (make-record :a "printer.corp.test" :ttl 300 :address "10.0.0.7")
                   (make-record :txt "corp.test" :ttl 300 :data '("private zone, never public"))))
    (push r (gethash (cons (string-downcase (record-name r)) (record-type r)) *zone*))
    (setf (gethash (string-downcase (record-name r)) *zone*) t)))

(defun zone-answer (query &key (pad 468))
  "The response to QUERY from the zone (CNAMEs followed), padded to PAD-octet
blocks (RFC 8467 for responses) when the query has EDNS."
  (let* ((q (first (dns-message-questions query)))
         (name (string-downcase (dns-question-name q)))
         (answers '()))
    (loop repeat 4
          do (let ((hit (gethash (cons name (dns-question-type q)) *zone*))
                   (cname (gethash (cons name :cname) *zone*)))
               (cond (hit (setf answers (append answers (reverse hit))) (return))
                     (cname (setf answers (append answers cname)
                                  name (string-downcase (record-target (first cname)))))
                     (t (return)))))
    (let ((m (make-dns-message :id (dns-message-id query) :qr t :aa t :rd (dns-message-rd query)
                               :ra t
                               :rcode (if (or answers (gethash name *zone*)) :noerror :nxdomain)
                               :questions (dns-message-questions query)
                               :answers answers
                               :edns (and (dns-message-edns query) (make-dns-edns)))))
      (if (and pad (dns-message-edns query)) (pad-message m :block pad) m))))

;;; --- the query log ----------------------------------------------------------------

(defvar *log-lock* (bt2:make-lock :name "private-dns log"))
(defvar *log* '())

(defun log-query (server &rest plist &key query octets &allow-other-keys)
  (let ((q (and query (first (dns-message-questions query)))))
    (bt2:with-lock-held (*log-lock*)
      (push (list* :server server
                   :name (and q (dns-question-name q))
                   :type (and q (rr-type-text (dns-question-type q)))
                   :id (and query (dns-message-id query))
                   :length (and octets (length octets))
                   :padding (let ((p (and query (message-padding query)))) (and p (length p)))
                   plist)
            *log*))))

(defun take-log ()
  (bt2:with-lock-held (*log-lock*) (prog1 (reverse *log*) (setf *log* '()))))

(defun log-line (e)
  (format nil "~8a ~@[~a ~]~@[~a ~]~a ~a, ~d octets~@[ (padding ~d)~], id ~d~@[, ~a~]~@[, auth ~a~]~@[, client cert ~a~]"
          (getf e :server) (getf e :how) (getf e :path) (getf e :name) (getf e :type)
          (getf e :length) (getf e :padding) (getf e :id) (getf e :conn) (getf e :auth)
          (getf e :cert)))

(defun show-log (&optional (title "the servers saw:"))
  (let ((log (take-log)))
    (note "~a" title)
    (if log (dolist (e log) (note "  ~a" (log-line e))) (note "  (nothing)"))
    log))

;;; --- DoH --------------------------------------------------------------------------

(defun %header (env name)
  (let ((h (getf env :headers)))
    (and (hash-table-p h) (gethash name h))))

(defun %read-body (env)
  (let ((in (getf env :raw-body)) (n (getf env :content-length)))
    (if n
        (let ((buf (make-array n :element-type '(unsigned-byte 8))))
          (read-sequence buf in)
          buf)
        (let ((out (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer 0)))
          (loop for b = (read-byte in nil) while b do (vector-push-extend b out))
          (coerce out '(simple-array (unsigned-byte 8) (*)))))))

(defun %auth-text (auth)
  (cond ((null auth) "none")
        ((equal auth (format nil "Bearer ~a" +token+)) "Bearer <the token>")
        (t "Bearer <another token>")))

(defun dns-app (label &key token)
  "A Clack app for DNS over HTTPS, logging as LABEL; TOKEN: 401 without it."
  (lambda (env)
    (let* ((method (getf env :request-method))
           (auth (%header env "authorization"))
           (wire (if (eq method :post)
                     (%read-body env)
                     (let ((dns (cdr (assoc "dns" (srv:query-params env) :test #'string=))))
                       (and dns (coerce (stack-encoding:decode dns :encoding :base64url)
                                        '(simple-array (unsigned-byte 8) (*)))))))
           (query (and wire (ignore-errors (decode-message wire)))))
      (log-query label :query query :octets wire
                       :how (format nil "~a ~a" (getf env :server-protocol) method)
                       :conn (let ((p (getf env :remote-port))) (and p (format nil "client port ~d" p)))
                       :auth (%auth-text auth) :path (getf env :path-info)
                       ;; the peer certificate in the env (http-server-protocol 0.7.0)
                       :cert (cond ((srv:client-cert-verified-p env) "verified")
                                   ((srv:env-client-cert env) "not verified"))
                       :content-type (or (getf env :content-type) (%header env "content-type")))
      (cond ((and token (not (equal auth (format nil "Bearer ~a" token))))
             '(401 (:content-type "text/plain" :www-authenticate "Bearer") ("token required")))
            ((null query) '(400 (:content-type "text/plain") ("no dns query")))
            (t (list 200 (list :content-type "application/dns-message" :cache-control "max-age=300")
                     (encode-message (zone-answer query))))))))

(defstruct (doh-listener (:conc-name dl-)) server port log label)

(defun start-doh (label routes &key http2 client-ca (client-verify :required) mtls-paths
                                    (cert "server"))
  "Serve ROUTES ((path . app) …) on 127.0.0.1 with TLS. HTTP2: the HTTP/2
backend; CLIENT-CA: ask for a client certificate signed by it, CLIENT-VERIFY
:required (the handshake needs one) or :optional; MTLS-PATHS: routes that
need a verified one (:client-cert :required)."
  (let ((router (srv:make-router))
        (port (free-port))
        (log (make-string-output-stream))
        (ca (and client-ca (tmp-file client-ca))))
    (loop for (path . app) in routes
          do (srv:add-route router path app :method '(:get :post)
                                            :client-cert (and (member path mtls-paths :test #'string=)
                                                              :required)))
    (make-doh-listener
     :label label :port port :log log
     :server (prog1 (srv:serve (srv:router-app router)
                               :port port :log log
                               :ssl-cert (tmp-file (format nil "~a.pem" cert))
                               :ssl-key (tmp-file (format nil "~a-key.pem" cert))
                               :backend (if http2
                                            (http-server-backend-http2:make-http2-server-backend
                                             :ssl-client-ca ca :ssl-client-verify (and ca client-verify))
                                            (http-server-backend-hunchentoot:make-hunchentoot-backend
                                             :ssl-client-ca ca :ssl-client-verify (and ca client-verify))))
               (sleep 0.2)))))

(defun stop-doh (l) (ignore-errors (srv:stop (dl-server l))))

(defun doh-url (l &optional (path "/dns-query") (host "dns.test"))
  (format nil "https://~a:~d~a" host (dl-port l) path))

(defun count-connected (l)
  "Connections the HTTP/2 backend logged so far."
  (let ((text (get-output-stream-string (dl-log l))))
    (loop for start = 0 then (+ p 1)
          for p = (search " Connected" text :start2 start)
          while p count t)))

;;; --- DoT --------------------------------------------------------------------------

(defclass dot-listener ()
  ((label :initarg :label :reader dot-label)
   (listener :initarg :listener :reader dot-socket)
   (mode :initarg :mode :initform :normal :accessor dot-mode
         :documentation ":NORMAL, :SILENT (never answers), :CLOSE-AFTER-ONE, or an
integer N: hold N queries, then answer them newest first (pipelining).")
   (cert :initarg :cert :initform "server" :reader dot-cert)
   (connections :initform 0 :accessor dot-connections)
   (failed-handshakes :initform 0 :accessor dot-failed-handshakes)
   (lock :initform (bt2:make-lock :name "dot listener") :reader dot-lock)
   (thread :initform nil :accessor dot-thread)))

(defun dot-port (s) (ios:socket-listener-port (dot-socket s)))

(defun %read-frame (stream)
  (let ((head (make-array 2 :element-type '(unsigned-byte 8))))
    (when (= 2 (read-sequence head stream))
      (let* ((n (logior (ash (aref head 0) 8) (aref head 1)))
             (body (make-array n :element-type '(unsigned-byte 8))))
        (when (= n (read-sequence body stream)) body)))))

(defun %write-frame (stream octets)
  (write-sequence (make-array 2 :element-type '(unsigned-byte 8)
                                :initial-contents (list (ldb (byte 8 8) (length octets))
                                                        (ldb (byte 8 0) (length octets))))
                  stream)
  (write-sequence octets stream)
  (finish-output stream))

(defun %dot-serve (s tls n)
  (unwind-protect
       (handler-case
           (let ((held '()))
             (loop for wire = (%read-frame tls)
                   while wire
                   do (let ((query (decode-message wire))
                            (mode (dot-mode s)))
                        (log-query (dot-label s) :query query :octets wire :how "DoT"
                                                 :conn (format nil "connection #~d" n))
                        (unless (eq mode :silent)
                          (push query held)
                          (when (>= (length held) (if (integerp mode) mode 1))
                            (when (integerp mode)
                              (note "    ~a: answering ~{~a~^, ~} (newest first)" (dot-label s)
                                    (mapcar (lambda (q) (dns-question-name
                                                         (first (dns-message-questions q))))
                                            held)))
                            (dolist (q held) (%write-frame tls (encode-message (zone-answer q))))
                            (setf held '())
                            (when (eq mode :close-after-one) (return)))))))
         (error () nil))
    (ignore-errors (close tls))))

(defun start-dot (label &key (mode :normal) (cert "server"))
  (let* ((cert-file (tmp-file (format nil "~a.pem" cert)))   ; *tmp* is not bound in the thread
         (key-file (tmp-file (format nil "~a-key.pem" cert)))
         (s (make-instance 'dot-listener :label label :mode mode :cert cert
                                        :listener (ios:socket-listen "127.0.0.1" 0))))
    (setf (dot-thread s)
          (bt2:make-thread
           (lambda ()
             (loop
               (let ((tls (handler-case
                              (ios:tls-accept (dot-socket s)
                                              :certificate cert-file :key key-file
                                              :handshake-timeout 5)
                            (io-protocol:io-error ()
                              (bt2:with-lock-held ((dot-lock s)) (incf (dot-failed-handshakes s)))
                              :again))))
                 (cond ((null tls) (return))
                       ((eq tls :again))
                       (t (let ((n (bt2:with-lock-held ((dot-lock s)) (incf (dot-connections s)))))
                            (bt2:make-thread (lambda () (%dot-serve s tls n))
                                             :name "dot connection")))))))
           :name (format nil "~a accept" label)))
    s))

(defun stop-dot (s)
  (ignore-errors (ios:close-listener (dot-socket s)))
  (ignore-errors (bt2:join-thread (dot-thread s))))

;;; --- plain UDP --------------------------------------------------------------------

(defclass udp-listener ()
  ((label :initarg :label :reader udp-label)
   (socket :initarg :socket :reader udp-socket)
   (thread :initform nil :accessor udp-thread)))

(defun udp-port (u) (ios:udp-socket-local-port (udp-socket u)))

(defun start-udp (label &key (port 0))
  "A plain DNS server on 127.0.0.1:PORT (UDP) → the listener, or NIL when
the port cannot be bound."
  (let ((socket (handler-case (ios:udp-open :host "127.0.0.1" :port port)
                  (io-protocol:io-error () nil))))
    (when socket
      (let ((u (make-instance 'udp-listener :label label :socket socket))
            (buf (make-array 65535 :element-type '(unsigned-byte 8))))
        (setf (udp-thread u)
              (bt2:make-thread
               (lambda ()
                 (loop
                   (multiple-value-bind (n host from)
                       (handler-case (ios:udp-receive socket buf)
                         (io-protocol:io-error () (values :again)))
                     (cond ((null n) (return))
                           ((eq n :again))
                           (t (let* ((wire (subseq buf 0 n))
                                     (query (ignore-errors (decode-message wire))))
                                (log-query label :query query :octets wire :how "UDP (cleartext)"
                                                 :conn (format nil "from port ~d" from))
                                (when query
                                  (ignore-errors
                                   (ios:udp-send socket (encode-message (zone-answer query :pad nil))
                                                 :host host :port from)))))))))
               :name (format nil "~a udp" label)))
        u))))

(defun stop-udp (u)
  (when u
    (ignore-errors (ios:udp-close (udp-socket u)))
    (ignore-errors (bt2:join-thread (udp-thread u)))))
