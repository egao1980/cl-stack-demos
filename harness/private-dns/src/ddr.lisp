(in-package #:harness-demos-private-dns)

;;; --- 13: designated resolvers over DoH (dns-backend-doh 0.3.0, RFC 9462) -----
;;; A stand-in plain resolver answers _dns.resolver.arpa SVCB with a DoH
;;; designation for the loopback DoH server (*DOH*, dns.test + IP 127.0.0.1).

(defclass ddr-plain-resolver (dns-resolver)
  ((port :initarg :port :reader ddr-port)
   (asked :initform 0 :accessor ddr-asked))
  (:documentation "Answers _dns.resolver.arpa SVCB: DoH at dns.test:PORT, hint 127.0.0.1."))

(defmethod resolver-query ((r ddr-plain-resolver) message)
  (incf (ddr-asked r))
  (make-dns-message :id (dns-message-id message) :qr t :rd t :ra t
                    :questions (dns-message-questions message)
                    :answers (list (make-record :svcb "_dns.resolver.arpa" :ttl 300 :priority 1
                                                                         :target "dns.test"
                                                                         :params (list '(:alpn "h2" "http/1.1")
                                                                                       (cons :port (ddr-port r))
                                                                                       '(:dohpath . "/dns-query{?dns}")
                                                                                       '(:ipv4hint "127.0.0.1"))))))

(defun show-doh-resolver (r)
  (let ((s (first (resolver-servers r))))
    (note "→ ~a: ~a via ~{~a~^ ~}, certificate must list ~a, privacy ~(~s~)"
          (type-of r) (doh:doh-server-url s) (doh:doh-server-addresses s)
          (doh:doh-server-certificate-address s) (resolver-privacy r))))

(defun demo-ddr ()
  (banner "13. Designated resolvers over DoH (dns-backend-doh 0.3.0, RFC 9462)")
  (note "dns-backend-doh specializes make-designated-resolver: a DoH designation becomes a")
  (note "doh-resolver. A stand-in plain resolver answers _dns.resolver.arpa SVCB with dns.test,")
  (note "the open DoH route's port and hint 127.0.0.1; server.pem names dns.test and IP 127.0.0.1.")
  (let ((plain (make-instance 'ddr-plain-resolver :port (dl-port *doh*)))
        (keys (list :ca-file (ca) :timeout 3)))
    (section "(discover-designated-resolvers plain \"127.0.0.1\")")
    (let ((d (first (discover-designated-resolvers plain "127.0.0.1"))))
      (note "~(~a~) ~a, mode ~(~s~), addresses ~{~a~^ ~}" (designation-protocol d) (designation-url d)
            (designation-mode d) (mapcar #'ip-protocol:ip-string (designation-addresses d)))
      (check "one DoH designation, verified" (and (typep d 'doh-designation) (eq :verified (designation-mode d))))
      (section "(make-designated-resolver d :privacy :opportunistic :ca-file … :timeout 3)")
      (let ((r (apply #'make-designated-resolver d :privacy :opportunistic keys)))
        (unwind-protect
             (progn
               (show-doh-resolver r)
               (check "verified designation: privacy :strict whatever the caller asked"
                      (eq :strict (resolver-privacy r)))
               (show-resolve "intranet.corp.test" :a r '("10.0.0.10"))
               (let ((log (show-log)))
                 (check "answered over DoH by the open route, chain + name + IP checked"
                        (and (= 1 (length log)) (equal "doh" (getf (first log) :server))))))
          (doh:close-doh-resolver r))))
    (section "make-ddr-resolver: discovery, then DoH")
    (setf (ddr-asked plain) 0)
    (let ((r (make-ddr-resolver plain "127.0.0.1" :initargs keys)))
      (show-resolve "nas.corp.test" :a r)
      (note "designation ~a" (ddr-resolver-designation r))
      (let ((log (show-log)))
        (check "one SVCB query to the plain resolver, then the A query over DoH"
               (and (= 1 (ddr-asked plain)) (= 1 (length log))
                    (typep (ddr-resolver-current r) 'doh:doh-resolver))))
      (doh:close-doh-resolver (ddr-resolver-current r)))
    (section "the certificate does not list the plain resolver's IP: refused, nothing sent")
    (note "The caller knows its plain resolver as 192.0.2.1, an IP server.pem does not name.")
    (let* ((d (first (discover-designated-resolvers plain "192.0.2.1")))
           (r (apply #'make-designated-resolver d keys))
           (restarts '()))
      (take-log)
      (unwind-protect
           (let ((answer
                   (handler-bind
                       ((dns-no-nameservers
                          (lambda (c)
                            (print-failures c)
                            (setf restarts (mapcar #'restart-name
                                                   (remove-if-not #'restart-name (compute-restarts c))))
                            (note "restarts ~{~(~a~)~^ ~}; the handler answers with use-value" restarts)
                            (use-value '() c))))
                     (resolve "intranet.corp.test" :a :resolver r))))
             (check "dns-tls-authentication-error, use-value answered (), the DoH server saw nothing"
                    (and (null answer) (member 'use-value restarts) (null (show-log)))))
        (doh:close-doh-resolver r)))
    (section "opportunistic: a private plain resolver, same IP only")
    (let* ((d (first (discover-designated-resolvers plain "192.168.1.1" :privacy :opportunistic)))
           (r (apply #'make-designated-resolver d keys)))
      (show-doh-resolver r)
      (note "(not queried: nothing listens on 192.168.1.1 here; a failed check would go on")
      (note " over HTTPS with a dns-privacy-downgrade warning)")
      (check "opportunistic: dial 192.168.1.1 only, privacy :opportunistic"
             (and (eq :opportunistic (resolver-privacy r))
                  (equal '("192.168.1.1") (doh:doh-server-addresses (first (resolver-servers r))))))
      (doh:close-doh-resolver r))))
