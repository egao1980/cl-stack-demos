;;;; Instrument a disposable image, separate from the timed scripts.
(require :asdf)
(asdf:load-system "wasm-backend-lisp")

(defpackage #:harness-demos-wasm/check-decode (:use #:cl))
(in-package #:harness-demos-wasm/check-decode)

(defvar *nodes* 0)
(defvar *expansions* nil)

(defmethod initialize-instance :before ((node stack-wasm:instruction) &rest args)
  (declare (ignore args))
  (incf *nodes*))

(defmethod stack-wasm:func-body :before ((fn stack-wasm:func))
  ;; FUNC-CODE may ask for the ordinary NIL body of an empty function.
  ;; Disable this counter during that classification to avoid recursion.
  (when (and *expansions* (let ((*expansions* nil)) (stack-wasm:func-code fn)))
    (incf *expansions*)))

(defun count-body (body)
  (loop for node in body
        sum (+ 1 (count-body (stack-wasm:instruction-body node))
               (count-body (stack-wasm:instruction-else node)))))

(defun reference (file)
  (let* ((*nodes* 0)
         (raw (stack-wasm:read-wasm file))
         (created *nodes*)
         (body-count (loop for fn in (stack-wasm:module-funcs raw)
                           sum (count-body (stack-wasm:func-body fn)))))
    (assert (>= created body-count))
    (stack-wasm:validate-module raw)
    (values (stack-wasm:write-wasm raw) body-count (- created body-count))))

(defun check-sharing (decoded prepared expected)
  "Compare reader and engine storage by identity, including both arms of IF."
  (let ((arms 0) (positions 0)
        (sources (stack-wasm:module-funcs decoded))
        (targets (stack-wasm:module-funcs prepared)))
    (labels ((visit (a b)
               (assert (eq a b))
               (when a
                 (incf arms)
                 (let ((tags (stack-wasm:compact-arm-tags a))
                       (operands (stack-wasm:compact-arm-operands a)))
                   (assert (eq tags (stack-wasm:compact-arm-tags b)))
                   (assert (eq operands (stack-wasm:compact-arm-operands b)))
                   (incf positions (length tags))
                   (dotimes (i (length tags))
                     (when (logbitp 14 (aref tags i))
                       (let ((left (svref operands i))
                             (right (svref (stack-wasm:compact-arm-operands b) i)))
                         (visit (stack-wasm:compact-extra-body left)
                                (stack-wasm:compact-extra-body right))
                         (visit (stack-wasm:compact-extra-else left)
                                (stack-wasm:compact-extra-else right)))))))))
      (assert (= (length sources) (length targets)))
      (mapc (lambda (source target)
              (visit (stack-wasm:func-code source) (stack-wasm:func-code target)))
            sources targets))
    (assert (= expected positions))
    (format t "Shared ~D nonempty arms covering ~D positions in ~D functions.~%"
            arms positions (length sources))))

(defun check-file (file)
  (multiple-value-bind (expected bodies other) (reference file)
    (let* ((*nodes* 0)
           (*expansions* 0)
           (direct (stack-wasm:read-wasm file :compact t))
           (loaded *nodes*)
           (ready (wasm-backend-lisp:compact-module direct)))
      ;; Initializers and segment expressions keep their ordinary representation.
      (assert (= loaded other))
      (assert (eq direct (stack-wasm:validate-module direct)))
      (assert (eq ready (stack-wasm:validate-module ready)))
      (check-sharing direct ready bodies)
      (assert (zerop *expansions*))
      (assert (= loaded *nodes*))
      (format t "~A skipped ~D function instructions, kept ~D other nodes. No body expansions or new validation nodes.~%"
              (file-namestring file) bodies loaded)
      (dolist (module (list direct ready))
        (assert (equalp expected (stack-wasm:write-wasm module))))
      (format t "Both representations matched all ~D normalized bytes.~%" (length expected)))))

(let ((file (or (uiop:getenv "DECODE_WASM") (error "Set DECODE_WASM"))))
  (check-file (pathname file)))
