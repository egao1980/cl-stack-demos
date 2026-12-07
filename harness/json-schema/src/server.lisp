;;;; A loopback schema server (http-server-protocol on Hunchentoot) for remote $ref.
;;;; GET /schemas/<name>.json serves schemas/remote/<name>.json; /schemas/big.json
;;;; is a valid 200 KB schema; anything else is 404. Each request is logged.

(in-package #:harness-demos-json-schema)

(defvar *port* 18741)
(defvar *server-log* '())
(defvar *server-lock* (bt:make-lock "schema-server-log"))

(defun take-server-log ()
  "The requests since the last call, oldest first."
  (bt:with-lock-held (*server-lock*)
    (prog1 (reverse *server-log*) (setf *server-log* '()))))

(defun big-schema-text ()
  (with-output-to-string (s)
    (format s "{\"$comment\": \"~a\", \"type\": \"object\"}"
            (make-string 200000 :initial-element #\x))))

(defun schema-app (env)
  (let* ((path (getf env :path-info))
         (name (and (uiop:string-prefix-p "/schemas/" path)
                    (subseq path (length "/schemas/"))))
         (file (and name (every (lambda (c) (or (alphanumericp c) (find c "-_."))) name)
                    (probe-file (project-file (format nil "schemas/remote/~a" name)))))
         (body (cond ((equal name "big.json") (big-schema-text))
                     (file (uiop:read-file-string file :external-format :utf-8))))
         (status (if body 200 404)))
    (bt:with-lock-held (*server-lock*)
      (push (format nil "~a ~a → ~d~@[, ~d bytes~]" (getf env :request-method) path status
                    (and body (length body)))
            *server-log*))
    (list status '(:content-type "application/schema+json")
          (list (or body "{\"error\": \"not found\"}")))))
