(defsystem "harness-test-heap"
  :description "Check the SBCL heap requested by this project"
  :version "0.1.0"
  :license "MIT"
  :properties (:cl-repo (:test (:dynamic-space-size "768MB")))
  :perform (test-op (operation system)
             (declare (ignore operation system))
             #+sbcl
             (let ((bytes (sb-ext:dynamic-space-size)))
               (assert (= bytes (* 768 1024 1024)))
               (format t "~&[ok] SBCL test heap is ~D bytes (768 MB)~%" bytes))
             #-sbcl (error "Run this demo on SBCL.")))
