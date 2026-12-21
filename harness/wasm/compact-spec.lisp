;;;; Run the protocol's frozen core suites explicitly on the compact tier.
(require :asdf)
(asdf:load-system "wasm-backend-lisp")
(asdf:load-system "wasm-protocol/conformance")

(defpackage #:harness-demos-wasm/compact-spec
  (:use #:cl #:wasm-protocol/conformance))
(in-package #:harness-demos-wasm/compact-spec)

(defun check-suite (suite)
  (let ((files (spec-fixture-files :suite suite))
        (total 0)
        (direct 0))
    (assert files)
    (dolist (path files)
      (let* ((engine (make-instance 'wasm-backend-lisp:lisp-engine
                                    :execution-tier :compact :fuel 100000000))
             (report (run-wast path engine)))
        (unless (and (wast-report-kinds report) (zerop (length (wast-report-failures report))))
          (error "Failure in ~A, first failed command ~S"
                 path (first (coerce (wast-report-failures report) 'list))))
        (dolist (kind (wast-report-kinds report))
          (assert (= (wast-report-passed report kind) (wast-report-total report kind)))
          (incf total (wast-report-total report kind)))
        (incf direct (getf (wasm-backend-lisp:execution-statistics engine) :compact-dispatches))))
    (assert (plusp direct))
    (format t "~A passed ~D files, ~D commands, ~D direct dispatches.~%"
            suite (length files) total direct)))

(format t "Compact tier on wasm-backend-lisp ~A, wasm-protocol ~A~%"
        (asdf:component-version (asdf:find-system "wasm-backend-lisp"))
        (asdf:component-version (asdf:find-system "wasm-protocol")))
(mapc #'check-suite '(:wg-2.0 :wg-3.0))
