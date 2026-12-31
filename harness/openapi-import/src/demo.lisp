(in-package #:harness-demos-openapi-import)

(defun section (title)
  (format t "~2%== ~A~%" title))

(defun show (label value)
  (format t "  ~A~%      => ~A~%" label value))

(defun json (value)
  (json-protocol:encode (if (typep value 'schema-protocol:schema-object)
                            (schema-protocol:dump value)
                            (map 'vector #'schema-protocol:dump value))))

(defun document (name)
  (asdf:system-relative-pathname "harness-demos-openapi-import" name))

;;; 1. Reading

(defun demo-read ()
  (section "1. Read a document (YAML here, JSON the same)")
  (let ((api (stack-openapi:parse-api (document "library.yaml"))))
    (show "(parse-api #p\"library.yaml\")" api)
    (dolist (operation (stack-openapi:api-operations api))
      (format t "      ~10A ~6A ~16A security ~S~%"
              (stack-openapi:operation-id operation) (stack-openapi:operation-method operation)
              (stack-openapi:operation-path operation)
              (stack-openapi:operation-security operation)))
    (let ((again (stack-openapi:parse-api (stack-openapi:encode api))))
      (show "through JSON and back, the same tree, x-table included"
            (schema-protocol-json:json-equal (stack-openapi:api-source api)
                                             (stack-openapi:api-source again)))))
  (let ((text "{\"openapi\": \"3.1.0\", \"paths\": {\"/a\": {\"$ref\": \"paths.json#/a\"}}}"))
    (handler-case (stack-openapi:parse-api text)
      (stack-openapi:unresolved-reference (c) (show "a reference to a file nobody gave" c)))
    (show "the same with restart USE-VALUE and an empty object"
          (handler-bind ((stack-openapi:unresolved-reference
                           (lambda (c) (use-value (make-hash-table :test #'equal) c))))
            (stack-openapi:parse-api text)))))

;;; 2. Client and server

(defun demo-calls ()
  (section "2. The generated client calls the generated server")
  (multiple-value-bind (book status)
      (add-book '(:title "SICP" :author (:name "Abelson") :tags ("lisp")))
    (show "(add-book '(:title \"SICP\" :author (:name \"Abelson\") :tags (\"lisp\")))"
          (format nil "~A, ~D~%         ~A" (type-of book) status (json book))))
  (add-book '(:title "PAIP"))
  (show "(library-schemas:title (get-book 2))" (library-schemas:title (get-book 2)))
  (show "(list-books :limit 1 :tag '(\"a b\" \"c&d\"))"
        (json (list-books :limit 1 :tag '("a b" "c&d"))))
  (show "its handler got" (format nil "~A~%         authorization: ~A"
                                  (json-protocol:encode (getf *seen* :query))
                                  (getf *seen* :authorization))))

;;; 3. Errors

(defun demo-errors ()
  (section "3. Errors are conditions, with restarts")
  (handler-case (get-book 9)
    (stack-openapi:api-client-error (c)
      (show "(get-book 9)"
            (format nil "~A: ~A~%         body ~A" (type-of c) c
                    (json (stack-openapi:api-response-error-body c))))))
  (show "restart USE-VALUE"
        (handler-bind ((stack-openapi:api-client-error (lambda (c) (use-value :no-book c))))
          (get-book 9)))
  (let ((tries 0))
    (show "restart RETRY-REQUEST, after a third book is added"
          (json (handler-bind
                    ((stack-openapi:api-client-error
                       (lambda (c)
                         (incf tries)
                         (add-book '(:title "On Lisp"))
                         (invoke-restart (find-restart 'stack-openapi:retry-request c)))))
                  (get-book 3))))
    (show "retries" tries))
  (handler-case (add-book '(:title ""))
    (schema-protocol:schema-validation-error (c)
      (show "(add-book '(:title \"\")), stopped before it is sent"
            (string-trim '(#\Newline) (princ-to-string c)))))
  (handler-case (list-books :limit 99)
    (stack-openapi:api-client-error (c)
      (show "(list-books :limit 99), stopped by the server"
            (json-protocol:encode (stack-openapi:api-response-error-body c)))))
  (handler-case (remove-book 1)
    (stack-openapi:api-server-error (c) (show "(remove-book 1), no handler yet" c))))

;;; 4. A backend

(defclass curl-backend (stack-openapi:openapi-backend) ()
  (:documentation "Prints a curl command in place of a call."))

(defmethod stack-openapi:generate-call ((backend curl-backend) request operation)
  (declare (ignore operation))
  `(progn
     (format t "      curl -X ~A '~A'~%" (stack-openapi:api-request-method ,request)
             (stack-openapi:api-request-url ,request))
     (values 204 '() nil)))

(defun demo-backend ()
  (section "4. Another target is one method")
  (let* ((api (stack-openapi:parse-api (document "library.yaml")))
         (*package* (find-package '#:harness-demos-openapi-import))
         (forms (stack-openapi:generate-client (make-instance 'curl-backend) api
                                               :name "CURL" :prefix "curl-"
                                               :operations '("listBooks"))))
    (mapc #'eval forms)
    (format t "  a GENERATE-CALL that prints curl commands; (curl-list-books :limit 2 :tag '(\"a b\"))~%")
    (funcall (find-symbol "CURL-LIST-BOOKS" *package*) :limit 2 :tag '("a b"))))

;;; 5. A large document

(defun demo-matrix ()
  (section "5. The Matrix client-server API v1.20 (2.7 MB, from openapi-protocol's tests)")
  (let* ((file (asdf:system-relative-pathname
                "openapi-protocol" "tests/fixtures/matrix-client-server-v1.20.json"))
         (api (stack-openapi:parse-api file)))
    (show "parse-api" api)
    (uiop:with-temporary-file (:pathname out :type "lisp")
      (stack-openapi:write-client api out :name "MATRIX" :prefix "mx-")
      (load (let ((*standard-output* (make-broadcast-stream)))
              (compile-file out :output-file (make-pathname :type "fasl" :defaults out))))
      (delete-file (make-pathname :type "fasl" :defaults out))
      (show "write-client, compiled and loaded"
            (format nil "~D functions, ~D classes"
                    (loop for s being the external-symbols of "MATRIX" count (fboundp s))
                    (loop for s being the external-symbols of "MATRIX-SCHEMAS"
                          count (find-class s nil)))))
    (let ((*package* (make-package "MATRIX-SERVER" :use '(#:cl))))
      (handler-bind ((stack-openapi:unsupported-feature
                       (lambda (w)
                         (format t "      left out of the server: ~A~%" w)
                         (muffle-warning w))))
        (stack-openapi:generate-server stack-openapi:*server-backend* api
                                       :name "MATRIX-SERVER")))))

(defun run-demos (&key (port 18641))
  (format t "openapi-protocol ~A, ~A ~A~%"
          (asdf:component-version (asdf:find-system "openapi-protocol"))
          (lisp-implementation-type) (lisp-implementation-version))
  (demo-read)
  (let ((server (stack-http-server:serve (stack-http-server:router-app (library-router))
                                         :host "127.0.0.1" :port port
                                         :backend (http-server-backend-async:make-async-backend)))
        (http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
        (http-protocol:*http-backend* (http-backend-async:make-async-backend)))
    (setf (stack-openapi:api-client-credentials *library*) '(("token" . "demo-token")))
    (unwind-protect (progn (demo-calls) (demo-errors))
      (stack-http-server:stop server)))
  (demo-backend)
  (demo-matrix)
  (format t "~2%done~%"))
