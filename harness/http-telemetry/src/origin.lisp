(in-package #:harness-demos-http-telemetry)

;;; A loopback origin, one request per connection. It reads the request with
;;; http-protocol's server-side parsers.

(defparameter *file* "The quick brown fox jumps over the lazy dog.")
(defparameter *etag* "\"fox-1\"")

(defvar *flaky-calls* 0)

(defun read-line-crlf (stream)
  (let ((octets (loop for b = (read-byte stream nil nil)
                      until (or (null b) (= b 10))
                      unless (= b 13) collect b)))
    (babel:octets-to-string (coerce octets '(vector (unsigned-byte 8)))
                            :encoding :latin-1)))

(defun read-head (stream)
  "→ the request-target and an alist of the header fields."
  (let ((request-line (read-line-crlf stream)))
    (values (subseq request-line (1+ (position #\Space request-line))
                    (position #\Space request-line :from-end t))
            (loop for line = (read-line-crlf stream)
                  until (string= line "")
                  collect (let ((colon (position #\: line)))
                            (cons (string-downcase (subseq line 0 colon))
                                  (string-trim " " (subseq line (1+ colon)))))))))

(defun file-answer (headers)
  "→ status, body and extra header lines for the file (RFC 9110 13.2.2, 14.2)."
  (let* ((none-match (cdr (assoc "if-none-match" headers :test #'string=)))
         (range (cdr (assoc "range" headers :test #'string=)))
         (ranges (and range (hp:parse-byte-ranges range)))
         (etag (format nil "ETag: ~A" *etag*)))
    (cond
      ((and none-match
            (hp:entity-tag-match-p *etag* (hp:parse-entity-tags none-match) :weak t))
       (values 304 "" (list etag)))
      ;; a Range that does not parse is ignored
      ((= 1 (length ranges))
       (multiple-value-bind (first last)
           (hp:resolve-byte-range (first ranges) (length *file*))
         (if (eq first :unsatisfiable)
             (values 416 "" (list (format nil "Content-Range: bytes */~D" (length *file*))))
             (values 206 (subseq *file* first (1+ last))
                     (list etag (format nil "Content-Range: bytes ~D-~D/~D"
                                        first last (length *file*)))))))
      (t (values 200 *file* (list etag))))))

(defun answer (target headers)
  (let ((path (nth-value 1 (hp:parse-request-target target))))
    (cond ((string= path "/flaky")
           (if (oddp (incf *flaky-calls*))
               (values 503 "busy" '("Retry-After: 0"))
               (values 200 "ok" '())))
          ((string= path "/login")
           (values 200 (or (cdr (assoc "cookie" headers :test #'string=)) "no cookie")
                   '("Set-Cookie: sid=abc; Path=/")))
          ((string= path "/file") (file-answer headers))
          (t (values 404 "" '())))))

(defun serve (stream)
  (multiple-value-bind (status body lines) (multiple-value-call #'answer (read-head stream))
    (write-sequence
     (babel:string-to-octets
      (format nil "HTTP/1.1 ~D X~C~C~{~A~C~C~}Content-Length: ~D~C~CConnection: close~C~C~C~C~A"
              status #\Return #\Newline
              (loop for line in lines append (list line #\Return #\Newline))
              (length body)
              #\Return #\Newline #\Return #\Newline #\Return #\Newline body)
      :encoding :latin-1)
     stream)
    (finish-output stream)))

(defun call-with-origin (function)
  "Call FUNCTION with the origin's port."
  (let* ((server (usocket:socket-listen "127.0.0.1" 0 :reuse-address t :backlog 16
                                                      :element-type '(unsigned-byte 8)))
         (thread (bordeaux-threads:make-thread
                  (lambda ()
                    (ignore-errors ; the accept that the close below ends
                     (loop (let ((socket (usocket:socket-accept server)))
                             (unwind-protect (serve (usocket:socket-stream socket))
                               (usocket:socket-close socket))))))
                  :name "demo origin")))
    (unwind-protect (funcall function (usocket:get-local-port server))
      (ignore-errors (usocket:socket-close server))
      (ignore-errors (bordeaux-threads:destroy-thread thread)))))
