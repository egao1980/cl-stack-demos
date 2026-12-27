(in-package #:harness-demos-telemetry-redact)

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
    ("Unclear where the value ends: the rest of the line goes"
     "password=hush,7 region=west")
    ("Nothing secret"
     "3 tokens used, monkey: see no evil")))

(define-condition payment-failed (error)
  ((body :initarg :body :reader payment-failed-body))
  (:report (lambda (condition stream)
             (format stream "The bank said 401 to ~A" (payment-failed-body condition)))))

(defun check-hidden (text)
  (assert (not (search "hush" text)))
  text)

(defun run-demos ()
  (let ((policy (make-default-redaction-policy)))
    (format t "~&== redact-text~%")
    (loop for (title text) in *texts*
          do (format t "~%-- ~A~%~A~%=>~%~A~%" title text
                     (check-hidden (redact-text policy text))))
    (format t "~%== An exception recorded on a span~%")
    (let ((*telemetry-backend* (make-recording-telemetry-backend))
          (*redaction-policy* policy))
      (handler-case
          (with-span ("pay")
            (error 'payment-failed :body "{\"card\": \"4242\", \"client_secret\": \"hush-8\"}"))
        (payment-failed (condition)
          (format t "the program still sees: ~A~%" condition)))
      (let ((events (telemetry-span-events (first (recorded-spans *telemetry-backend*)))))
        (assert events)
        (dolist (event events)
          (format t "the span has: ~A~%"
                  (check-hidden (format nil "~A ~S" (telemetry-event-name event)
                                        (telemetry-event-attributes event)))))))
    t))
