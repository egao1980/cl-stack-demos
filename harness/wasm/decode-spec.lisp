;;;; Differential checks of compact binary decoding on frozen spec fixtures.
(require :asdf)
(asdf:load-system "wasm-protocol/conformance")
(asdf:load-system "wasm-backend-lisp")

(defpackage #:harness-demos-wasm/decode-spec
  (:use #:cl #:wasm-protocol #:wasm-protocol/conformance))
(in-package #:harness-demos-wasm/decode-spec)

(defun validation-result (module)
  (handler-case (progn (validate-module module) :valid)
    (wasm-validation-error (c)
      (let ((node (wasm-validation-error-instruction c))
            (idx (wasm-validation-error-index c)))
        (list :invalid (and idx (idx-value idx)) (wasm-validation-error-path c)
              (and node (instruction-op node)) (princ-to-string c))))))

(defun observe-binary (bytes compact)
  (handler-case (read-wasm bytes :compact compact)
    (wasm-binary-error (c)
      (list :malformed (wasm-binary-error-offset c) (princ-to-string c)))))

(defun compare-binary (bytes path line)
  (let ((ordinary (observe-binary bytes nil))
        (direct (observe-binary bytes t)))
    (when (or (listp ordinary) (listp direct))
      (unless (equal ordinary direct)
        (error "~A line ~D reader mismatch ~S ~S" path line ordinary direct))
      (return-from compare-binary :malformed))
    (let* ((prepared (wasm-backend-lisp:compact-module direct))
           (expected (validation-result ordinary))
           (normalized (when (eq expected :valid) (write-wasm ordinary))))
      (dolist (module (list direct prepared))
        (let ((actual (validation-result module)))
          (unless (equal expected actual)
            (error "~A line ~D validation mismatch ~S ~S" path line expected actual)))
        (when normalized
          (unless (equalp normalized (write-wasm module))
            (error "~A line ~D re-encoding mismatch" path line))))
      (if normalized :valid :invalid))))

(defun check-suite (suite)
  (let ((files (spec-fixture-files :suite suite))
        (valid 0) (invalid 0) (malformed 0))
    (dolist (path files)
      (dolist (command (read-wast path))
        ;; Include binary literals verbatim, including malformed inputs.
        ;; Use the reference writer to turn parsed text modules into bytes.
        (let ((bytes (case (wast-command-module-form command)
                       (:binary (wast-command-module-source command))
                       (:text (write-wasm (wast-command-module command))))))
          (when bytes
            (ecase (compare-binary bytes path (wast-command-line command))
              (:valid (incf valid))
              (:invalid (incf invalid))
              (:malformed (incf malformed)))))))
    (assert (and (plusp valid) (plusp invalid) (plusp malformed)))
    (format t "~A ~D files. Matched ~D valid modules, ~D validation errors and ~D binary errors.~%"
            suite (length files) valid invalid malformed)))

(mapc #'check-suite '(:wg-2.0 :wg-3.0))
