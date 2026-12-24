(in-package #:harness-demos-dns)

;;; --- 13: a record type in one form (dns-protocol 0.5.0) ---------------------

;;; URI (RFC 7553, type 256): priority, weight, the target as the rest of the
;;; RDATA. dns-protocol has no class for it; one form gives it one.
(define-record-type uri-record 256
  (priority :u16)
  (weight :u16)
  (target :octets))

(defmethod rdata-text ((r uri-record))
  ;; master-file form, as dnspython prints it: the target quoted
  (format nil "~d ~d ~s" (uri-priority r) (uri-weight r)
          (map 'string #'code-char (uri-target r))))

(defun dnspython-rdata (octets type-text)
  "dnspython's rdata text of the first answer in OCTETS (a whole message)."
  (let* ((lines (dnspy "decode" (hex-string octets)))
         (answer (second (member ";ANSWER" lines :test #'string=)))
         (at (and answer (search (format nil " ~a " type-text) answer))))
    (and at (subseq answer (+ at (length type-text) 2)))))

(defun demo-record-types ()
  (banner "13. A record type in one form: DEFINE-RECORD-TYPE (0.5.0)")
  (note "(define-record-type uri-record 256 (priority :u16) (weight :u16) (target :octets))")
  (let* ((r (make-record 256 "_http._tcp.demo.test" :ttl 300 :priority 10 :weight 1
                                                     :target "https://demo.test/"))
         (octets (encode-message (make-dns-message :id 7 :qr t :answers (list r))))
         (back (first (dns-message-answers (decode-message octets))))
         (python (dnspython-rdata octets "URI")))
    (note "make-record 256 → ~a" (type-of r))
    (note "record-text:     ~a" (record-text back))
    (note "dnspython rdata: ~a" python)
    (check "the wire form decodes back to a URI-RECORD with the same fields"
           (and (typep back 'uri-record) (= 10 (uri-priority back)) (= 1 (uri-weight back))
                (equalp (uri-target r) (uri-target back))))
    (check "dnspython reads our octets as the same URI rdata"
           (equal python (rdata-text back))))
  (section "a value that does not fit its field is an error, not cut to width")
  (dolist (bad (list (list :srv :priority 1 :weight 1 :port 70000 :target "sip.demo.test")
                     (list :mx :preference -1 :exchange "mail.demo.test")
                     (list :a :address "2001:db8::1")
                     (list :txt :data '())
                     (list 256 :priority 1 :weight 1)))
    (let ((e (handler-case (progn (encode-message
                                   (make-dns-message
                                    :answers (list (apply #'make-record (first bad) "x.demo.test"
                                                          (rest bad)))))
                                  nil)
               (dns-syntax-error (e) e))))
      (note "~s → ~a" bad (if e (describe-condition e) "encoded"))
      (check (format nil "~a: DNS-SYNTAX-ERROR" (first bad)) (typep e 'dns-syntax-error)))))

;;; --- 14: the privacy policy of SERVER-RESOLVER (0.5.0) ----------------------

;;; A server-resolver transport for the demo: plain UDP to the zone servers
;;; through dns-backend-stub's QUERY-SERVER, with a simulated certificate
;;; check: the servers in BAD fail authentication (as a DoT server with a
;;; certificate for another name would).
(defclass checked-resolver (server-resolver)
  ((bad :initarg :bad :initform '() :reader checked-bad)))

(defun label (server)
  (if (typep server 'zone-server)
      (server-name server)
      (format nil "~a:~a" (car server) (cdr server))))

(defmethod resolver-exchange ((r checked-resolver) server query &key timeout (authenticate t))
  (when (and authenticate (member server (checked-bad r)))
    (error 'dns-tls-authentication-error
           :server (label server) :message "certificate is not for this name (simulated)"))
  (destructuring-bind (host . port) (ns server)
    (handler-case (stub:query-server query host port :timeout timeout)
      (dns-error (e) (error e))
      (error (e) (error 'dns-transport-error :server (label server)
                                             :message (describe-condition e))))))

(defun rule-of (decision)
  (policy-protocol:policy-rule-id (policy-protocol:decision-rule decision)))

(defun explain (decision)
  (dolist (line (lines (with-output-to-string (s) (policy-protocol:policy-explain decision s))))
    (note "  | ~a" line)))

(defun demo-privacy ()
  (banner "14. Privacy downgrades decided by one policy (0.5.0)")
  (section "strict (the default): ns1's certificate fails, ns2 is asked")
  (let ((r (make-instance 'checked-resolver :servers (list *ns1* *ns2*) :bad (list *ns1*)
                                            :timeout 1 :attempts 1)))
    (note "→ ~s" (texts (resolve "host.demo.test" :a :resolver r)))
    (let ((log (show-log)))
      (check "ns1 never gets the query unauthenticated; ns2 answers"
             (and (= 1 (length log)) (search "ns2" (first log))))))
  (section "strict, every certificate fails: DNS-NO-NAMESERVERS says why, USE-VALUE answers")
  (let* ((r (make-instance 'checked-resolver :servers (list *ns1*) :bad (list *ns1*)
                                             :timeout 1 :attempts 1))
         (refusals '())
         (records (handler-bind
                      ((dns-no-nameservers
                         (lambda (c)
                           (setf refusals (dns-no-nameservers-refusals c))
                           (note "handler: ~a" (describe-condition c))
                           (note "  refused by rule ~s; restarts ~s → (use-value <cached A>)"
                                 (mapcar #'rule-of refusals) (our-restarts))
                           (use-value (list (make-record :a "host.demo.test" :address "192.0.2.10"))))))
                    (resolve "host.demo.test" :a :resolver r))))
    (when refusals (explain (first refusals)))
    (take-log)
    (check "the refusal names the strict-privacy rule, the cached record comes back"
           (and (equal '("strict-privacy") (mapcar #'rule-of refusals))
                (equal '("192.0.2.10") (texts records)))))
  (section ":privacy :opportunistic: the same server again, unauthenticated, with a warning")
  (let* ((r (make-instance 'checked-resolver :servers (list *ns1*) :bad (list *ns1*)
                                             :privacy :opportunistic :timeout 1 :attempts 1))
         (decisions '())
         (records (handler-bind ((dns-privacy-downgrade
                                   (lambda (w)
                                     (push (dns-privacy-downgrade-decision w) decisions)
                                     (note "warning: ~a" w)
                                     (muffle-warning w))))
                    (resolve "host.demo.test" :a :resolver r))))
    (when decisions (explain (first decisions)))
    (note "→ ~s" (texts records))
    (show-log)
    (check "permitted by opportunistic-unauthenticated; the answer comes back"
           (and (equal '("opportunistic-unauthenticated") (mapcar #'rule-of decisions))
                (equal '("192.0.2.10") (texts records)))))
  (section ":opportunistic with a :fallback: every server dead, the plain resolver answers")
  (let* ((dead (list (cons "127.0.0.1" (dead-port))))
         (r (make-instance 'checked-resolver :servers dead :privacy :opportunistic
                                             :fallback (resolver-for (list *ns2*))
                                             :timeout 1 :attempts 1))
         (kinds '())
         (records (handler-bind ((dns-privacy-downgrade
                                   (lambda (w)
                                     (push (list (dns-privacy-downgrade-kind w)
                                                 (rule-of (dns-privacy-downgrade-decision w)))
                                           kinds)
                                     (muffle-warning w))))
                    (resolve "host.demo.test" :a :resolver r))))
    (note "downgrades: ~s → ~s" kinds (texts records))
    (show-log)
    (check "cleartext through the fallback, by rule opportunistic-cleartext"
           (and (equal '((:cleartext "opportunistic-cleartext")) kinds)
                (equal '("192.0.2.10") (texts records))))
    (section "(setf (resolver-privacy r) :strict) on that resolver: the fallback is refused now")
    (setf (resolver-privacy r) :strict)
    (let ((e (handler-case (progn (resolve "host.demo.test" :a :resolver r) nil)
               (dns-no-nameservers (e) e))))
      (note "→ ~a" (and e (describe-condition e)))
      (when e (note "  refusals: ~s" (mapcar #'rule-of (dns-no-nameservers-refusals e))))
      (let ((log (show-log)))
        (check "strict wins at query time: nothing sent in clear"
               (and e (null log)
                    (equal '("strict-privacy") (mapcar #'rule-of (dns-no-nameservers-refusals e)))))))))
