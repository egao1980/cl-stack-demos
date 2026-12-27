(in-package #:harness-demos-mime-message-limit)

(defun write-message (path size)
  "A mail with a body of SIZE octets in the file PATH."
  (with-open-file (out path :direction :output :if-exists :supersede
                            :element-type '(unsigned-byte 8))
    (write-sequence (map '(vector (unsigned-byte 8)) #'char-code
                         (format nil "Subject: big~C~C~:*~:*~C~C" #\Return #\Newline))
                    out)
    (write-sequence (make-array size :element-type '(unsigned-byte 8) :initial-element 120) out)))

(defun read-message (path label &rest limits)
  "Parse the file PATH with LIMITS; print the size of the body, or the limit that
stopped it, and how much of the file was read. Returns :READ or :REFUSED."
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (flet ((report (control &rest arguments)
             (format t "~&~24A ~?; ~:D of ~:D octets taken from the file~%"
                     label control arguments (file-position in) (file-length in))))
      (handler-case (apply #'parse-mime in limits)
        (mime-limit-error (e)
          (report "refused, ~S ~:D" (mime-limit-error-limit e) (mime-limit-error-maximum e))
          :refused)
        (:no-error (message)
          (report "read, body of ~:D octets" (length (mime-content message)))
          :read)))))

(defun run-demos ()
  (uiop:with-temporary-file (:pathname path)
    (write-message path (* 70 1024 1024))
    (assert (eq :refused (read-message path "default (64 MiB)")))
    (assert (eq :refused (read-message path ":max-octets 1 MiB" :max-octets (* 1024 1024))))
    (assert (eq :read (read-message path ":max-octets 80 MiB" :max-octets (* 80 1024 1024)))))
  t)
