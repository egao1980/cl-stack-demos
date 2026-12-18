(in-package #:harness-demos-http-codecs)

(defun decode-note (body)
  (encoding-protocol:decode-octets body :encoding :utf-8))

(defun run-demos ()
  "Round-trip a UTF-8 note in memory, then remove its codec."
  (let ((alias "Application/X-Note-V1; charset=UTF-8"))
    (http-protocol:register-data-codec
     :demo-note :encoder #'identity :decoder #'decode-note
     :media-types '("application/x-note" "application/x-note-v1"))
    (unwind-protect
         (multiple-value-bind (body content-type size)
             (http-protocol:encode-http-data "café" :demo-note nil)
           (assert (string= content-type "application/x-note"))
           (assert (= size 5))
           (format t "~&Media type ~A (~D bytes)~%" content-type size)
           (flet ((read-note ()
                    (http-protocol:decode-http-data body :auto alias)))
             (http:with-data-codec (:demo-note :decoder #'length)
               (assert (= (read-note) size))
               (format t "Temporary decoder returned ~D~%" size))
             (let ((note (read-note)))
               (assert (string= note "café"))
               (format t "Registered decoder returned ~S~%" note))))
      (http-protocol:unregister-data-codec :demo-note))
    (assert (eq :octets (http-protocol:infer-decode-data-type alias)))
    (format t "After removal the alias falls back to octets.~%")
    t))
