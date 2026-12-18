(in-package #:harness-demos-encoding)

(defun run-demos ()
  "Read a CP437 entry name and verify that writing it preserves its bytes."
  (let* ((bytes #(#x66 #x81 #x72 #x2e #x74 #x78 #x74))
         (name (stack-encoding:decode bytes :encoding :cp437))
         (encoded (stack-encoding:encode name :encoding :ibm437)))
    (assert (string= name "für.txt"))
    (assert (equalp bytes encoded))
    (format t "~&Entry name: ~A~%CP437 bytes: ~{~2,'0X~^ ~}~%"
            name (coerce encoded 'list)))
  t)
