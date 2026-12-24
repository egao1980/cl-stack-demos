(in-package #:harness-demos-dns)

;;; --- 16: SVCB and HTTPS records (dns-protocol 0.8.0) -------------------------

(defun svcb-zone ()
  "HTTPS and SVCB records for the demo zone: a service, an alias, a DDR answer."
  (add-records
   (make-record :https "svc.demo.test" :ttl 300 :priority 1 :target "."
                :params '((:port . 8443) (:alpn "h2" "h3")
                          (:ipv6hint "2001:db8::10") (:ipv4hint "192.0.2.10")))
   (make-record :https "svc.demo.test" :ttl 300 :priority 2 :target "backup-mail.demo.test"
                :params '((:alpn "h2") (:mandatory :alpn)))
   (make-record :https "alias.demo.test" :ttl 300 :priority 0 :target "svc.demo.test")
   (make-record :svcb "_dns.resolver.arpa" :ttl 300 :priority 1 :target "ns1.demo.test"
                :params '((:alpn "h2") (:port . 443) (:dohpath . "/dns-query{?dns}")
                          (:ipv4hint "192.0.2.53")))))

(defun swap-octets (octets old new)
  "OCTETS with the run OLD replaced by NEW (same length)."
  (let ((at (search old octets)) (copy (copy-seq octets)))
    (assert at () "~s not in the octets" old)
    (replace copy new :start1 at)
    copy))

(defun demo-svcb ()
  (banner "16. SVCB and HTTPS records (dns-protocol 0.8.0)")
  (note "RFC 9460: SvcPriority, TargetName, SvcParams; dohpath (RFC 9461) for DDR.")
  (svcb-zone)
  (let ((r (resolver-for (list *ns1*))))
    (section "(resolve \"svc.demo.test\" :https): two ServiceMode records")
    (multiple-value-bind (records response) (resolve "svc.demo.test" :https :resolver r)
      (show-log)
      (dolist (rec records) (note "record-text: ~a" (record-text rec)))
      (let* ((first (first records))
             (python (dnspython-rdata (encode-message response) "HTTPS")))
        (note "svcb-params: ~s" (svcb-params first))
        (note "(svcb-param r \"ALPN\") → ~s, (svcb-param r 3) → ~s, (svcb-param r :ech) → ~s"
              (svcb-param first "ALPN") (svcb-param first 3)
              (multiple-value-list (svcb-param first :ech)))
        (check "two HTTPS-RECORDs, a subclass of SVCB-RECORD"
               (and (= 2 (length records)) (every (lambda (x) (typep x 'svcb-record)) records)
                    (typep first 'https-record)))
        (check "params come back sorted by key code (alpn 1, port 3, ipv4hint 4, ipv6hint 6)"
               (equal '(:alpn :port :ipv4hint :ipv6hint) (mapcar #'car (svcb-params first))))
        (check "hints are ip-protocol addresses again"
               (every (lambda (a) (not (stringp a))) (svcb-param first :ipv4hint)))
        (note "dnspython rdata: ~a" python)
        (check "dnspython reads the server's octets as the same text"
               (equal python (rdata-text first)))))
    (section "AliasMode: alias.demo.test → svc.demo.test")
    (let ((alias (first (resolve "alias.demo.test" :https :resolver r))))
      (take-log)
      (note "~a" (record-text alias))
      (check "priority 0 is AliasMode" (svcb-alias-mode-p alias))
      (check "its target is the service name" (string= "svc.demo.test" (svcb-target alias))))
    (section "DDR (RFC 9462): SVCB at _dns.resolver.arpa with dohpath")
    (let ((ddr (first (resolve "_dns.resolver.arpa" :svcb :resolver r))))
      (take-log)
      (note "~a" (record-text ddr))
      (check "dohpath reads back as a URI template"
             (equal "/dns-query{?dns}" (svcb-param ddr :dohpath))))
    (section "no HTTPS record: DNS-NO-ANSWER, USE-VALUE with a default")
    (let ((answer
            (handler-bind ((dns-no-answer
                             (lambda (c)
                               (note "handler: ~a" (describe-condition c))
                               (invoke-restart
                                'use-value
                                (list (make-record :https "host.demo.test" :ttl 0 :priority 1
                                                   :target "." :params '((:alpn "http/1.1"))))))))
              (resolve "host.demo.test" :https :resolver r))))
      (take-log)
      (note "→ ~a" (record-text (first answer)))
      (check "(use-value (list default)) → the default record"
             (equal '("http/1.1") (svcb-param (first answer) :alpn)))))
  (section "untrusted input: keys out of order → DNS-FORMAT-ERROR")
  (let* ((good (encode-message
                (make-dns-message :id 9 :qr t
                                  :answers (list (make-record :https "svc.demo.test" :ttl 60
                                                              :priority 1 :target "."
                                                              :params '((:alpn "h2") (:port . 443)))))))
         ;; alpn (1) = 00 01 00 03 02 'h' '2'; port (3) = 00 03 00 02 01 bb
         (bad (swap-octets good #(0 1 0 3 2 104 50 0 3 0 2 1 187)
                           #(0 3 0 2 1 187 0 1 0 3 2 104 50)))
         (e (handler-case (progn (decode-message bad) nil) (dns-format-error (e) e))))
    (note "port before alpn → ~a" (if e (describe-condition e) "decoded"))
    (check "DNS-FORMAT-ERROR (RFC 9460 §2.2: keys strictly increasing)" (typep e 'dns-format-error)))
  (section "encoder refusals: DNS-SYNTAX-ERROR")
  (dolist (params '(((:port . 70000)) ((:alpn)) ((:mandatory :port)) ((:bogus . 1))))
    (let ((e (handler-case
                 (progn (encode-message
                         (make-dns-message
                          :answers (list (make-record :https "x.demo.test" :priority 1
                                                      :target "." :params params))))
                        nil)
               (dns-syntax-error (e) e))))
      (note "~s → ~a" params (if e (describe-condition e) "encoded"))
      (check (format nil "~s: DNS-SYNTAX-ERROR" params) (typep e 'dns-syntax-error)))))
