;;;; app-json.lisp -- the hello-world as an application would do it: the
;;;; request and the answer are JSON, read and written by json-protocol, and the
;;;; operations are a fixed table, so the world needs no compiler and can be
;;;; stripped. Loaded after the stack libraries (libs/load-libs.lisp).

(defpackage #:wasm-hello-json
  (:use #:cl)
  (:export #:serve-json))

(in-package #:wasm-hello-json)

(defvar *calls* 0
  "Requests answered since the world was loaded.")

(defun slurp (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in)))))

(defun field (request name)
  (etypecase request
    (hash-table (gethash name request))
    (list (cdr (assoc name request :test #'equal)))))

(defun dispatch (request)
  "The answer to REQUEST, a decoded JSON object, as an alist."
  (let ((op (field request "op")))
    (cond ((equal op "hello")
           `(("message" . ,(format nil "Hello, ~A, from ~A ~A on ~A"
                                    (field request "name") (lisp-implementation-type)
                                    (lisp-implementation-version) (machine-type)))
             ("call" . ,*calls*)))
          ((equal op "sum")
           `(("sum" . ,(reduce #'+ (field request "numbers")))
             ("call" . ,*calls*)))
          ((equal op "echo")
           `(("value" . ,(field request "value")) ("call" . ,*calls*)))
          (t (error "Unknown operation ~S." op)))))

(defun answer (text)
  (handler-case (json-protocol:encode (dispatch (json-protocol:decode text)))
    (error (condition)
      (json-protocol:encode
       `(("error" . ,(princ-to-string (type-of condition)))
         ("message" . ,(princ-to-string condition)))))))

(defun serve-json ()
  "Toplevel: answer the JSON request in /req into /resp."
  (incf *calls*)
  (let ((response (answer (slurp "/req"))))
    (with-open-file (out "/resp" :direction :output :if-exists :supersede
                                 :external-format :utf-8)
      (write-string response out))))
