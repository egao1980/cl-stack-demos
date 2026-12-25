(in-package #:harness-demos-dns)

;;; --- 22: the :STRING-REST field kind (dns-protocol 0.14.0, #44) -------------

(defparameter *uri-lines*
  '("_http._tcp.uri.demo.test. 300 IN TYPE256 10 1 \"https://demo.test/\""
    "_ftp._tcp.uri.demo.test. 300 IN TYPE256 20 5 ftp://demo.test/pub/"
    "_q._tcp.uri.demo.test. 300 IN TYPE256 1 1 \"https://demo.test/a b?q=\\\"x\\\"\""
    "_e._tcp.uri.demo.test. 300 IN TYPE256 0 0 \"\"")
  "URI lines with field text: quoted, bare, escapes, empty.")

(defun answer-hex (r)
  "R as the only answer of an encoded message, in hex."
  (hex-string (encode-message (make-dns-message :answers (list r)))))

(defun demo-string-rest ()
  (banner "22. One string to the end of RDATA: :STRING-REST (dns-protocol 0.14.0)")
  (note "(define-record-type uri-record 256 (priority :u16) (weight :u16) (target :string-rest))")
  (section "field text → records → text → records")
  (let ((records (read-zone-lines *uri-lines*)))
    (dolist (r records)
      (note "~a  (message ~d octets)" (record-text r) (floor (length (answer-hex r)) 2)))
    (check "4 lines read as URI-RECORDs"
           (and (= 4 (length records)) (every (lambda (r) (typep r 'uri-record)) records)))
    (check "record-text reads back to the same text and the same wire"
           (every (lambda (r)
                    (let ((back (parse-record-text (record-text r))))
                      (and (eq (class-of r) (class-of back))
                           (equal (record-text r) (record-text back))
                           (equal (answer-hex r) (answer-hex back)))))
                  records))
    (add-records* records)
    (let ((resolver (resolver-for (list *ns1*))))
      (check "resolve through ns1 gives each URI back"
             (every (lambda (r)
                      (equal (texts (list r))
                             (texts (resolve (record-name r) (record-type r) :resolver resolver))))
                    records))
      (show-log)))
  (section "against dnspython: its wire form for the same text")
  (let* ((texts '("10 1 \"https://demo.test/\"" "1 1 \"https://demo.test/a b?q=\\\"x\\\"\"" "5 2 \"\\104ttps://demo.test/\\200\""))
         (hexes (apply #'dnspy "rdata" (mapcar (lambda (s) (format nil "URI:~a" s)) texts)))
         (agree 0))
    (loop for text in texts
          for hex in hexes
          for ours = (make-record 256 "x.demo.test" :text text)
          for theirs = (make-record 256 "x.demo.test" :rdata (parse-hex hex))
          for same = (equal (rdata-text ours) (rdata-text theirs))
          do (when same (incf agree))
             (note "~a~:[  << differs: ~a~;~*~]" (rdata-text ours) same (rdata-text theirs)))
    (check (format nil "~d of ~d agree" agree (length texts)) (= agree (length texts)))
    (note "(an empty target is a URI rule, RFC 7553: dnspython refuses it; :string-rest itself allows \"\")"))
  (let ((long (make-record 256 "x.demo.test" :priority 1 :weight 1
                                             :target (make-string 300 :initial-element #\x))))
    (check "a 300-octet target: no 255-octet character-string limit"
           (= 300 (length (uri-target (parse-record-text (record-text long)))))))
  (section "failure path: bad URI text, CONTINUE and USE-VALUE")
  (let* ((lines '("ok.uri.demo.test. 60 IN TYPE256 1 1 \"https://ok/\""
                  "two.uri.demo.test. 60 IN TYPE256 1 1 \"https://a/\" \"https://b/\""
                  "none.uri.demo.test. 60 IN TYPE256 1 1"
                  "open.uri.demo.test. 60 IN TYPE256 1 1 \"https://open"))
         (seen '())
         (records
           (handler-bind ((dns-syntax-error
                            (lambda (e)
                              (push e seen)
                              (note "dns-syntax-error: ~a" e)
                              (if (= 3 (length seen))
                                  (progn (note "  handler: (use-value ...): a URI to https://fixed/")
                                         (invoke-restart 'use-value
                                                         (make-record 256 "open.uri.demo.test" :ttl 60
                                                                      :text "1 1 \"https://fixed/\"")))
                                  (progn (note "  handler: (continue): skip the line")
                                         (invoke-restart 'continue))))))
             (read-zone-lines lines))))
    (check (format nil "3 errors handled; records ~a" (mapcar #'record-text records))
           (and (= 3 (length seen)) (= 2 (length records))))))
