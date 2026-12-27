(in-package #:harness-demos-secrets)

;;; Two-factor login with an authenticator app. The secret is the public one of
;;; RFC 4226's test vectors and the time is given, so the output never changes.
;;; A real service calls MAKE-OTP-SECRET, leaves :TIME out and logs neither.

(defparameter *rfc-secret* "GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ")

(defclass user ()
  ((account :initarg :account :reader user-account)
   (last-step :initform nil :accessor user-last-step
              :documentation "The step of the last accepted code.")))

(defun user-otp-secret (user store)
  "USER's base32 secret. The user record holds only the reference to it."
  (stack-secrets:resolve-secret
   store (stack-secrets:make-secret-ref :name "otp" :key (user-account user))))

(defun log-in (user store code time)
  "T if CODE is right at TIME and was not used before."
  (let ((step (stack-secrets:verify-totp (user-otp-secret user store) code
                                         :time time :after (user-last-step user))))
    (when step
      (setf (user-last-step user) step)
      t)))

(defun authenticator-code (uri time)
  "What the app on the phone does: read the QR code's URI, show a code."
  (multiple-value-bind (secret options) (stack-secrets:parse-otpauth-uri uri)
    (destructuring-bind (&key algorithm digits period &allow-other-keys) options
      (stack-secrets:totp secret :time time :algorithm algorithm
                                 :digits digits :period period))))

(defun run-otp-demo ()
  "Enrol a user, log in, and refuse what must be refused."
  (let* ((user (make-instance 'user :account "al@example.com"))
         (store (stack-secrets:make-in-memory-secret-store
                 :secrets `(("otp" "al@example.com" ,*rfc-secret*))))
         (uri (stack-secrets:otpauth-uri (user-otp-secret user store)
                                         :account (user-account user)
                                         :issuer "Example Shop"))
         (now 1111111111)
         (code (authenticator-code uri now)))
    (flet ((attempt (what expected user store code time)
             (let ((accepted (log-in user store code time)))
               (assert (eq expected accepted))
               (format t "~a: ~:[refused~;accepted~]~%" what accepted))))
      (format t "~&QR code: ~a~%" uri)
      (format t "The app shows ~a~%" code)
      (attempt "A wrong code" nil user store "000000" now)
      (attempt "Something that is no code" nil user store "let me in" now)
      (attempt "The code, 20 seconds later" t user store code (+ now 20))
      (attempt "The same code again" nil user store code (+ now 25))
      (attempt "The next code, from a phone 30 seconds ahead" t user store
               (authenticator-code uri (+ now 60)) (+ now 30))
      (attempt "A code that is five minutes old" nil user store
               (authenticator-code uri (+ now 60)) (+ now 360))
      ;; the failure path: the store has lost the secret, the restart supplies it
      (let ((empty (stack-secrets:make-in-memory-secret-store))
            (later (+ now 600)))
        (handler-bind ((stack-secrets:secrets-error
                         (lambda (condition)
                           (format t "~a~%  use-value: the secret from the backup~%"
                                   condition)
                           (use-value *rfc-secret* condition))))
          (attempt "The code with the secret supplied" t user empty
                   (authenticator-code uri later) later)))
      (handler-case (stack-secrets:totp "GEZDGNB1" :time now)
        (stack-secrets:secrets-error (condition)
          (format t "A mistyped secret: ~a~%" condition)))))
  t)
