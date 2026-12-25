(in-package #:harness-demos-dns)

;;; --- 19: designated resolvers over DoT (dns-backend-dot 0.4.0, RFC 9462) ---
;;; A DoT server for demo.test on 127.0.0.1 (io-socket tls-accept). Its
;;; certificate comes from a demo CA made here with crypto-protocol and names
;;; dot.demo.test and the IP 127.0.0.1.

(defvar *pki-dir* nil "Where the demo CA and the DoT server's key pair are written.")

(defun pki-file (name) (namestring (merge-pathnames name *pki-dir*)))

(defun write-pem (name text)
  (with-open-file (s (pki-file name) :direction :output :if-exists :supersede)
    (write-string text s)))

(defun make-dot-pki ()
  "Write ca.pem, dot.pem and dot-key.pem under *PKI-DIR*."
  (let* ((ca-key (cp:generate-key-pair :ec :curve :p-256))
         (key (cp:generate-key-pair :ec :curve :p-256))
         (ca (cp:make-self-signed-certificate
              ca-key :subject '(("O" . "dns demo") ("CN" . "dns demo CA"))
                     :ca t :path-length 0
                     :key-usage '(:key-cert-sign :crl-sign :digital-signature) :days 2))
         (cert (cp:make-certificate
                :subject '(("O" . "dns demo") ("CN" . "dot.demo.test"))
                :issuer ca :public-key (cp:private-key-public-key key) :signing-key ca-key
                :subject-alt-names '((:dns "dot.demo.test") (:ip "127.0.0.1"))
                :key-usage '(:digital-signature) :extended-key-usage '(:server-auth) :days 2)))
    (write-pem "ca.pem" (cp:encode-certificate ca))
    (write-pem "dot.pem" (cp:encode-certificate cert))
    (write-pem "dot-key.pem" (cp:encode-private-key key))))

(defstruct (dot-zone-server (:conc-name dz-)) listener thread server)

(defun dz-port (s) (ios:socket-listener-port (dz-listener s)))

(defun %dot-serve (server tls)
  "Answer framed queries on TLS until the client closes it."
  (unwind-protect
       (handler-case
           (loop
             (let ((head (make-array 2 :element-type '(unsigned-byte 8))))
               (unless (= 2 (read-sequence head tls)) (return))
               (let* ((len (logior (ash (aref head 0) 8) (aref head 1)))
                      (body (make-array len :element-type '(unsigned-byte 8))))
                 (unless (= len (read-sequence body tls)) (return))
                 (dolist (reply (handle-query server (decode-message body) :dot))
                   (let ((octets (%octets reply)))
                     (write-sequence (%u16 (length octets)) tls)
                     (write-sequence octets tls)))
                 (finish-output tls))))
         (error () nil))
    (ignore-errors (close tls))))

(defun start-dot-zone-server ()
  "A DoT server named \"dot\" on 127.0.0.1, answering from the zone."
  (let* ((cert (pki-file "dot.pem"))
         (key (pki-file "dot-key.pem"))
         (server (make-instance 'zone-server :name "dot"))
         (listener (ios:socket-listen "127.0.0.1" 0)))
    (make-dot-zone-server
     :listener listener :server server
     :thread (bt2:make-thread
              (lambda ()
                (loop
                  (let ((tls (handler-case
                                 (ios:tls-accept listener :certificate cert :key key
                                                          :handshake-timeout 5)
                               (io-protocol:io-error () :again))))
                    (cond ((null tls) (return))
                          ((eq tls :again))
                          (t (bt2:make-thread (lambda () (%dot-serve server tls))
                                              :name "dns demo DoT connection"))))))
              :name "dns demo DoT accept"))))

(defun stop-dot-zone-server (s)
  (ignore-errors (ios:close-listener (dz-listener s)))
  (ignore-errors (bt2:join-thread (dz-thread s))))

(defun dot-ddr-zone (port)
  "_dns.resolver.arpa: a DoH designation (priority 1; dns-backend-doh is not
loaded here) and a DoT one (priority 2) for the DoT server on PORT."
  (remhash (cons "_dns.resolver.arpa" :svcb) *zone*)
  (add-records
   (make-record :svcb "_dns.resolver.arpa" :ttl 300 :priority 1 :target "doh.demo.test"
                :params '((:alpn "h2") (:dohpath . "/dns-query{?dns}")))
   (make-record :svcb "_dns.resolver.arpa" :ttl 120 :priority 2 :target "dot.demo.test"
                :params (list '(:alpn "dot") (cons :port port) '(:ipv4hint "127.0.0.1")))))

(defun show-dot-resolver (r)
  (let ((s (first (resolver-servers r))))
    (note "→ ~a: server ~a:~d via ~{~a~^ ~}, certificate must list ~a, privacy ~(~s~)"
          (type-of r) (dot:dot-server-name s) (dot:dot-server-port s)
          (dot:dot-server-addresses s) (dot:dot-server-certificate-address s)
          (resolver-privacy r))))

(defun demo-ddr-dot ()
  (banner "19. Designated resolvers over DoT (dns-backend-dot 0.4.0, RFC 9462)")
  (note "dns-backend-dot specializes make-designated-resolver: a DoT designation becomes a")
  (note "dot-resolver. A DoT server for demo.test runs on 127.0.0.1; its certificate, from a")
  (note "demo CA made with crypto-protocol, names dot.demo.test and IP 127.0.0.1.")
  (let ((*pki-dir* (uiop:ensure-directory-pathname
                    (merge-pathnames (format nil "dns-demo-pki-~36r" (random (expt 36 8) (make-random-state t)))
                                     (uiop:temporary-directory))))
        (dz nil))
    (ensure-directories-exist *pki-dir*)
    (unwind-protect
         (progn
           (make-dot-pki)
           (setf dz (start-dot-zone-server))
           (dot-ddr-zone (dz-port dz))
           (let ((plain (resolver-for (list *ns1*)))
                 (keys (list :ca-file (pki-file "ca.pem") :timeout 2)))
             (section "(discover-designated-resolvers plain \"127.0.0.1\")")
             (let ((ds (discover-designated-resolvers plain "127.0.0.1")))
               (show-log)
               (mapc #'show-designation ds)
               (check "DoH first, then DoT; both verified"
                      (and (equal '(:doh :dot) (mapcar #'designation-protocol ds))
                           (every (lambda (d) (eq :verified (designation-mode d))) ds)))
               (section "(make-designated-resolver dot :privacy :opportunistic :ca-file … :timeout 2)")
               (let ((r (apply #'make-designated-resolver (second ds) :privacy :opportunistic keys)))
                 (unwind-protect
                      (progn
                        (show-dot-resolver r)
                        (check "verified designation: privacy :strict whatever the caller asked"
                               (eq :strict (resolver-privacy r)))
                        (let ((answer (resolve "host.demo.test" :a :resolver r)))
                          (note "host.demo.test A → ~a" (texts answer))
                          (let ((log (show-log)))
                            (check "answered over DoT by the dot server, chain + name + IP checked"
                                   (and (equal '("192.0.2.10") (texts answer))
                                        (= 1 (length log)) (search "DOT" (first log)))))))
                   (dot:close-dot-resolver r))))
             (section "make-ddr-resolver: DoH passed over (no backend here), DoT used")
             (let ((r (make-ddr-resolver plain "127.0.0.1" :initargs keys)))
               (let ((answer (resolve "host.demo.test" :a :resolver r)))
                 (note "host.demo.test A → ~a; designation ~a" (texts answer)
                       (ddr-resolver-designation r))
                 (let ((log (show-log)))
                   (check "one SVCB query to ns1, then the A query over DoT"
                          (and (equal '("192.0.2.10") (texts answer))
                               (= 2 (length log)) (search "ns1" (first log)) (search "DOT" (second log))
                               (typep (ddr-resolver-current r) 'dot:dot-resolver)))))
               (dot:close-dot-resolver (ddr-resolver-current r)))
             (section "the certificate does not list the plain resolver's IP: refused, nothing sent")
             (note "The caller knows its plain resolver as 192.0.2.1, an IP the certificate does not name.")
             (let* ((d (second (discover-designated-resolvers plain "192.0.2.1")))
                    (r (apply #'make-designated-resolver d keys))
                    (restarts '()))
               (take-log)
               (unwind-protect
                    (let ((answer
                            (handler-bind
                                ((dns-no-nameservers
                                   (lambda (c)
                                     (dolist (e (dns-no-nameservers-errors c))
                                       (note "failed: ~a" (describe-condition (cdr e))))
                                     (setf restarts (mapcar #'restart-name
                                                            (remove-if-not #'restart-name (compute-restarts c))))
                                     (note "restarts ~{~(~a~)~^ ~}; the handler answers with use-value" restarts)
                                     (use-value '() c))))
                              (resolve "host.demo.test" :a :resolver r))))
                      (check "dns-tls-authentication-error, use-value answered (), the dot server saw nothing"
                             (and (null answer) (member 'use-value restarts) (null (show-log)))))
                 (dot:close-dot-resolver r)))
             (section "opportunistic: a private plain resolver, same IP only")
             (let* ((d (second (discover-designated-resolvers plain "192.168.1.1" :privacy :opportunistic)))
                    (r (apply #'make-designated-resolver d keys)))
               (take-log)
               (show-dot-resolver r)
               (note "(not queried: nothing listens on 192.168.1.1 here; a failed check would go on")
               (note " encrypted with a dns-privacy-downgrade warning)")
               (check "opportunistic: dial 192.168.1.1 only, privacy :opportunistic"
                      (and (eq :opportunistic (resolver-privacy r))
                           (equal '("192.168.1.1") (dot:dot-server-addresses (first (resolver-servers r))))))
               (dot:close-dot-resolver r))))
      (when dz (stop-dot-zone-server dz))
      (uiop:delete-directory-tree *pki-dir* :validate t :if-does-not-exist :ignore))))
