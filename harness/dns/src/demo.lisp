(in-package #:harness-demos-dns)

;;; The servers every section uses (started by RUN-DEMOS).
(defvar *ns1*) (defvar *ns2*) (defvar *ns-drop*) (defvar *ns-servfail*)
(defvar *ns-refused*) (defvar *ns-noedns*) (defvar *ns-spoof*)

(defun ns (server) (if (typep server 'zone-server) (server-address server) server))

(defun resolver-for (servers &key (timeout 1) (attempts 2) search (ndots 1) rotate use-tcp
                                  (edns t) (udp-size 1232) lifetime)
  "A stub resolver for SERVERS (ZONE-SERVERs or (host . port)), with an explicit
configuration: nothing comes from /etc/resolv.conf."
  (stub:make-stub-resolver
   :config (stub:make-resolver-config :nameservers (mapcar #'ns servers) :search search
                                      :ndots ndots :timeout timeout :attempts attempts
                                      :rotate rotate :use-tcp use-tcp)
   :edns edns :udp-size udp-size :lifetime lifetime))

(defun addr (a) (ip-protocol:ip-string a))

(defun outcome (name type &rest keys)
  "Resolve and describe the result in one line: rdata texts or the condition."
  (multiple-value-bind (result secs) (timed (apply #'resolve name type keys))
    (values (if (typep result 'condition)
                (describe-condition result)
                (format nil "~{~a~^ | ~}" (texts result)))
            secs result)))

;;; --- 1 ---------------------------------------------------------------------------

(defun demo-zone ()
  (banner "1. A loopback authoritative server for demo.test")
  (note "Written in this demo with dns-protocol's codec (decode-message / encode-message)")
  (note "and io-socket: UDP and TCP on one port of 127.0.0.1, one thread each. Each")
  (note "server has a mode; every query any of them sees is logged.")
  (dolist (s (list *ns1* *ns2* *ns-drop* *ns-servfail* *ns-refused* *ns-noedns* *ns-spoof*))
    (note "~5a 127.0.0.1:<port>  mode ~(~a~)" (server-name s) (server-mode s)))
  (section "the zone (record-text of each record; big.demo.test has 100 A records, 2 shown)")
  (let ((all '()))
    (maphash (lambda (k v) (declare (ignore k)) (setf all (append all (copy-list v)))) *zone*)
    (setf all (sort all (lambda (a b)
                          (let ((ra (reverse (name-labels (record-name a))))
                                (rb (reverse (name-labels (record-name b)))))
                            (or (string< (format nil "~{~a~^.~}" ra) (format nil "~{~a~^.~}" rb))
                                (and (equal ra rb)
                                     (< (rr-type-code (record-type a))
                                        (rr-type-code (record-type b)))))))))
    (let ((big 0))
      (dolist (r all)
        (if (string= (record-name r) "big.demo.test")
            (when (< (incf big) 3) (note "~a" (record-text r)))
            (note "~a" (record-text r)))))))

;;; --- 2 ---------------------------------------------------------------------------

(defparameter *questions*
  '(("host.demo.test" :a) ("host.demo.test" :aaaa) ("demo.test" :mx) ("demo.test" :txt)
    ("_sip._tcp.demo.test" :srv) ("www.demo.test" :cname) ("www.demo.test" :a)
    ("10.2.0.192.in-addr.arpa" :ptr) ("demo.test" :ns) ("demo.test" :soa)))

(defun show-slots (r)
  (typecase r
    ((or a-record aaaa-record)
     (note "    record-address → ~a (~(~a~))" (addr (record-address r)) (type-of (record-address r))))
    (mx-record (note "    mx-preference ~d, mx-exchange ~s" (mx-preference r) (mx-exchange r)))
    (txt-record (progn (note "    txt-strings ~s" (txt-strings r)) (note "    txt-text ~s" (txt-text r))))
    (srv-record (note "    srv-priority ~d, srv-weight ~d, srv-port ~d, srv-target ~s"
                      (srv-priority r) (srv-weight r) (srv-port r) (srv-target r)))
    (soa-record (note "    soa-mname ~s, soa-rname ~s, soa-serial ~d, soa-minimum ~d"
                      (soa-mname r) (soa-rname r) (soa-serial r) (soa-minimum r)))
    (name-record (note "    record-target ~s (~(~a~))" (record-target r) (type-of r)))))

(defun demo-records ()
  (banner "2. Every record type through RESOLVE")
  (let ((*dns-resolver* (resolver-for (list *ns1*))))
    (dolist (q *questions*)
      (destructuring-bind (name type) q
        (multiple-value-bind (records response) (resolve name type)
          (section (format nil "(resolve ~s ~s) → ~d record~:p" name type (length records)))
          (dolist (r records)
            (note "~a" (record-text r))
            (show-slots r))
          (when (and (string= name "www.demo.test") (eq type :a))
            (note "the response's answer section (the CNAME chain the server sent):")
            (dolist (r (dns-message-answers response)) (note "    ~a" (record-text r)))
            (check "two CNAMEs followed: www → web → host, A records owned by host.demo.test"
                   (and (equal (texts records) '("192.0.2.10"))
                        (string= (record-name (first records)) "host.demo.test")))))))
    (section "types as text, code or keyword")
    (let ((a (texts (resolve "demo.test" "MX")))
          (b (texts (resolve "demo.test" 15)))
          (c (texts (resolve "demo.test" :mx))))
      (note "\"MX\" → ~s~%    15 → ~s" a b)
      (check "\"MX\", 15 and :MX give the same records" (and (equal a b) (equal b c))))
    (show-log "queries ns1 saw in this section:")
    (section "dnspython resolving through the same server, against RESOLVE")
    (let* ((qs (append *questions*
                       '(("big.demo.test" :a) ("gone.demo.test" :a) ("host.demo.test" :mx))))
           (lisp (mapcar (lambda (q)
                           (destructuring-bind (name type) q
                             (format nil "~a ~a: ~a" name (rr-type-text type)
                                     (handler-case (format nil "~{~a~^ | ~}" (texts (resolve name type)))
                                       (dns-name-error () "NXDOMAIN")
                                       (dns-no-answer () "NoAnswer")))))
                         qs))
           (py (apply #'dnspy "resolve" (princ-to-string (server-port *ns1*))
                      (mapcar (lambda (q) (format nil "~a:~a" (first q) (rr-type-text (second q))))
                              qs))))
      (take-log)
      (loop for l in lisp for p in (or py (make-list (length lisp)))
            do (if (equal l p)
                   (note "same  ~a" (shorten l))
                   (note "DIFF  lisp   ~a~%          python ~a" (shorten l) (shorten p))))
      (check (format nil "dnspython and RESOLVE agree on all ~d questions (rdata text, NXDOMAIN, NoAnswer)"
                     (length qs))
             (equal lisp py)))))

(defun shorten (s)
  (if (and s (> (length s) 110)) (format nil "~a ... (~d chars)" (subseq s 0 100) (length s)) s))

;;; --- 3 ---------------------------------------------------------------------------

(defun demo-addresses ()
  (banner "3. RESOLVE-ADDRESSES and REVERSE-LOOKUP")
  (let ((*dns-resolver* (resolver-for (list *ns1*))))
    (flet ((show (label thunk)
             (multiple-value-bind (r) (handler-case (funcall thunk) (dns-error (e) e))
               (note "~a → ~a" label
                     (if (typep r 'condition) (describe-condition r)
                         (format nil "~s" (mapcar (lambda (x) (if (stringp x) x (addr x))) r))))
               r)))
      (let ((both (show "(resolve-addresses \"host.demo.test\")"
                        (lambda () (resolve-addresses "host.demo.test")))))
        (check "A then AAAA, as ip-protocol addresses"
               (and (= 2 (length both)) (ip-protocol:ipv4-address-p (first both))
                    (ip-protocol:ipv6-address-p (second both)))))
      (show "(resolve-addresses \"host.demo.test\" :family :ipv4)"
            (lambda () (resolve-addresses "host.demo.test" :family :ipv4)))
      (show "(resolve-addresses \"host.demo.test\" :family :ipv6)"
            (lambda () (resolve-addresses "host.demo.test" :family :ipv6)))
      (show "(resolve-addresses \"www.demo.test\")  ; two CNAMEs"
            (lambda () (resolve-addresses "www.demo.test")))
      (check "v4-only name: the AAAA no-answer is skipped"
             (equal '("192.0.2.11")
                    (mapcar #'addr (show "(resolve-addresses \"v4only.demo.test\")"
                                         (lambda () (resolve-addresses "v4only.demo.test"))))))
      (check "v6-only name: the A no-answer is skipped"
             (equal '("2001:db8::11")
                    (mapcar #'addr (show "(resolve-addresses \"v6only.demo.test\")"
                                         (lambda () (resolve-addresses "v6only.demo.test"))))))
      (check "no address at all (the zone apex): DNS-NO-ANSWER"
             (typep (show "(resolve-addresses \"demo.test\")" (lambda () (resolve-addresses "demo.test")))
                    'dns-no-answer))
      (section "reverse lookups")
      (note "(reverse-name \"192.0.2.10\") → ~s" (reverse-name "192.0.2.10"))
      (note "(reverse-name \"2001:db8::10\") → ~s" (reverse-name "2001:db8::10"))
      (check "PTR for 192.0.2.10: both names, in order"
             (equal '("host.demo.test" "www-origin.demo.test")
                    (show "(reverse-lookup \"192.0.2.10\")" (lambda () (reverse-lookup "192.0.2.10")))))
      (check "PTR for 2001:db8::10 (ip6.arpa nibbles)"
             (equal '("host.demo.test")
                    (show "(reverse-lookup \"2001:db8::10\")" (lambda () (reverse-lookup "2001:db8::10")))))
      (check "no PTR: DNS-NAME-ERROR"
             (typep (show "(reverse-lookup \"192.0.2.99\")" (lambda () (reverse-lookup "192.0.2.99")))
                    'dns-name-error))
      (take-log))))

;;; --- 4 ---------------------------------------------------------------------------

(defun our-restarts ()
  (remove-if-not (lambda (n) (member n '(use-value retry)))
                 (mapcar #'restart-name (compute-restarts))))

(defun demo-conditions ()
  (banner "4. NXDOMAIN and no-answer, with USE-VALUE and RETRY")
  (let ((*dns-resolver* (resolver-for (list *ns1*))))
    (section "plain signals")
    (multiple-value-bind (text) (outcome "missing.demo.test" :a)
      (note "(resolve \"missing.demo.test\" :a) → ~a" text))
    (handler-case (resolve "missing.demo.test" :a)
      (dns-name-error (c)
        (note "dns-error-name ~s, dns-error-rr-type ~s, dns-response-error-rcode ~s"
              (dns-error-name c) (dns-error-rr-type c) (dns-response-error-rcode c))
        (note "the NXDOMAIN response's authority section: ~a"
              (record-text (first (dns-message-authority (dns-response-error-response c)))))
        (check "NXDOMAIN is a DNS-NAME-ERROR, a DNS-RESPONSE-ERROR, a DNS-ERROR"
               (and (typep c 'dns-response-error) (typep c 'dns-error)))))
    (multiple-value-bind (text) (outcome "host.demo.test" :mx)
      (note "(resolve \"host.demo.test\" :mx) → ~a" text))
    (multiple-value-bind (text) (outcome "dangling.demo.test" :a)
      (note "(resolve \"dangling.demo.test\" :a) → ~a  ; CNAME to a missing name" text))

    (section "USE-VALUE on DNS-NAME-ERROR: an empty list instead")
    (let ((seen nil))
      (let ((r (handler-bind ((dns-name-error
                                (lambda (c)
                                  (setf seen (our-restarts))
                                  (note "handler: ~a; restarts ~(~{~a~^ ~}~); (use-value '())"
                                        (describe-condition c) (mapcar #'symbol-name seen))
                                  (use-value '()))))
                 (resolve "missing.demo.test" :a))))
        (note "→ ~s" r)
        (check "RESOLVE offers USE-VALUE and RETRY; USE-VALUE returns NIL"
               (and (null r) (equal seen '(use-value retry))))))

    (section "USE-VALUE on DNS-NO-ANSWER: RFC 5321's implicit MX (the host itself)")
    (let ((r (handler-bind ((dns-no-answer
                              (lambda (c)
                                (note "handler: ~a → use the host as its own MX" (describe-condition c))
                                (use-value (list (make-record :mx (dns-error-name c) :preference 0
                                                                                     :exchange (dns-error-name c)))))))
               (resolve "host.demo.test" :mx))))
      (note "→ ~{~a~}" (mapcar #'record-text r))
      (check "the handler's MX record comes back"
             (equal '("0 host.demo.test.") (texts r))))

    (section "RETRY on DNS-NAME-ERROR: the handler adds the name to the zone, then retries")
    (let ((tries 0))
      (let ((r (handler-bind ((dns-name-error
                                (lambda (c)
                                  (incf tries)
                                  (note "handler (try ~d): ~a" tries (describe-condition c))
                                  (note "  add new.demo.test A 192.0.2.99 to the zone, (invoke-restart 'retry)")
                                  (add-records (make-record :a "new.demo.test" :ttl 60
                                                                                :address "192.0.2.99"))
                                  (invoke-restart 'retry))))
                 (resolve "new.demo.test" :a))))
        (note "→ ~s" (texts r))
        (show-log)
        (check "one NXDOMAIN, one retry, then the new record"
               (and (= tries 1) (equal '("192.0.2.99") (texts r))))))

    (section "bad input: DNS-SYNTAX-ERROR before any query")
    (dolist (args '(("a..demo.test" :a) ("host.demo.test" "BOGUS")
                    ("x123456789012345678901234567890123456789012345678901234567890123456.demo.test" :a)))
      (let ((r (handler-case (apply #'resolve args) (dns-error (e) e))))
        (note "(resolve ~{~s~^ ~}) → ~a" args (if (typep r 'condition) (describe-condition r) r))
        (check "  signals DNS-SYNTAX-ERROR" (typep r 'dns-syntax-error))))
    (check "no query was sent for the bad input" (null (take-log)))))

;;; --- 5 ---------------------------------------------------------------------------

(defun demo-truncation ()
  (banner "5. Truncated UDP answers fall back to TCP")
  (note "big.demo.test has 100 A records: 1,642 octets on the wire. The server sets TC")
  (note "when the answer is longer than the query's EDNS payload size (512 without EDNS).")
  (flet ((run (label resolver &optional query)
           (section label)
           (let ((r (if query
                        (answer-records (query query :resolver resolver) "big.demo.test" :a)
                        (resolve "big.demo.test" :a :resolver resolver))))
             (note "→ ~d records, ~a ... ~a" (length r) (rdata-text (first r)) (rdata-text (car (last r))))
             (values r (show-log)))))
    (multiple-value-bind (r log) (run "default resolver (EDNS, udp-size 1232)" (resolver-for (list *ns1*)))
      (check "UDP answer truncated, the same query over TCP, all 100 records"
             (and (= 100 (length r)) (= 2 (length log))
                  (search " UDP " (first log)) (search "TC set" (first log))
                  (search " TCP " (second log)))))
    (multiple-value-bind (r log) (run "(make-stub-resolver ... :udp-size 4096)" (resolver-for (list *ns1*) :udp-size 4096))
      (known-bug "dns-backend-stub#3" "resolve advertises 4096 and the answer fits in UDP"
                 (and (= 100 (length r)) (= 1 (length log)) (search " UDP " (first log)))))
    (multiple-value-bind (r log) (run "(make-stub-resolver ... :edns nil)" (resolver-for (list *ns1*) :edns nil))
      (known-bug "dns-backend-stub#3" "resolve sends no OPT record (512-octet limit)"
                 (and (= 100 (length r)) (= 2 (length log)) (search "> 512" (first log)))))
    (multiple-value-bind (r log) (run "(query (make-query \"big.demo.test\" :a :udp-size 4096)): the query's own EDNS is sent as is"
                                      (resolver-for (list *ns1*))
                                      (make-query "big.demo.test" :a :udp-size 4096))
      (check "QUERY with a 4096 payload: one UDP answer" (and (= 100 (length r)) (= 1 (length log)) (search " UDP " (first log)))))
    (multiple-value-bind (r log) (run "(query (make-query \"big.demo.test\" :a :edns nil))"
                                      (resolver-for (list *ns1*) :edns nil)
                                      (make-query "big.demo.test" :a :edns nil))
      (check "QUERY without EDNS on an :edns nil resolver: truncated at 512, then TCP"
             (and (= 100 (length r)) (= 2 (length log)) (search "> 512" (first log)))))
    (multiple-value-bind (r log) (run ":use-tcp t (resolv.conf use-vc)" (resolver-for (list *ns1*) :use-tcp t))
      (check "use-vc: TCP only" (and (= 100 (length r)) (= 1 (length log)) (search " TCP " (first log)))))))

;;; --- 6 ---------------------------------------------------------------------------

(defun demo-timeouts ()
  (banner "6. A server that drops queries: timeout, attempts, lifetime, failover")
  (section "drop alone, :timeout 0.3 :attempts 2")
  (multiple-value-bind (text secs r) (outcome "host.demo.test" :a
                                              :resolver (resolver-for (list *ns-drop*) :timeout 0.3 :attempts 2))
    (note "→ ~a  (~,1f s)" text secs)
    (let ((log (show-log)))
      (check "DNS-TIMEOUT after two tries of 0.3 s"
             (and (typep r 'dns-timeout) (= 2 (length log)) (< 0.5 secs 1.5)))))
  (section "drop alone, :timeout 5 :attempts 3 :lifetime 0.5")
  (multiple-value-bind (text secs r)
      (outcome "host.demo.test" :a :resolver (resolver-for (list *ns-drop*) :timeout 5 :attempts 3 :lifetime 0.5))
    (note "→ ~a  (~,1f s)" text secs)
    (show-log)
    (check "the lifetime bounds the whole query" (and (typep r 'dns-timeout) (< 0.4 secs 1.2))))
  (section "(drop ns1), :timeout 0.3: drop times out, ns1 answers")
  (multiple-value-bind (text secs r)
      (outcome "host.demo.test" :a :resolver (resolver-for (list *ns-drop* *ns1*) :timeout 0.3))
    (note "→ ~a  (~,1f s)" text secs)
    (let ((log (show-log)))
      (check "one try at drop, then ns1's answer"
             (and (listp r) (= 2 (length log)) (search "dropped" (first log))
                  (search "ns1" (second log)) (< 0.25 secs 1)))))
  (section "RETRY on DNS-TIMEOUT: the handler brings the server back")
  (let ((tries 0))
    (let ((r (handler-bind ((dns-timeout
                              (lambda (c)
                                (incf tries)
                                (note "handler: ~a" (describe-condition c))
                                (note "  set drop's mode to :normal, (invoke-restart 'retry)")
                                (setf (server-mode *ns-drop*) :normal)
                                (invoke-restart 'retry))))
               (resolve "host.demo.test" :a :resolver (resolver-for (list *ns-drop*) :timeout 0.3 :attempts 1)))))
      (setf (server-mode *ns-drop*) :drop)
      (note "→ ~s" (texts r))
      (show-log)
      (check "timeout, retry, answer" (and (= tries 1) (equal '("192.0.2.10") (texts r))))))
  (section "USE-VALUE on DNS-TIMEOUT: a last-known record")
  (let ((r (handler-bind ((dns-timeout
                            (lambda (c)
                              (note "handler: ~a → (use-value <cached A 192.0.2.10>)" (describe-condition c))
                              (use-value (list (make-record :a "host.demo.test" :ttl 0 :address "192.0.2.10"))))))
             (resolve "host.demo.test" :a :resolver (resolver-for (list *ns-drop*) :timeout 0.2 :attempts 1)))))
    (take-log)
    (check "the cached record comes back" (equal '("192.0.2.10") (texts r))))
  (section "a closed port (nothing listening) before ns1")
  (let ((dead (cons "127.0.0.1" (dead-port))))
    (multiple-value-bind (text secs) (outcome "host.demo.test" :a :resolver (resolver-for (list dead *ns1*) :timeout 2))
      (note "→ ~a  (~,2f s)" text secs)
      (show-log)
      (check "ICMP port unreachable moves on at once (well under the 2 s timeout)"
             (and (string= text "192.0.2.10") (< secs 1))))
    (section "only closed ports, :attempts 1")
    (let ((r (handler-case (resolve "host.demo.test" :a
                                    :resolver (resolver-for (list dead (cons "127.0.0.1" (dead-port)))
                                                            :timeout 1 :attempts 1))
               (dns-error (e) e))))
      (note "→ ~a" (describe-condition r))
      (when (typep r 'dns-no-nameservers)
        (dolist (e (dns-no-nameservers-errors r))
          (note "  dns-no-nameservers-errors: 127.0.0.1:<port> → ~a" (type-of (cdr e)))))
      (check "DNS-NO-NAMESERVERS with each server's error"
             (and (typep r 'dns-no-nameservers) (= 2 (length (dns-no-nameservers-errors r))))))))

;;; --- 7 ---------------------------------------------------------------------------

(defun demo-servfail ()
  (banner "7. SERVFAIL and REFUSED move on to the next server")
  (section "(servfail refused ns1), :attempts 2")
  (multiple-value-bind (text) (outcome "host.demo.test" :a
                                       :resolver (resolver-for (list *ns-servfail* *ns-refused* *ns1*)))
    (note "→ ~a" text)
    (let ((log (show-log)))
      (check "servfail, refused, then ns1's answer" (and (string= text "192.0.2.10") (= 3 (length log))))))
  (section "(servfail) alone, :attempts 3")
  (multiple-value-bind (text secs r)
      (outcome "host.demo.test" :a :resolver (resolver-for (list *ns-servfail*) :attempts 3))
    (declare (ignore secs))
    (note "→ ~a" text)
    (when (typep r 'dns-response-error)
      (note "dns-response-error-rcode ~s; the response is kept: ~a"
            (dns-response-error-rcode r) (and (dns-response-error-response r) "yes")))
    (let ((log (show-log)))
      (check "DNS-SERVER-FAILURE; a server that said SERVFAIL is not asked again (1 query, not 3)"
             (and (typep r 'dns-server-failure) (= 1 (length log))))))
  (section "(refused) alone")
  (multiple-value-bind (text secs r) (outcome "host.demo.test" :a :resolver (resolver-for (list *ns-refused*)))
    (declare (ignore secs))
    (note "→ ~a" text)
    (take-log)
    (check "DNS-REFUSED" (typep r 'dns-refused))))

;;; --- 8 ---------------------------------------------------------------------------

(defun demo-edns ()
  (banner "8. A server that does not understand EDNS")
  (note "noedns answers FORMERR without an OPT record to any query that has one.")
  (section "default resolver (EDNS on)")
  (multiple-value-bind (text) (outcome "host.demo.test" :a :resolver (resolver-for (list *ns-noedns*)))
    (note "→ ~a" text)
    (let ((log (show-log)))
      (check "FORMERR to the EDNS query, then the same query without EDNS is answered"
             (and (string= text "192.0.2.10") (= 2 (length log))
                  (search "+edns" (first log)) (not (search "+edns" (second log)))))))
  (section ":edns nil")
  (multiple-value-bind (text) (outcome "host.demo.test" :a :resolver (resolver-for (list *ns-noedns*) :edns nil))
    (note "→ ~a" text)
    (known-bug "dns-backend-stub#3" "an :edns nil resolver sends one plain query" (= 1 (length (show-log))))))

;;; --- 9 ---------------------------------------------------------------------------

(defun demo-search ()
  (banner "9. The search list and ndots")
  (let* ((search '("lan.demo.test" "demo.test"))
         (r1 (resolver-for (list *ns1*) :search search))
         (r3 (resolver-for (list *ns1*) :search search :ndots 3)))
    (note "search ~s; printer.lan.demo.test and nas.lan.demo.test exist" search)
    (section "resolver-candidate-names")
    (dolist (case (list (list r1 1 "printer") (list r1 1 "host") (list r1 1 "mail.demo.test")
                        (list r3 3 "mail.demo.test") (list r1 1 "host.demo.test.")))
      (destructuring-bind (r n name) case
        (note "ndots ~d  ~18s → ~s" n name (resolver-candidate-names r name))))
    (flet ((run (label resolver name &rest keys)
             (section label)
             (multiple-value-bind (text) (apply #'outcome name :a :resolver resolver keys)
               (note "→ ~a" text)
               (values text (show-log)))))
      (multiple-value-bind (text log) (run "(resolve \"printer\" :a), ndots 1" r1 "printer")
        (check "0 dots < ndots: the first search domain matches, one query"
               (and (string= text "10.0.0.7") (= 1 (length log)))))
      (multiple-value-bind (text log) (run "(resolve \"host\" :a), ndots 1" r1 "host")
        (check "host.lan.demo.test NXDOMAIN, then host.demo.test"
               (and (string= text "192.0.2.10") (= 2 (length log)))))
      (multiple-value-bind (text log) (run "(resolve \"mail.demo.test\" :a), ndots 1" r1 "mail.demo.test")
        (check "2 dots >= ndots 1: tried as is first, one query"
               (and (string= text "192.0.2.25") (= 1 (length log)))))
      (multiple-value-bind (text log) (run "(resolve \"mail.demo.test\" :a), ndots 3" r3 "mail.demo.test")
        (check "2 dots < ndots 3: both search domains first, then as is"
               (and (string= text "192.0.2.25") (= 3 (length log)))))
      (multiple-value-bind (text log) (run "(resolve \"printer\" :a :search nil)" r1 "printer" :search nil)
        (check ":search nil: the bare name only, NXDOMAIN"
               (and (search "DNS-NAME-ERROR" text) (= 1 (length log)))))
      (multiple-value-bind (text log) (run "(resolve \"nothing\" :a), ndots 1" r1 "nothing")
        (check "every candidate NXDOMAIN: DNS-NAME-ERROR names what was asked"
               (and (search "No such domain: nothing" text) (= 3 (length log)))))))
  (section "resolv.conf text")
  (let* ((text (format nil "# demo~%nameserver 127.0.0.1~%nameserver fe80::1%en0~%nameserver ::1~%~
                            search lan.demo.test demo.test.~%options ndots:2 timeout:1 attempts:3 rotate~%"))
         (c (stub:parse-resolv-conf text)))
    (dolist (l (lines text)) (note "| ~a" l))
    (note "→ nameservers ~s~%    search ~s, ndots ~d, timeout ~d, attempts ~d, rotate ~s"
          (stub:resolver-config-nameservers c) (stub:resolver-config-search c)
          (stub:resolver-config-ndots c) (stub:resolver-config-timeout c)
          (stub:resolver-config-attempts c) (stub:resolver-config-rotate c))
    (check "link-local server with a zone index skipped, final dot trimmed"
           (and (equal (stub:resolver-config-nameservers c) '(("127.0.0.1" . 53) ("::1" . 53)))
                (equal (stub:resolver-config-search c) '("lan.demo.test" "demo.test"))))
    (section "make-stub-resolver over that file (stub:*resolv-conf-path* bound to it)")
    (let ((path (uiop:with-temporary-file (:stream s :pathname p :keep t :type "conf")
                  (write-string text s) p)))
      (unwind-protect
           (let* ((stub:*resolv-conf-path* path)
                  (r (stub:make-stub-resolver :nameservers (list (server-address *ns1*))
                                              :search nil :rotate nil))
                  (cfg (stub:stub-resolver-config r))
                  (names (resolver-candidate-names r "printer")))
             (note "(make-stub-resolver :nameservers (ns1) :search nil :rotate nil)")
             (note "→ search ~s, ndots ~d, rotate ~s" (stub:resolver-config-search cfg)
                   (stub:resolver-config-ndots cfg) (stub:resolver-config-rotate cfg))
             (note "  (resolver-candidate-names r \"printer\") → ~s" names)
             (check "nameservers from the argument, the rest from the file"
                    (and (equal (stub:resolver-config-nameservers cfg) (list (server-address *ns1*)))
                         (= 2 (stub:resolver-config-ndots cfg))))
             (known-bug "dns-backend-stub#4" ":search nil and :rotate nil clear the file's settings"
                        (and (equal names '("printer")) (null (stub:resolver-config-rotate cfg)))))
        (delete-file path)))))

;;; --- 10 --------------------------------------------------------------------------

(defun demo-spoof ()
  (banner "10. Spoofed and garbage replies are ignored")
  (note "spoof answers each query three times: a forged answer with the wrong id,")
  (note "9 octets of garbage, then the real answer.")
  (multiple-value-bind (text secs r) (outcome "host.demo.test" :a :resolver (resolver-for (list *ns-spoof*)))
    (declare (ignore r))
    (note "(resolve \"host.demo.test\" :a) → ~a  (~,2f s)" text secs)
    (show-log)
    (check "the forged 203.0.113.66 and the garbage are dropped; the real answer is used"
           (string= text "192.0.2.10")))
  (section "with only the forged reply (no real one), the query times out")
  (setf (server-mode *ns-spoof*) :spoof-only)
  (unwind-protect
       (multiple-value-bind (text secs) (outcome "host.demo.test" :a
                                                 :resolver (resolver-for (list *ns-spoof*) :timeout 0.3 :attempts 1))
         (note "→ ~a  (~,1f s)" text secs)
         (show-log)
         (check "a wrong-id reply is never taken" (search "DNS-TIMEOUT" text)))
    (setf (server-mode *ns-spoof*) :spoof)))

;;; --- 11 --------------------------------------------------------------------------

(defun demo-rotate ()
  (banner "11. rotate: spread queries over the servers")
  (dolist (rotate '(nil t))
    (let ((r (resolver-for (list *ns1* *ns2*) :rotate rotate)))
      (dotimes (i 20) (resolve "host.demo.test" :a :resolver r))
      (let* ((log (take-log))
             (n1 (count-if (lambda (l) (string= "ns1" l :end2 3)) log))
             (n2 (count-if (lambda (l) (string= "ns2" l :end2 3)) log)))
        (note ":rotate ~s, 20 queries → ns1 ~d, ns2 ~d" rotate n1 n2)
        (check (if rotate "rotate: both servers get queries" "no rotate: always the first server")
               (if rotate (and (plusp n1) (plusp n2)) (= n1 20)))))))

;;; --- 12 --------------------------------------------------------------------------

(defun show-hex (label octets)
  (note "~a (~d octets):" label (length octets))
  (dolist (l (hex-lines octets)) (note "  ~a" l)))

(defun compare-text (label lisp python)
  (when (plusp (length label)) (note "~a" label))
  (let ((ll (lines lisp)))
    (loop for a in ll for i from 0
          for b = (nth i python)
          do (note "  ~:[!=~;  ~] ~50a ~a" (equal a b) a (if (equal a b) "" b)))
    (check (format nil "message-text and dnspython's to_text() match, line for line (~d lines)" (length ll))
           (equal ll python))))

(defun demo-wire ()
  (banner "12. Wire octets, decoded by dns-protocol and by dnspython")
  (let* ((query (make-query "demo.test" :mx :id 4660))
         (wire (encode-message query))
         (response (stub:query-server query "127.0.0.1" (server-port *ns1*) :timeout 2))
         (rwire (server-last-reply *ns1*)))
    (take-log)
    (section "(make-query \"demo.test\" :mx :id 4660) → encode-message")
    (show-hex "query" wire)
    (section "stub:query-server → the reply as the server sent it")
    (show-hex "response" rwire)
    (check "decode-message of the octets, encoded again, gives the same octets"
           (equalp (encode-message (decode-message rwire)) rwire))
    (check "the reply query-server returned is the decoded reply"
           (string= (message-text response) (message-text (decode-message rwire))))
    (let ((py (dnspy "decode" (hex-string wire) (hex-string rwire))))
      (let* ((sep (position "---" py :test #'string=))
             (py-q (subseq py 0 sep))
             (py-r (subseq py (1+ sep) (position "---" py :test #'string= :start (1+ sep)))))
        (section "query: message-text (left) against dns.message.from_wire(...).to_text() (when different)")
        (compare-text "" (message-text query) py-q)
        (section "response")
        (compare-text "" (message-text response) py-r))))
  (section "the other way: dnspython builds a query, dns-protocol decodes it")
  (let* ((py (dnspy "make" "48879" "_sip._tcp.demo.test" "SRV"))
         (octets (parse-hex (first py)))
         (m (decode-message octets)))
    (show-hex "dns.message.make_query('_sip._tcp.demo.test', 'SRV')" octets)
    (compare-text "decode-message → message-text against dnspython's to_text():" (message-text m) (rest py))
    (check "encode-message gives dnspython's octets back" (equalp (encode-message m) octets)))
  (section "untrusted input: DNS-FORMAT-ERROR")
  (let ((rwire (server-last-reply *ns1*)))
    (dolist (case (list (list "the response cut to 40 octets" (subseq rwire 0 40))
                        (list "a header claiming 1000 answers" (let ((c (copy-seq rwire)))
                                                                 (setf (aref c 6) 3 (aref c 7) 232) c))
                        (list "a compression pointer to itself"
                              (concatenate '(vector (unsigned-byte 8))
                                           #(0 1 0 0 0 1 0 0 0 0 0 0) #(192 12) #(0 1 0 1)))
                        (list "one octet of junk after the last record"
                              (concatenate '(vector (unsigned-byte 8)) rwire #(0)))))
      (destructuring-bind (label octets) case
        (let ((r (handler-case (decode-message octets) (dns-format-error (e) e))))
          (note "~a → ~a" label (if (typep r 'condition) (describe-condition r) "decoded!"))
          (check "  DNS-FORMAT-ERROR with an offset"
                 (and (typep r 'dns-format-error) (integerp (dns-format-error-offset r)))))))))

;;; --- run -------------------------------------------------------------------------

(defun version-of (name)
  (or (ignore-errors (asdf:component-version (asdf:find-system name))) "?"))

(defun run-demos ()
  (let ((*checks* 0) (*failures* '()) (*known-bugs* '()) (*print-right-margin* 1000)
        (*dns-resolver* nil)
        (servers '()))
    (format t "~&dns-protocol ~a, dns-backend-stub ~a, dns-backend-dot ~a, io-socket ~a on ~a ~a~%"
            (version-of "dns-protocol") (version-of "dns-backend-stub") (version-of "dns-backend-dot")
            (version-of "io-socket") (lisp-implementation-type) (lisp-implementation-version))
    (let ((v (dnspy "version"))) (format t "~a through uv run --with dnspython~%" (first v)))
    (load-zone)
    (unwind-protect
         (progn
           (flet ((start (name mode) (let ((s (start-server name mode))) (push s servers) s)))
             (setf *ns1* (start "ns1" :normal) *ns2* (start "ns2" :normal)
                   *ns-drop* (start "drop" :drop) *ns-servfail* (start "servfail" :servfail)
                   *ns-refused* (start "refused" :refused) *ns-noedns* (start "noedns" :no-edns)
                   *ns-spoof* (start "spoof" :spoof)))
           (dolist (demo '(demo-zone demo-records demo-addresses demo-conditions demo-truncation
                           demo-timeouts demo-servfail demo-edns demo-search demo-spoof demo-rotate
                           demo-wire demo-record-types demo-privacy demo-cache demo-svcb demo-stale demo-ddr demo-ddr-dot demo-lifetime demo-record-text demo-string-rest))
             (take-log)
             (handler-case (funcall demo)
               (error (e)
                 (check (format nil "~a ran to the end" demo) nil)
                 (note "!! ~a stopped: ~a" demo (describe-condition e))))))
      (mapc #'stop-server servers))
    (banner "23. Live queries")
    (note "dns-backend-stub's live test (tests/live-test.lisp) resolves example.com,")
    (note "gmail.com MX, an XMPP SRV and 8.8.8.8's PTR through /etc/resolv.conf. It runs")
    (note "only with DNS_LIVE_TESTS=1 (cl-repo test with that variable set); this demo")
    (note "stays on 127.0.0.1 and does not run it.")
    (format t "~&~%~78,,,'=a~%~d checks, ~d failed~{~%  FAILED: ~a~}~%known bugs shown: ~:[none~;~:*~{~a~^, ~}~]~%"
            "" *checks* (length *failures*) (reverse *failures*) (reverse *known-bugs*))
    (finish-output)
    (null *failures*)))
