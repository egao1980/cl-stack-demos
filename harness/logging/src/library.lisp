;;;; A small library that logs. It knows nothing about the application's sinks.

(in-package #:harness-demos-logging/payments)

(defun charge (amount &key api-key)
  (stack-log:info "charge" :amount amount :api-key api-key))

(defun report (level message &rest fields)
  "The level is computed, so the logger is named with LOG-RECORD."
  (stack-log:log-record level "PAYMENTS-REPORT" message fields))
