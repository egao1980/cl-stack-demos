(in-package #:harness-demos-dns)

;;; --- 21: records from presentation text or RDATA octets (dns-protocol 0.13.0) ------

(defparameter *zone-lines*
  '("mx.text.demo.test. 300 IN MX 10 mail.demo.test."
    "txt.text.demo.test. 300 IN TXT \"hello world\" \"a \\\"quoted\\\" word\""
    "_sip._udp.text.demo.test. 300 IN SRV 10 60 5060 sip.demo.test."
    "svc.text.demo.test. 300 IN HTTPS 1 . port=8443 alpn=h2,h3 ipv4hint=192.0.2.7"
    "host.text.demo.test. 300 IN AAAA 2001:db8::7"
    "_http._tcp.text.demo.test. 300 IN TYPE256 \\# 12 000a0001 68747470733a2f2f"
    "odd.text.demo.test. 300 IN TYPE65282 \\# 3 abcdef")
  "Master-file lines, one record each: what a zone file or JNDI hands over.")

(defparameter *rdata-cases*
  '((:mx "MX" "10 mail.demo.test.")
    (:txt "TXT" "\"v=spf1 -all\" \"two words\"")
    (:srv "SRV" "0 5 5269 xmpp.demo.test.")
    (:soa "SOA" "ns1.demo.test. admin.demo.test. 2026122501 7200 3600 1209600 300")
    (:aaaa "AAAA" "2001:db8::53")
    (:https "HTTPS" "1 . alpn=h2,h3 port=8443 ipv6hint=2001:db8::1")
    (:svcb "SVCB" "1 dns.demo.test. alpn=dot port=853"))
  "(type dnspython-type text): our text reader against dnspython's wire form of the same text.")

(defun read-zone-lines (lines)
  "PARSE-RECORD-TEXT on each line. A bad line offers CONTINUE (skip it) and USE-VALUE (a record)."
  (loop for line in lines
        for record = (restart-case (parse-record-text line)
                       (continue () :report "Skip this line." nil)
                       (use-value (r) :report "Use another record." r))
        when record collect record))

(defun demo-record-text ()
  (banner "21. Records from presentation text or RDATA octets (dns-protocol 0.13.0)")
  (note "(parse-record-text line), (make-record type name :text ...), (make-record type name :rdata octets)")
  (section "zone lines → records → the zone server → resolve")
  (let ((records (read-zone-lines *zone-lines*)))
    (dolist (r records)
      (note "~22a ~a" (type-of r) (record-text r)))
    (flet ((reads-back-p (r)
             (handler-case (equal (record-text r) (record-text (parse-record-text (record-text r))))
               (dns-syntax-error () nil))))
      (check "each built-in record's text reads back to the same text"
             (every #'reads-back-p (remove-if (lambda (r) (typep r 'uri-record)) records)))
      (known-bug "dns-protocol#44"
                 "section 13's URI prints its own text (quoted target), and that text reads back"
                 (reads-back-p (sixth records))))
    (check (format nil "TYPE256 in RFC 3597 form gives section 13's ~a" (type-of (sixth records)))
           (typep (sixth records) 'uri-record))
    (add-records* records)
    (let ((r (resolver-for (list *ns1*))))
      (check "resolve through ns1 gives each record back (same rdata text)"
             (every (lambda (record)
                      (equal (texts (list record))
                             (texts (resolve (record-name record) (record-type record) :resolver r))))
                    records))
      (show-log)))
  (section "text against RDATA: dnspython writes the wire form, make-record :rdata reads it")
  (let* ((hexes (apply #'dnspy "rdata"
                       (mapcar (lambda (c) (format nil "~a:~a" (second c) (third c))) *rdata-cases*)))
         (agree 0))
    (loop for (type label text) in *rdata-cases*
          for hex in hexes
          for from-text = (make-record type "x.demo.test" :text text)
          for from-rdata = (make-record type "x.demo.test" :rdata (parse-hex hex))
          for same = (equal (rdata-text from-text) (rdata-text from-rdata))
          do (when same (incf agree))
             (note "~6a :text  ~a" label (rdata-text from-text))
             (note "~6a :rdata ~a~:[  << differs~;~]" "" (rdata-text from-rdata) same))
    (check (format nil "~d of ~d agree" agree (length *rdata-cases*))
           (= agree (length *rdata-cases*))))
  (section "a type with no layout here (CAA, 257): RDATA is enough")
  (let* ((hex (first (dnspy "rdata" "CAA:0 issue \"pki.goog\"")))
         (caa (make-record 257 "google.com" :rdata (parse-hex hex)))
         (refused (handler-case (make-record 257 "google.com" :text "0 issue \"pki.goog\"")
                    (dns-syntax-error (e) e))))
    (check (format nil "dnspython's CAA octets → ~a: ~a" (type-of caa) (record-text caa))
           (typep caa 'generic-record))
    (check (format nil "its text form reads back: ~a" (rdata-text (parse-record-text (record-text caa))))
           (equal (record-text caa) (record-text (parse-record-text (record-text caa)))))
    (check (format nil "field text for it → ~a" (describe-condition refused))
           (typep refused 'dns-syntax-error))
    (note "(dns-backend-system 0.2.0 on ABCL: JNDI gives byte[] for CAA, HTTPS, SVCB; this is that path)"))
  (section "failure path: a zone with bad lines, CONTINUE and USE-VALUE")
  (let* ((lines (list "ok.text.demo.test. 60 IN A 192.0.2.80"
                      "bad.text.demo.test. 60 IN MX ten mail.demo.test."
                      "bad.text.demo.test. 60 IN A 192.0.2.300"))
         (seen '())
         (records
           (handler-bind ((dns-syntax-error
                            (lambda (e)
                              (push e seen)
                              (note "dns-syntax-error: ~a" e)
                              (note "  restarts ~{~a~^ ~}" (mapcar #'restart-name (compute-restarts e)))
                              (if (= 1 (length seen))
                                  (progn (note "  handler: (continue): skip the line")
                                    (invoke-restart 'continue))
                                  (progn (note "  handler: (use-value ...): A 192.0.2.30 instead")
                                    (invoke-restart 'use-value
                                                    (make-record :a "bad.text.demo.test" :ttl 60
                                                                 :text "192.0.2.30")))))))
             (read-zone-lines lines))))
    (check (format nil "2 errors handled; records ~a" (mapcar #'record-text records))
           (and (= 2 (length seen)) (= 2 (length records)))))
  (section "more refusals")
  (flet ((try (label thunk)
           (let ((e (handler-case (progn (funcall thunk) nil) (error (e) e))))
             (check (format nil "~a → ~a" label (if e (describe-condition e) "no error")) e))))
    (try "MX :rdata with a compression pointer"
         (lambda () (make-record :mx "x.demo.test" :rdata #(0 10 192 12))))
    (try "MX :rdata cut short"
         (lambda () (make-record :mx "x.demo.test" :rdata #(0))))
    (try "both :text and :rdata"
         (lambda () (make-record :mx "x.demo.test" :text "10 a." :rdata #(0 10 0))))
    (try "a type with no layout, written as fields"
         (lambda () (make-record 65282 "x.demo.test" :text "abc")))
    (try ":text 42"
         (lambda () (make-record :mx "x.demo.test" :text 42)))))
