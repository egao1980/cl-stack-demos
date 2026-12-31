;;;; app-json.lisp -- the hello-world as an application would do it: the
;;;; request and the answer are JSON, read and written by json-protocol, and the
;;;; operations are a fixed table, so the world needs no compiler and can be
;;;; stripped. Loaded after the stack libraries (libs/load-libs.lisp).

(defpackage #:wasm-hello-json
  (:use #:cl)
  (:export #:serve))

(in-package #:wasm-hello-json)

(defvar *calls* 0
  "Requests answered since the world was loaded.")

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
          ((equal op "page")
           `(("url" . ,(miser-sys:host-call "page.url" "")) ("call" . ,*calls*)))
          (t (error "Unknown operation ~S." op)))))

(defun answer (text)
  (handler-case (json-protocol:encode (dispatch (json-protocol:decode text)))
    (error (condition)
      (json-protocol:encode
       `(("error" . ,(princ-to-string (type-of condition)))
         ("message" . ,(princ-to-string condition)))))))

(defun serve (request)
  "Answer REQUEST, JSON text, with JSON text. The page's worker calls this."
  (incf *calls*)
  (answer request))
