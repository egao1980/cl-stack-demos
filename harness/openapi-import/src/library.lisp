(in-package #:harness-demos-openapi-import)

;;;; Everything both sides know about the API comes from library.yaml.

(stack-openapi:define-server library-api
  (:source "../library.yaml"))

(stack-openapi:define-client library
  (:source "../library.yaml"))

;;; The part a person writes: the handlers

(defvar *books* '() "Tables, newest first.")
(defvar *seen* nil "What the last list request looked like to its handler.")

(defun list-books-handler (env)
  (let ((query (schema-protocol:dump (stack-openapi:bound-query env))))
    (setf *seen* (list :query query
                       :authorization (gethash "authorization" (getf env :headers))))
    (let ((books (reverse *books*)))
      (coerce (subseq books 0 (min (length books) (gethash "limit" query 50))) 'vector))))

(defun add-book-handler (env)
  (let ((book (schema-protocol:dump (stack-openapi:bound-body env))))
    (setf (gethash "id" book) (1+ (length *books*)))
    (push book *books*)
    (stack-openapi:json-response book :status 201)))

(defun get-book-handler (env)
  (let ((id (gethash "bookId" (schema-protocol:dump (stack-openapi:bound-path env)))))
    (or (find id *books* :key (lambda (book) (gethash "id" book)))
        (let ((problem (make-hash-table :test #'equal)))
          (setf (gethash "code" problem) "no-such-book")
          (stack-openapi:json-response problem :status 404)))))

(defun library-router ()
  ;; removeBook has no handler
  (make-library-api-router :list-books #'list-books-handler
                           :add-book #'add-book-handler
                           :get-book #'get-book-handler))
