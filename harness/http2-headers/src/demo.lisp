(in-package #:harness-demos-http2-headers)

(defun run-demos ()
  "Feed decoded fields to one stream without opening a network socket."
  (h2:ensure-http2-connect-classes)
  (let* ((connection (make-instance 'h2:http2-connect-connection :app #'identity))
         (stream (make-instance 'h2:http2-connect-stream :connection connection))
         (fields '(("x-tag" . "blue") ("x-id" . "7") ("x-tag" . "green"))))
    (loop for (name . value) in fields
          do (http2/core:add-header connection stream name value))
    (let ((all (h2:http2-stream-request-header-list stream))
          (latest (gethash "x-tag" (h2:http2-stream-request-headers stream))))
      (assert (equal fields all))
      (assert (equal "green" latest))
      (format t "~&Request fields in order~%")
      (loop for (name . value) in all
            do (format t "  ~a = ~a~%" name value))
      (format t "Last x-tag = ~a~%" latest))))
