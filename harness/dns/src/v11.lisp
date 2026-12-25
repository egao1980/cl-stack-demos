(in-package #:harness-demos-dns)

;;; --- 18: designated resolvers (dns-protocol 0.11.0, RFC 9462) ---------------------

(defun ddr-zone ()
  "More _dns.resolver.arpa SVCB records beside section 16's DoH one: a DoT
designation and three records DDR passes over."
  (add-records
   (make-record :svcb "_dns.resolver.arpa" :ttl 120 :priority 2 :target "dot.demo.test"
                :params '((:alpn "dot") (:ipv4hint "192.0.2.54")))
   (make-record :svcb "_dns.resolver.arpa" :ttl 300 :priority 3 :target "quic.demo.test"
                :params '((:alpn "h3") (:dohpath . "/dns-query{?dns}")))
   (make-record :svcb "_dns.resolver.arpa" :ttl 300 :priority 4 :target "nopath.demo.test"
                :params '((:alpn "h2")))
   (make-record :svcb "_dns.resolver.arpa" :ttl 300 :priority 0 :target "ns1.demo.test")))

(defun show-designation (d)
  (note "~(~a~) ~a:~d alpn ~s~@[ url ~a~] → ~:[no address (the name is resolved)~;~:*~{~a~^ ~}~], ~(~a~), priority ~d, TTL ~d"
        (designation-protocol d) (designation-target d) (designation-port d)
        (designation-alpn d) (designation-url d) (mapcar #'addr (designation-addresses d))
        (designation-mode d) (designation-priority d) (designation-ttl d)))

(defun stand-in-maker (server &optional (protocols '(:doh :dot)))
  "A MAKER for the demo, which runs no DoH or DoT server: a stub resolver to
SERVER for designations of PROTOCOLS. Other designations go to
MAKE-DESIGNATED-RESOLVER, which signals DNS-DESIGNATION-UNSUPPORTED here (no
backend loaded), so the DDR-RESOLVER passes them over."
  (lambda (d &rest initargs)
    (if (member (designation-protocol d) protocols)
        (resolver-for (list server))
        (apply #'make-designated-resolver d initargs))))

(defun doh-only-maker (designation &rest keys)
  "MAKE-DESIGNATED-RESOLVER for DoH designations only (dns-backend-doh is not
loaded, so it signals DNS-DESIGNATION-UNSUPPORTED); DoT ones are refused the same way."
  (if (eq :doh (designation-protocol designation))
      (apply #'make-designated-resolver designation keys)
      (error 'dns-designation-unsupported :designation designation)))

(defun demo-ddr ()
  (banner "18. Designated resolvers (dns-protocol 0.11.0, RFC 9462)")
  (note "Ask the plain resolver for _dns.resolver.arpa SVCB; DoH / DoT designations come back as data.")
  (ddr-zone)
  (let ((plain (resolver-for (list *ns1*))))
    (section "(discover-designated-resolvers plain \"127.0.0.1\")")
    (multiple-value-bind (designations skipped ttl)
        (discover-designated-resolvers plain "127.0.0.1")
      (show-log)
      (mapc #'show-designation designations)
      (dolist (s skipped)
        (note "skipped: priority ~d ~a → ~s" (svcb-priority (car s)) (svcb-target (car s)) (cdr s)))
      (note "TTL ~d (the smallest of the SVCB records)" ttl)
      (check "one DoH, then one DoT, in SvcPriority order"
             (equal '(:doh :dot) (mapcar #'designation-protocol designations)))
      (check (format nil "DoH url ~a" (designation-url (first designations)))
             (equal "https://ns1.demo.test/dns-query{?dns}" (designation-url (first designations))))
      (check "skip reasons: alias-mode, unsupported-alpn (h3 only), no-dohpath"
             (equal '(:unsupported-alpn :no-dohpath :alias-mode)
                    (mapcar #'cdr skipped)))
      (check "verified: connect to the hints; the certificate must name 127.0.0.1"
             (every (lambda (d) (and (eq :verified (designation-mode d))
                                     (equal "127.0.0.1" (addr (designation-resolver-address d)))))
                    designations))
      (check "TTL 120" (eql 120 ttl)))
    (section "opportunistic mode: only for a private or link-local plain resolver")
    (note "ADDRESS is the plain resolver's IP as the caller knows it; here the same")
    (note "loopback server stands in for one on a LAN at 192.168.1.1.")
    (dolist (case '(("127.0.0.1" :opportunistic) ("192.168.1.1" :strict) ("192.168.1.1" :opportunistic)))
      (destructuring-bind (address privacy) case
        (let* ((d (first (discover-designated-resolvers plain address :privacy privacy)))
               (decision (designation-decision d)))
          (take-log)
          (note "~a, :privacy ~(~s~) → ~(~a~), rule ~a, connect to ~{~a~^ ~}"
                address privacy (designation-mode d) (rule-of decision)
                (mapcar #'addr (designation-addresses d)))
          (explain decision)
          (check (format nil "~a ~(~s~): ~(~a~)" address privacy (designation-mode d))
                 (eq (designation-mode d)
                     (if (and (eq privacy :opportunistic) (string= address "192.168.1.1"))
                         :opportunistic
                         :verified))))))
    (section "no backend loaded: dns-designation-unsupported")
    (let* ((d (first (discover-designated-resolvers plain "127.0.0.1")))
           (e (handler-case (progn (make-designated-resolver d) nil)
                (dns-designation-unsupported (e) e))))
      (take-log)
      (note "(make-designated-resolver doh) → ~a" (describe-condition e))
      (check "the condition names the designation"
             (and e (eq d (dns-designation-unsupported-designation e)))))
    (section "make-ddr-resolver with no usable backend: dns-no-designation, restart use-plain-resolver")
    (note "dns-backend-dot is loaded for section 19, so this MAKER leaves DoT designations out")
    (let* ((r (make-ddr-resolver plain "127.0.0.1" :maker #'doh-only-maker))
           (answer
             (handler-bind ((dns-no-designation
                              (lambda (c)
                                (note "handler: ~a; restarts ~{~a~^ ~}" (describe-condition c)
                                      (mapcar #'restart-name
                                              (remove-if-not #'restart-name (compute-restarts c))))
                                (invoke-restart 'use-plain-resolver))))
               (resolve "host.demo.test" :a :resolver r))))
      (show-log)
      (check (format nil "the plain resolver answers: ~a; ~d discovery" (texts answer)
                     (ddr-resolver-discoveries r))
             (and (equal '("192.0.2.10") (texts answer)) (= 1 (ddr-resolver-discoveries r))
                  (null (ddr-resolver-designation r)))))
    (section "a stand-in MAKER: queries go to the designated resolver, rediscovered after the TTL")
    (note "No DoH server runs here and dot.demo.test:853 is a documentation address, so this")
    (note "MAKER returns a stub resolver to ns2; the log shows who is asked. Section 19 has a real DoT one.")
    (let* ((*clock* 0)
           (r (make-ddr-resolver plain "127.0.0.1" :clock (lambda () *clock*)
                                                  :maker (stand-in-maker *ns2*))))
      (resolve "host.demo.test" :a :resolver r)
      (let ((log (show-log)))
        (check (format nil "t = 0: discovery via ns1, the query via ns2; designation ~a"
                       (ddr-resolver-designation r))
               (and (= 2 (length log)) (search "ns1" (first log)) (search "ns2" (second log))
                    (eq :doh (designation-protocol (ddr-resolver-designation r))))))
      (setf *clock* 119)
      (resolve "host.demo.test" :a :resolver r)
      (check "t = 119: no new discovery" (and (= 1 (length (show-log))) (= 1 (ddr-resolver-discoveries r))))
      (setf *clock* 120)
      (resolve "host.demo.test" :a :resolver r)
      (check "t = 120: the TTL is used up, discovered again"
             (and (= 2 (length (show-log))) (= 2 (ddr-resolver-discoveries r)))))
    (section "a MAKER for DoT only: the DoH designation is passed over")
    (let ((r (make-ddr-resolver plain "127.0.0.1" :maker (stand-in-maker *ns2* '(:dot)))))
      (resolve "host.demo.test" :a :resolver r)
      (take-log)
      (check (format nil "designation ~a" (ddr-resolver-designation r))
             (eq :dot (designation-protocol (ddr-resolver-designation r)))))
    (section "failures")
    (let* ((e (handler-case (progn (discover-designated-resolvers plain "ns1.demo.test") nil)
                (error (e) e)))
           (log (take-log)))
      (note "ADDRESS \"ns1.demo.test\" → ~a" (describe-condition e))
      (check "not an IP: ip-parse-error, nothing sent"
             (and (typep e 'ip-protocol:ip-parse-error) (null log))))
    (let ((e (handler-case (progn (discover-designated-resolvers (resolver-for (list *ns-refused*))
                                                                 "127.0.0.1")
                                  nil)
               (dns-error (e) e))))
      (take-log)
      (note "a plain resolver that answers REFUSED → ~a" (describe-condition e))
      (check "other failures reach the caller: dns-refused" (typep e 'dns-refused)))))
