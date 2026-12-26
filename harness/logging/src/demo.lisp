(in-package #:harness-demos-logging)

(defun heading (text)
  (format t "~&~%== ~a~%" text))

(defun logged (function)
  "What FUNCTION logs, called the way an application calls it: *PACKAGE* is CL-USER."
  (with-output-to-string (out)
    (let ((stack-log:*log-backend* (stack-log:make-stream-log-backend :stream out))
          (*package* (find-package '#:cl-user)))
      (funcall function))))

(defun show (function)
  (let ((text (logged function)))
    (write-string text)
    text))

(defun check-hidden (secret text)
  (assert (plusp (length text)))
  (assert (not (search secret text))))

(defun logger-names ()
  (heading "Library lines carry the library's name; *package* is COMMON-LISP-USER")
  (let ((text (show (lambda ()
                      (payments:charge 12)
                      (payments:report :warn "card declined" :attempt 2)))))
    (assert (search "HARNESS-DEMOS-LOGGING/PAYMENTS - charge" text))
    (assert (search "PAYMENTS-REPORT - card declined" text)))
  (heading "A filter silences that library by name")
  (let ((stack-log:*log-filters* nil))
    (stack-log:add-filter (lambda (level logger message fields)
                            (declare (ignore level message fields))
                            (string/= logger "HARNESS-DEMOS-LOGGING/PAYMENTS")))
    (let ((text (show (lambda ()
                        (payments:charge 12)
                        (stack-log:info "application line")))))
      (assert (not (search "charge" text)))
      (assert (search "application line" text)))))

(defun redaction ()
  (let ((stack-log:*log-redactors* nil))
    (stack-log:add-redactor 'stack-log:redact-secrets :name :secrets)
    (heading "redact-secrets, text: the library's api-key and a token from the context")
    (check-hidden "hunter2"
                  (show (lambda ()
                          (stack-log:with-context (:session-token "ctx-hunter2")
                            (payments:charge 12 :api-key "sk-hunter2")))))
    (heading "The same call, structured")
    (let ((stack-log:*log-layout* :structured)
          (stack-log:*log-serdes-format* :sexp))
      (check-hidden "hunter2"
                    (show (lambda () (payments:charge 12 :api-key "sk-hunter2")))))
    (heading "An own redactor for the message (key :message)")
    (stack-log:add-redactor (lambda (key value)
                              (if (and (eq key :message) (search "sk-" value))
                                  "[message with a key removed]"
                                  value))
                            :name :message-keys)
    (check-hidden "hunter2"
                  (show (lambda () (stack-log:warn "rejected sk-hunter2" :status 401))))))

(defun broken-redactor ()
  (heading "A redactor that fails: nothing is written until a restart fixes it")
  (let* ((stack-log:*log-redactors* nil)
         (text (progn
                 (stack-log:add-redactor
                  (lambda (key value)
                    (declare (ignore value))
                    (error "no rule for ~s" key))
                  :name :broken)
                 (show (lambda ()
                         (loop
                           (restart-case
                               (handler-bind
                                   ((error (lambda (condition)
                                             (format t "signalled: ~a~%" condition)
                                             (invoke-restart 'use-redact-secrets))))
                                 (payments:charge 12 :api-key "sk-hunter2")
                                 (return))
                             (use-redact-secrets ()
                               :report "Replace the broken redactor and log again."
                               (stack-log:add-redactor 'stack-log:redact-secrets
                                                       :name :broken)))))))))
    (assert (= 1 (count #\Newline text)))
    (check-hidden "hunter2" text)))

(defun run-demos ()
  (let ((stack-log:*log-level* :info)
        (stack-log:*log-layout* :text)
        (stack-log:*log-context* nil)
        (stack-log:*log-filters* nil)
        (stack-log:*log-redactors* nil)
        (stack-log:*log-async* nil))
    (logger-names)
    (redaction)
    (broken-redactor)
    (format t "~&~%All checks passed.~%")
    t))
