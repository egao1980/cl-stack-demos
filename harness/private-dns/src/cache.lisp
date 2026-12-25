(in-package #:harness-demos-private-dns)

;;; --- 14: the answer cache on each backend, exchange restarts (dns-protocol 0.9.0) ---
;;; cl-stack-demos#410: :cache t on make-stub-resolver, make-doh-resolver and
;;; make-dot-resolver; RETRY-EXCHANGE and USE-VALUE on DNS-EXCHANGE-FAILED;
;;; RESPONSE-MATCHES-QUERY-P, RCODE-TEXT, OPCODE-TEXT.

(defun twice-through (label r)
  "Resolve nas.corp.test twice through R (made with :cache t); check one query on the wire."
  (section (format nil "~a with :cache t: the same question twice" label))
  (take-log)
  (show-resolve "nas.corp.test" :a r "10.0.0.8")
  (show-resolve "nas.corp.test" :a r "10.0.0.8")
  (let* ((c (resolver-cache r))
         (hits (dns-cache-hits c))
         (misses (dns-cache-misses c))
         (log (show-log)))
    (note "(dns-cache-hits c) → ~d, (dns-cache-misses c) → ~d, (dns-cache-size c) → ~d"
          hits misses (dns-cache-size c))
    (check (format nil "~a: one query on the wire, the second answer from the cache (hits 1)" label)
           (and (= 1 (length log)) (= 1 hits) (= 1 misses)))))

(defun canned-answer (name address &key (id 0))
  "A DNS-MESSAGE answering NAME A with ADDRESS, for USE-VALUE."
  (make-dns-message :id id :qr t :rd t :ra t
                    :questions (list (make-dns-question name :a))
                    :answers (list (make-record :a name :ttl 30 :address address))))

(defun demo-cache ()
  (banner "14. The answer cache on each backend; exchange restarts (dns-protocol 0.9.0)")
  (note "Every dns-resolver has an answer cache slot (dns-protocol 0.7.0); the backends take")
  (note ":cache t (a fresh dns-cache) or a dns-cache to share.")
  (let ((stub (stub:make-stub-resolver
               :config (stub:make-resolver-config :nameservers (list (cons "127.0.0.1" (udp-port *plain*)))
                                                  :timeout 1 :attempts 1)
               :cache t)))
    (twice-through "stub (plain UDP)" stub))
  (with-doh (r (list (bootstrap (doh-url *doh*))) :cache t)
    (twice-through "DoH" r))
  (with-dot (r (list (dot-spec *dot*)) :cache t)
    (twice-through "DoT" r))
  (section "one dns-cache shared by a DoH and a DoT resolver")
  (let ((shared (make-dns-cache)))
    (with-doh (d (list (bootstrap (doh-url *doh*))) :cache shared)
      (with-dot (o (list (dot-spec *dot*)) :cache shared)
        (show-resolve "intranet.corp.test" :a d "10.0.0.10")
        (show-resolve "intranet.corp.test" :a o "10.0.0.10")
        (let ((log (show-log)))
          (check "DoH asked once, DoT answered from the shared cache"
                 (and (equal '("doh") (mapcar (lambda (e) (getf e :server)) log))
                      (= 1 (dns-cache-hits shared))))))))
  (section "retry-exchange: the handler asks the silent DoT server again, then moves on")
  (note "Servers (dot-mute dot), :timeout 0.5, :lifetime 4. Each failed exchange is a")
  (note "dns-exchange-failed notice with attempt, time left and three restarts.")
  (let ((retries 0) (restarts '()))
    (with-dot (r (list (dot-spec *dot-silent*) (dot-spec *dot*)) :timeout 0.5 :attempts 1 :lifetime 4)
      (handler-bind ((dns-exchange-failed
                       (lambda (n)
                         (setf restarts (remove-duplicates
                                         (mapcar #'restart-name
                                                 (remove-if-not #'restart-name (compute-restarts n)))))
                         (note "notice: ~a, attempt ~d, ~:[more~;less~] than 3 s left"
                               (describe-condition (dns-exchange-failed-error n))
                               (dns-exchange-failed-attempt n) (< (dns-exchange-failed-time-left n) 3))
                         (cond ((< retries 2)
                                (incf retries)
                                (note "handler → (invoke-restart 'retry-exchange)")
                                (invoke-restart 'retry-exchange))
                               (t (note "handler → (invoke-restart 'try-next-server)")
                                  (invoke-restart 'try-next-server))))))
        (show-resolve "nas.corp.test" :a r "10.0.0.8")))
    (note "restarts offered: ~{~(~a~)~^ ~}" restarts)
    (let ((log (show-log)))
      (check "dot-mute asked three times (two retry-exchange), then dot answered"
             (equal '("dot-mute" "dot-mute" "dot-mute" "dot") (mapcar (lambda (e) (getf e :server)) log)))
      (check "retry-exchange, try-next-server and use-value offered"
             (subsetp '(retry-exchange try-next-server use-value) restarts))))
  (section "use-value on the notice: the handler gives this server's response itself")
  (with-dot (r (list (dot-spec *dot-silent*)) :timeout 0.5 :attempts 1)
    (handler-bind ((dns-exchange-failed
                     (lambda (n)
                       (note "handler: ~a → (use-value <a DNS-MESSAGE with 10.0.0.99>)"
                             (type-of (dns-exchange-failed-error n)))
                       (use-value (canned-answer "nas.corp.test" "10.0.0.99") n))))
      (show-resolve "nas.corp.test" :a r "10.0.0.99")))
  (show-log)
  (section "response-matches-query-p, rcode-text, opcode-text")
  (let* ((query (make-query "nas.corp.test" :a :id 4660))
         (good (canned-answer "NAS.corp.test" "10.0.0.8" :id 4660))
         (wrong-id (canned-answer "nas.corp.test" "10.0.0.8" :id 4661))
         (other (canned-answer "www.corp.test" "10.0.0.8" :id 4660)))
    (note "same id and question (name case aside) → ~a" (response-matches-query-p query good))
    (note "another id → ~a; with :check-id nil → ~a" (response-matches-query-p query wrong-id)
          (response-matches-query-p query wrong-id :check-id nil))
    (note "another question → ~a" (response-matches-query-p query other))
    (check "only the matching response matches"
           (and (response-matches-query-p query good)
                (not (response-matches-query-p query wrong-id))
                (response-matches-query-p query wrong-id :check-id nil)
                (not (response-matches-query-p query other))))
    (note "(rcode-text :servfail) → ~s, (rcode-text 23) → ~s, (opcode-text 0) → ~s, (opcode-text 5) → ~s"
          (rcode-text :servfail) (rcode-text 23) (opcode-text 0) (opcode-text 5))
    (check "rcode-text / opcode-text" (and (equal "SERVFAIL" (rcode-text :servfail))
                                           (equal "QUERY" (opcode-text 0))))))
