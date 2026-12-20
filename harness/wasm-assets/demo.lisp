(defpackage #:harness-demos-wasm-assets
  (:use #:cl)
  (:export #:run-demos))

(in-package #:harness-demos-wasm-assets)

(defparameter *asset-system* "harness-demos-wasm-assets/modules")

(defun compile-wat (source output)
  (let ((module (stack-wasm:read-wat (uiop:read-file-string source))))
    (stack-wasm:validate-module module)
    (stack-wasm:write-wasm module :stream output :names nil :comments nil)))

(defun fetch-from-mirror (reference output)
  ;; The bundled module is our entire offline mirror. Verify the requested pin
  ;; over the exact bytes we will write, before returning control to ASDF.
  (let* ((bytes (asdf-wasm:module-bytes *asset-system* "minutes"))
         (hash (stack-crypto:digest bytes :backend nil))
         (pin (format nil "example.org/units@sha256:~(~{~2,'0X~}~)" (coerce hash 'list))))
    (unless (string= pin reference)
      (error "Missing blob ~A in the local mirror." reference))
    (with-open-file (out output :direction :output :if-exists :supersede
                                :element-type '(unsigned-byte 8))
      (write-sequence bytes out))))

(defun run-demos ()
  (let ((asdf-wasm:*compile-hook* #'compile-wat)
        (asdf-wasm:*compiler-id* nil)
        (asdf-wasm:*fetch-hook* #'fetch-from-mirror)
        (asdf-wasm:*allow-fetch* t))
    (asdf:load-system *asset-system* :force t)
    (let ((asdf-wasm:*allow-fetch* nil))
      (asdf:load-system *asset-system* :force t)))
  (format t "Offline reload passed.~%")
  (let ((engine (make-instance 'wasm-backend-lisp:lisp-engine)))
    (dolist (name '("minutes" "compiled" "mirrored"))
      (let* ((bytes (asdf-wasm:module-bytes *asset-system* name))
             (module (stack-wasm:read-wasm bytes))
             (instance (stack-wasm:instantiate engine module))
             (result (stack-wasm:invoke instance "seconds" '(7))))
        (assert (equal result '(420)))
        (format t "~A (~D bytes)   7 minutes = ~D seconds~%" name (length bytes) (first result)))))
  t)
