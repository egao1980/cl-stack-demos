(in-package #:harness-demos-dns)

;;;; A small authoritative server for the fake zone demo.test, built on
;;;; dns-protocol's own codec and io-socket: UDP and TCP on one port of
;;;; 127.0.0.1. Each server has a MODE that says how it (mis)behaves, and every
;;;; query it sees goes into *QUERY-LOG*.

;;; --- the zone ---------------------------------------------------------------------

(defvar *zone* (make-hash-table :test 'equal) "(name . type) → records, in order.")
(defvar *names* (make-hash-table :test 'equal) "Owner names that exist.")

(defun add-records (&rest records)
  (dolist (r records)
    (let ((name (string-downcase (record-name r))))
      (setf (gethash name *names*) t)
      (setf (gethash (cons name (record-type r)) *zone*)
            (append (gethash (cons name (record-type r)) *zone*) (list r))))))

(defparameter *soa*
  (make-record :soa "demo.test" :ttl 3600 :mname "ns1.demo.test" :rname "hostmaster.demo.test"
                                :serial 2026120701 :refresh 7200 :retry 900 :expire 1209600
                                :minimum 300))

(defun load-zone ()
  (clrhash *zone*) (clrhash *names*)
  (add-records
   *soa*
   (make-record :ns "demo.test" :ttl 3600 :target "ns1.demo.test")
   (make-record :ns "demo.test" :ttl 3600 :target "ns2.demo.test")
   (make-record :mx "demo.test" :ttl 300 :preference 10 :exchange "mail.demo.test")
   (make-record :mx "demo.test" :ttl 300 :preference 20 :exchange "backup-mail.demo.test")
   (make-record :txt "demo.test" :ttl 300 :data '("v=spf1 mx -all"))
   (make-record :txt "demo.test" :ttl 300 :data '("two strings" "in one record"))
   (make-record :txt "demo.test" :ttl 300 :data '("say \"hi\"; back\\slash"))
   (make-record :a "ns1.demo.test" :ttl 3600 :address "192.0.2.53")
   (make-record :a "ns2.demo.test" :ttl 3600 :address "198.51.100.53")
   (make-record :a "mail.demo.test" :ttl 300 :address "192.0.2.25")
   (make-record :a "backup-mail.demo.test" :ttl 300 :address "198.51.100.25")
   (make-record :a "host.demo.test" :ttl 60 :address "192.0.2.10")
   (make-record :aaaa "host.demo.test" :ttl 60 :address "2001:db8::10")
   (make-record :a "v4only.demo.test" :ttl 60 :address "192.0.2.11")
   (make-record :aaaa "v6only.demo.test" :ttl 60 :address "2001:db8::11")
   (make-record :cname "www.demo.test" :ttl 120 :target "web.demo.test")
   (make-record :cname "web.demo.test" :ttl 120 :target "host.demo.test")
   (make-record :cname "dangling.demo.test" :ttl 120 :target "gone.demo.test")
   (make-record :srv "_sip._tcp.demo.test" :ttl 300 :priority 10 :weight 60 :port 5060
                                           :target "sip1.demo.test")
   (make-record :srv "_sip._tcp.demo.test" :ttl 300 :priority 10 :weight 40 :port 5060
                                           :target "sip2.demo.test")
   (make-record :srv "_sip._tcp.demo.test" :ttl 300 :priority 20 :weight 0 :port 5080
                                           :target "backup-mail.demo.test")
   (make-record :ptr "10.2.0.192.in-addr.arpa" :ttl 300 :target "host.demo.test")
   (make-record :ptr "10.2.0.192.in-addr.arpa" :ttl 300 :target "www-origin.demo.test")
   (make-record :ptr (reverse-name "2001:db8::10") :ttl 300 :target "host.demo.test")
   (make-record :a "printer.lan.demo.test" :ttl 60 :address "10.0.0.7")
   (make-record :a "nas.lan.demo.test" :ttl 60 :address "10.0.0.8"))
  (add-records*
   (loop for i from 1 to 100
         collect (make-record :a "big.demo.test" :ttl 5 :address (format nil "10.9.0.~d" i)))))

(defun add-records* (records) (apply #'add-records records))

(defun zone-lookup (qname qtype)
  "Authoritative answer for QNAME / QTYPE: CNAMEs in the zone are followed.
→ (values rcode answers)."
  (let ((name (string-downcase qname)) (answers '()))
    (loop repeat 8
          do (let ((hit (gethash (cons name qtype) *zone*)))
               (when hit
                 (return-from zone-lookup (values :noerror (append answers hit))))
               (let ((cname (and (not (eq qtype :cname)) (gethash (cons name :cname) *zone*))))
                 (if cname
                     (setf answers (append answers cname)
                           name (string-downcase (record-target (first cname))))
                     (return-from zone-lookup
                       (values (if (gethash name *names*) :noerror :nxdomain) answers))))))
    (values :servfail '())))

;;; --- the query log ----------------------------------------------------------------

(defvar *log-lock* (bt2:make-lock :name "dns demo log"))
(defvar *query-log* '())

(defun log-query (server transport query what)
  (let ((q (first (dns-message-questions query))))
    (bt2:with-lock-held (*log-lock*)
      (push (format nil "~4a ~a ~a ~a~:[~;  +edns~]  → ~a"
                    (server-name server) transport
                    (if q (dns-question-name q) "?") (if q (rr-type-text (dns-question-type q)) "?")
                    (dns-message-edns query) what)
            *query-log*))))

(defun take-log ()
  "The queries since the last call, oldest first."
  (bt2:with-lock-held (*log-lock*)
    (prog1 (reverse *query-log*) (setf *query-log* '()))))

(defun show-log (&optional (title "queries the servers saw:"))
  (let ((log (take-log)))
    (note "~a" title)
    (if log
        (dolist (line log) (note "  ~a" line))
        (note "  (none)"))
    log))

;;; --- the server -------------------------------------------------------------------

(defclass zone-server ()
  ((name :initarg :name :reader server-name)
   (mode :initarg :mode :initform :normal :accessor server-mode
         :documentation ":NORMAL, :DROP, :SERVFAIL, :REFUSED, :NO-EDNS or :SPOOF.")
   (udp :reader server-udp)
   (tcp :reader server-tcp)
   (last-reply :initform nil :accessor server-last-reply
               :documentation "Octets of the last reply sent.")
   (threads :initform '() :accessor server-threads)))

(defun server-port (server) (ios:udp-socket-local-port (server-udp server)))

(defun server-address (server) (cons "127.0.0.1" (server-port server)))

(defun %response (query &key (rcode :noerror) answers authority (edns t))
  (make-dns-message :id (dns-message-id query) :qr t :aa t :rd (dns-message-rd query)
                    :rcode rcode :questions (dns-message-questions query)
                    :answers answers :authority authority
                    :edns (and edns (dns-message-edns query) (make-dns-edns :udp-size 1232))))

(defun %answer (query)
  (let ((q (first (dns-message-questions query))))
    (multiple-value-bind (rcode answers) (zone-lookup (dns-question-name q) (dns-question-type q))
      (%response query :rcode rcode :answers answers
                       :authority (and (null answers) (list *soa*))))))

(defun %summary (response)
  (format nil "~a, ~d answer~:p" (%rcode-label response) (length (dns-message-answers response))))

(defun %rcode-label (m) (string-upcase (princ-to-string (dns-message-rcode m))))

(defun %udp-limit (query)
  (let ((e (dns-message-edns query)))
    (if e (max 512 (dns-edns-udp-size e)) 512)))

(defun handle-query (server query transport)
  "→ the list of replies (DNS-MESSAGEs or raw octets) to send; NIL drops QUERY."
  (ecase (server-mode server)
    (:drop (log-query server transport query "dropped") nil)
    (:servfail (log-query server transport query "SERVFAIL")
     (list (%response query :rcode :servfail)))
    (:refused (log-query server transport query "REFUSED")
     (list (%response query :rcode :refused)))
    (:no-edns
     (if (dns-message-edns query)
         (progn (log-query server transport query "FORMERR, no OPT (EDNS not understood)")
                (list (%response query :rcode :formerr :edns nil)))
         (let ((r (%answer query)))
           (log-query server transport query (%summary r))
           (list r))))
    ((:spoof :spoof-only)
     (let* ((right (%answer query))
            (wrong (copy-dns-message right))
            (forged (copy-dns-message right)))
       (setf (dns-message-id wrong) (logxor (dns-message-id query) #x5a5a)
             (dns-message-answers forged)
             (list (make-record :a (dns-question-name (first (dns-message-questions query)))
                                :ttl 86400 :address "203.0.113.66")))
       (setf (dns-message-id forged) (dns-message-id wrong))
       (log-query server transport query
                  (format nil "sent: id ~d (forged A 203.0.113.66), 9 octets of garbage~:[~*~;, then id ~d (~a)~]"
                          (dns-message-id wrong) (eq (server-mode server) :spoof) (dns-message-id query) (%summary right)))
       (list* forged
              (make-array 9 :element-type (quote (unsigned-byte 8)) :initial-element #xff)
              (and (eq (server-mode server) :spoof) (list right)))))
    (:normal
     (let* ((r (%answer query))
            (octets (encode-message r)))
       (if (and (eq transport :udp) (> (length octets) (%udp-limit query)))
           (let ((cut (%response query)))
             (setf (dns-message-tc cut) t)
             (log-query server transport query
                        (format nil "~d octets > ~d: TC set, no records" (length octets)
                                (%udp-limit query)))
             (list cut))
           (progn (log-query server transport query (%summary r))
                  (list r)))))))

(defun %octets (reply) (if (typep reply 'dns-message) (encode-message reply) reply))

(defun %udp-loop (server)
  (let ((s (server-udp server))
        (buf (make-array 65535 :element-type '(unsigned-byte 8))))
    (loop
      (multiple-value-bind (n host port)
          (handler-case (ios:udp-receive s buf)
            (io-protocol:io-error () (values :again)))
        (cond ((null n) (return))
              ((eq n :again))
              (t
               (let ((query (handler-case (decode-message (subseq buf 0 n))
                              (dns-format-error () nil))))
                 (when query
                   (dolist (reply (handle-query server query :udp))
                     (let ((octets (%octets reply)))
                       (setf (server-last-reply server) octets)
                       (handler-case (ios:udp-send s octets :host host :port port)
                         (io-protocol:io-error () nil))))))))))))

(defun %u16 (n)
  (make-array 2 :element-type '(unsigned-byte 8)
                :initial-contents (list (ldb (byte 8 8) n) (ldb (byte 8 0) n))))

(defun %tcp-serve (server stream)
  (unwind-protect
       (handler-case
           (let ((head (make-array 2 :element-type '(unsigned-byte 8))))
             (when (= 2 (read-sequence head stream))
               (let* ((len (logior (ash (aref head 0) 8) (aref head 1)))
                      (body (make-array len :element-type '(unsigned-byte 8))))
                 (when (= len (read-sequence body stream))
                   (dolist (reply (handle-query server (decode-message body) :tcp))
                     (let ((octets (%octets reply)))
                       (setf (server-last-reply server) octets)
                       (write-sequence (%u16 (length octets)) stream)
                       (write-sequence octets stream)))
                   (finish-output stream)))))
         (error () nil))
    (ignore-errors (close stream))))

(defun %tcp-loop (server)
  (loop
    (let ((stream (handler-case (ios:socket-accept (server-tcp server) :read-timeout 5)
                    (io-protocol:io-error () :again))))
      (cond ((null stream) (return))
            ((eq stream :again))
            (t (%tcp-serve server stream))))))

(defun start-server (name &optional (mode :normal))
  (let ((server (make-instance 'zone-server :name name :mode mode)))
    (loop repeat 20
          do (let ((udp (ios:udp-open :host "127.0.0.1" :port 0)))
               (handler-case
                   (let ((tcp (ios:socket-listen "127.0.0.1" (ios:udp-socket-local-port udp))))
                     (setf (slot-value server 'udp) udp
                           (slot-value server 'tcp) tcp)
                     (return))
                 (io-protocol:io-error () (ios:udp-close udp))))
          finally (error "no free port pair for ~a" name))
    (setf (server-threads server)
          (list (bt2:make-thread (lambda () (%udp-loop server)) :name (format nil "~a udp" name))
                (bt2:make-thread (lambda () (%tcp-loop server)) :name (format nil "~a tcp" name))))
    server))

(defun stop-server (server)
  (ios:udp-close (server-udp server))
  (ios:close-listener (server-tcp server))
  (mapc #'bt2:join-thread (server-threads server)))

(defun dead-port ()
  "A UDP port on 127.0.0.1 with nothing listening (opened, then closed)."
  (let ((u (ios:udp-open :host "127.0.0.1")))
    (prog1 (ios:udp-socket-local-port u) (ios:udp-close u))))
