(in-package #:harness-demos-secrets)

;;; A program keeps its API key in the keychain of the operating system. The
;;; entries are made up and removed at the end.

(defun api-key (store)
  "What the program calls when it needs the key."
  (stack-secrets:resolve-secret
   store (stack-secrets:make-secret-ref :name "harness-demos-secrets" :key "api-key")))

(defun run-os-store-demo ()
  "Store, use, list and remove a secret in the OS store, which never asks here."
  (let ((store (stack-secrets:make-os-secret-store :prompt nil))
        (name "harness-demos-secrets"))
    (flet ((keys ()
             (mapcar #'stack-secrets:secret-ref-key (stack-secrets:list-secrets store name))))
      (handler-case
          (unwind-protect
               (progn
                 (format t "~&First run, nothing stored: ~a~%"
                         (or (keys) "no entries"))
                 ;; the failure path: supply the key, and keep it for the next run
                 (handler-bind ((stack-secrets:secrets-error
                                  (lambda (condition)
                                    (unless (typep condition
                                                   'stack-secrets:secret-store-unavailable)
                                      (format t "~a~%  use-value: the key the user typed~%"
                                              condition)
                                      (use-value
                                       (stack-secrets:put-secret store name "api-key"
                                                                 "made-up-key")
                                       condition)))))
                   (assert (equal "made-up-key" (api-key store))))
                 (assert (equal "made-up-key" (api-key store)))
                 (format t "Second run: the key comes from the store~%")
                 (stack-secrets:put-secret store name "db-password" "päss")
                 (assert (equal '("api-key" "db-password") (keys)))
                 (format t "Entries, without the material: ~{~a~^, ~}~%" (keys)))
            (dolist (key (keys))
              (stack-secrets:delete-secret store name key))
            (format t "Removed: ~a~%" (or (keys) "no entries left")))
        (stack-secrets:secret-store-unavailable (condition)
          (format t "~&No store to use here: ~a~%" condition)))))
  t)
