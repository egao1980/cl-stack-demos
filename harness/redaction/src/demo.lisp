(in-package #:harness-demos-redaction)

;;; Every secret below is made up and contains the word "hush", so one search
;;; tells whether anything is left.

(defparameter *texts*
  '(("JSON in a string"
     "request body: {\"user\": \"ann\", \"apikey\": \"hush-1\", \"note\": \"ok\"}")
    ("JSON inside JSON, escaped quotes"
     "{\"body\": \"{\\\"accessToken\\\": \\\"hush\\\\\\\"-2\\\", \\\"n\\\": 1}\"}")
    ("HTTP headers"
     "GET /v1/items
Authorization: Bearer hush-3
Accept: */*")
    ("The value on the next line"
     "password:
  hush-4
region: west")
    ("A PEM key in YAML"
     "private_key: |
  -----BEGIN PRIVATE KEY-----
  hush5hush5hush5
  -----END PRIVATE KEY-----
region: west")
    ("A password in a URL"
     "connecting to postgres://app:hush-6@db.example:5432/shop")
    ("A command line"
     "backup --user ann --password hush-7 --verbose")
    ("Printed Lisp"
     "(:USER \"ann\" :PASSWORD \"hush-8\" :PORT 5432)")
    ("XML"
     "<login user=\"ann\"><password>hush-9</password></login>")
    ("Unclear where the value ends: the rest of the line goes"
     "password=hush,10 region=west")
    ("Nothing secret"
     "3 tokens used, monkey: see no evil")))

(defparameter *urls*
  '("redis://app:hush-11@cache.example:6379/0?db=1&password=hush-12"
    "redis://app:hush/13@cache.example:6379/0"
    "redis://:hush-14"))

(defparameter *api-key* "sk-hush/15-4b8e2f17c9")

(define-condition payment-failed (error)
  ((body :initarg :body :reader payment-failed-body))
  (:report (lambda (condition stream)
             (format stream "The bank said 401 to ~A" (payment-failed-body condition)))))

(defun check-hidden (text)
  (assert (not (search "hush" text)))
  text)

(defun show (before after)
  (format t "~A~%=> ~A~%" before (check-hidden after)))

(defun demo-span ()
  (format t "~%== A span: attributes and an exception~%")
  (let ((telemetry:*telemetry-backend* (telemetry:make-recording-telemetry-backend))
        (telemetry:*redaction-policy* (telemetry:make-default-redaction-policy)))
    (handler-case
        (telemetry:with-span ("pay" :attributes '("apiKey" "hush-16"
                                                  "url.full" "https://bank.example/pay?token=hush-17"
                                                  "input_tokens" 12))
          (error 'payment-failed :body "{\"card\": \"4242\", \"client_secret\": \"hush-18\"}"))
      (payment-failed (condition)
        (format t "the program still sees: ~A~%" condition)))
    (let ((span (first (telemetry:recorded-spans telemetry:*telemetry-backend*))))
      (loop for (key value) on (telemetry:telemetry-span-attributes span) by #'cddr
            do (format t "attribute ~A: ~A~%" key (check-hidden (princ-to-string value))))
      (dolist (event (telemetry:telemetry-span-events span))
        (format t "event ~A: ~A~%" (telemetry:telemetry-event-name event)
                (check-hidden (getf-string (telemetry:telemetry-event-attributes event)
                                           "exception.message")))))))

(defun getf-string (plist name)
  (loop for (key value) on plist by #'cddr
        when (equal key name) return value))

(defun demo-log ()
  (format t "~%== A log line~%")
  (let ((line (with-output-to-string (out)
                (let ((log:*log-backend* (log:make-stream-log-backend :stream out))
                      (log:*log-redactors* nil))
                  (log:add-redactor 'log:redact-secrets :name :secrets)
                  (log:info "retry with password=hush-19"
                            :user "ann" "accessToken" "hush-20"
                            :options '(:port 5432 :password "hush-21"))))))
    ;; without the time stamp, which differs in each run
    (format t "~A" (check-hidden (subseq line (1+ (position #\Space line)))))))

(defun run-demos ()
  (format t "~&== redact-text~%")
  (loop for (title text) in *texts*
        do (format t "~%-- ~A~%~A~%=>~%~A~%" title text
                   (check-hidden (redaction:redact-text text))))
  (format t "~%== redact-url, with db shown~%")
  (dolist (url *urls*)
    (show url (redaction:redact-url url :shown-parameters '("db"))))
  (format t "~%== redact-known-secrets: the program knows its key ~A~%" *api-key*)
  (dolist (text '("bad key sk-hush/15-4b8e2f17c9"
                  "bad key sk-hush/1***"
                  "GET /v1?key=sk-hush%2F15-4b8e2f17c9"))
    (show text (redaction:redact-known-secrets text *api-key*)))
  (format t "~%== secret-key-p~%")
  (loop for (key value) in '(("X-Api-Key" "x") ("accessToken" "x") (:db-password "x")
                             ("refresh_tokens" ("x")) ("input_tokens" 12) ("monkey" "x"))
        do (format t "~S ~S: ~A~%" key value
                   (if (redaction:secret-key-p key :value value) "secret" "shown")))
  (demo-span)
  (demo-log)
  t)
