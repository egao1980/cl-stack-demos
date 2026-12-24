(in-package #:harness-demos-encoding)

(defun %file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((v (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence v in)
      v)))

(defun demo-text-stream ()
  "SMTP-style lines in ISO-8859-1 with CR LF over a binary stream."
  (uiop:with-temporary-file (:pathname path :type "bin")
    ;; Write side: #\Newline goes out as CR LF; € has no ISO-8859-1 octet.
    (with-open-file (out path :direction :output :element-type '(unsigned-byte 8)
                              :if-exists :supersede)
      (let ((s (stack-encoding:make-text-stream out :encoding :iso-8859-1 :line-end :crlf)))
        (write-line "EHLO café.example" s)
        (handler-bind ((stack-encoding:encoding-transcode-error
                         (lambda (c)
                           (format t "~&Write refused: ~A~%Restart: use-value \"EUR\"~%" c)
                           (use-value "EUR" c))))
          (write-line "Subject: 5 €" s))
        (finish-output s)))
    (let ((octets (%file-octets path)))
      (format t "~&Wire: ~{~2,'0X~^ ~}~%" (coerce octets 'list))
      (assert (= #xE9 (aref octets 8)))
      (assert (equalp #(13 10) (subseq octets 17 19)))
      (assert (= 35 (length octets))))
    ;; Read side: lines back, and read-byte between them (bivalent).
    (with-open-file (in path :element-type '(unsigned-byte 8))
      (let* ((s (stack-encoding:make-text-stream in :encoding :latin-1 :line-end :crlf))
             (line (read-line s))
             (byte (read-byte s))
             (rest (read-line s)))
        (assert (string= line "EHLO café.example"))
        (assert (= byte (char-code #\S)))
        (assert (string= rest "ubject: 5 EUR"))
        (assert (eq :iso-8859-1 (stack-encoding:text-stream-encoding s)))
        (format t "~&Read: ~S, byte ~2,'0X, ~S (~S)~%"
                line byte rest (stack-encoding:text-stream-encoding s))))))
