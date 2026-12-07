;;;; harness-demos-openapi-binding: output helpers and the HTTP client.

(in-package #:harness-demos-openapi-binding)

(defvar *port* 18631)
(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args) (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun print-notes (&optional (indent "    "))
  (dolist (n (take-notes))
    (out "~a~a~%" indent n)))

;;; The client ------------------------------------------------------------------------

(defun body-text (body)
  (cond ((null body) "")
        ((stringp body) body)
        (t (enc:decode-utf-8-strict body))))


(defun fetch (method path &key json raw (content-type "application/json"))
  "METHOD PATH on the loopback server through http-backend-async.
JSON: a value sent as JSON; RAW: a string sent as it is.
→ status, body text, content-type."
  (let* ((content (cond (json (json:encode-to-octets json))
                        (raw raw)))
         (r (http:request method (format nil "http://127.0.0.1:~d~a" *port* path)
                          :timeout 30 :max-redirects 0
                          :content content
                          :headers (and content `(("content-type" . ,content-type))))))
    (values (hp:response-status r) (body-text (hp:response-body r))
            (hp:response-header r "content-type") r)))

(defun obj (&rest kvs)
  "A JSON object (equal hash) from KEY VALUE …, in order."
  (let ((ht (make-hash-table :test #'equal)))
    (loop for (k v) on kvs by #'cddr do (setf (gethash k ht) v))
    ht))

(defun pretty (text &optional (indent "    "))
  "TEXT (JSON) re-encoded with an indent, each line prefixed with INDENT."
  (let ((s (json:encode (json:decode text) :indent 2)))
    (with-output-to-string (o)
      (dolist (line (uiop:split-string s :separator '(#\Newline)))
        (format o "~a~a~%" indent line)))))

(defun locs (body)
  "The sorted loc paths of a 422 problem body, each as \"a.b.c\"."
  (sort (map 'list (lambda (e) (format nil "~{~a~^.~}" (coerce (gethash "loc" e) 'list)))
             (gethash "errors" (json:decode body)))
        #'string<))

(defun short (text &optional (n 70))
  (if (> (length text) n) (concatenate 'string (subseq text 0 n) "…") text))

(defun show (method path &key json raw content-type expect note (print-body :short) headers)
  "Send one request; print the status, the content type and the body.
EXPECT: the status. HEADERS: names of response headers to print. → status, body."
  (multiple-value-bind (status body ct r)
      (apply #'fetch method path :json json :raw raw
             (and content-type (list :content-type content-type)))
    (out "  ~6a ~30a → ~d ~a~@[   (~a)~]~%" method path status (or ct "") note)
    (dolist (h headers)
      (out "         ~a: ~a~%" h (or (hp:response-header r h) "(not sent)")))
    (case print-body
      (:short (unless (string= body "") (out "         ~a~%" (short body 100))))
      (:pretty (out "~a" (pretty body "         "))))
    (when expect (check status expect (format nil "~a ~a" method path)))
    (values status body r)))
