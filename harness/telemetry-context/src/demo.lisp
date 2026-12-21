(in-package #:harness-demos-telemetry-context)

(defun run-demos ()
  "Inspect the same request in a recorded span and in Prometheus."
  (let ((*telemetry-backend* (make-recording-telemetry-backend))
        (*redaction-policy* (make-default-redaction-policy))
        (metrics (make-aggregating-telemetry-backend)))
    (with-telemetry-attributes
        ("tenant.id" "sales" "session.id" "s1" (:metrics "region") "west"
         "apiKey" "redact-me")
      (with-span ("summarize")
        (record-metric metrics "requests" 1)))
    (let* ((span (first (recorded-spans *telemetry-backend*)))
           (attrs (telemetry-span-attributes span))
           (text (render-prometheus metrics)))
      (assert (= 4 (length attrs)))
      (assert (and (member "sales" attrs :test #'equal)
                   (member "s1" attrs :test #'equal)))
      (assert (search "region=\"west\"" text))
      (assert (search "tenant_id=\"sales\"" text))
      (assert (not (search "session_id" text)))
      (assert (not (search "redact-me" text)))
      (format t "~&Recorded span ~A ~S~%~A" (telemetry-span-name span) attrs text))
    t))
