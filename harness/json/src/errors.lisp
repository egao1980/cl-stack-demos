(in-package #:harness-demos-json)

;;;; json-protocol 0.7-0.9: errors translated in place, HTTP bodies through
;;;; http-protocol's codec API, hash-table keys in code point order.

(defclass flaky-input (trivial-gray-streams:fundamental-character-input-stream)
  ((text :initarg :text :reader flaky-text)
   (index :initform 0 :accessor flaky-index)
   (failure :initarg :failure :reader flaky-failure
            :documentation "Signalled on the first read, inside a RETRY-READ restart.")
   (failed :initform nil :accessor flaky-failed))
  (:documentation "A character stream whose first read fails once."))

(defmethod trivial-gray-streams:stream-read-char ((s flaky-input))
  (unless (flaky-failed s)
    (setf (flaky-failed s) t)
    (restart-case (error (flaky-failure s) :stream s)
      (retry-read ()
        :report "Read the stream again."
        nil)))
  (if (< (flaky-index s) (length (flaky-text s)))
      (prog1 (char (flaky-text s) (flaky-index s)) (incf (flaky-index s)))
      :eof))

(defmethod trivial-gray-streams:stream-unread-char ((s flaky-input) char)
  (declare (ignore char))
  (decf (flaky-index s))
  nil)

(defun show-restart (name backend)
  "A STREAM-ERROR below the backend is a JSON-PARSE-ERROR with its cause, and
the caller can still take the restart the stream offered."
  (let* ((cause nil)
         (value (handler-bind ((json:json-parse-error
                                 (lambda (c)
                                   (setf cause (json:json-error-cause c))
                                   (invoke-restart 'retry-read))))
                  (json:backend-decode backend (make-instance 'flaky-input
                                                              :text "[1,2]"
                                                              :failure 'stream-error)))))
    (assert (equalp #(1 2) value))
    (assert (typep cause 'stream-error))
    (format t "~&~A: ~A from the stream became json-parse-error; RETRY-READ taken, value ~A~%"
            name (type-of cause) (let ((*print-pretty* nil)) (prin1-to-string value)))))

(defun show-programming-error (name backend)
  "A TYPE-ERROR below the backend is not reported as bad JSON."
  (handler-case
      (progn (json:backend-decode backend (make-instance 'flaky-input
                                                         :text "[1]"
                                                         :failure 'type-error))
             (error "Expected a type-error"))
    (json:json-error (c) (error "A type-error was reported as ~A" (type-of c)))
    (type-error ()
      (format t "~&~A: a type-error below the backend reached the caller as a type-error~%" name))))

(defun show-non-finite (name backend)
  (let ((infinity #+sbcl sb-ext:double-float-positive-infinity #-sbcl nil))
    (when infinity
      (handler-case (progn (json:backend-encode backend (vector infinity))
                           (error "Expected json-encode-error"))
        (json:json-encode-error (c)
          (format t "~&~A: encoding an infinity: ~A~%" name (json:json-error-message c)))))))

(defun show-key-order (name backend)
  (let ((json:*json-backend* backend)
        (table (make-hash-table :test #'equal))
        (replacement (string (code-char #xFFFD)))
        (emoji (encoding-protocol:code-point-string #x1F600)))
    (setf (gethash emoji table) "emoji"
          (gethash replacement table) "replacement")
    (let ((text (json:encode table)))
      (assert (string= text (json:encode `((,replacement . "replacement") (,emoji . "emoji")))))
      (format t "~&~A: keys by code point, U+FFFD before U+1F600: ~A~%" name text))))

(defun show-http-codec ()
  "json-protocol/http registers :json through http-protocol's public codec API;
the codec follows *JSON-BACKEND*."
  (let ((octets (http-protocol:encode-http-data '(("q" . "hi") ("n" . 2)) :json nil)))
    (format t "~&HTTP :json body: ~A~%"
            (encoding-protocol:decode octets :encoding :utf-8))
    (let ((value (http-protocol:decode-http-data
                  (encoding-protocol:encode "{\"ok\":true}" :encoding :utf-8)
                  :auto "application/json; charset=utf-8")))
      (assert (eq t (gethash "ok" value)))
      (format t "  application/json decoded with :auto: ok=~S~%" (gethash "ok" value)))))
