(in-package #:harness-demos-buffer)

(defun packet-demo ()
  "Round-trip a binary payload with a one-byte length prefix."
  (let* ((payload (make-array 3 :element-type '(unsigned-byte 8)
                                :initial-contents '(0 128 255)))
         (packet (with-output-to-octets (out)
                   (write-byte (length payload) out)
                   (write-sequence payload out))))
    (assert (equalp packet #(3 0 128 255)))
    (with-input-from-octets (in packet)
      (let* ((size (read-byte in))
             (bytes (make-array size :element-type '(unsigned-byte 8))))
        (assert (= size (read-sequence bytes in)))
        (assert (equalp bytes payload))
        (assert (eq :end (read-byte in nil :end)))
        (format t "~&Packet: ~S~%Payload: ~S~%" packet bytes)))))

(defun preview (path max)
  "Print how much of the file PATH fits in a preview of MAX octets."
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (multiple-value-bind (octets cut) (read-stream-octets in :max max :on-max :truncate)
      (format t "~&Preview, at most ~D: ~D octets, ~:[complete~;cut~], ~D taken from the file~%"
              max (length octets) cut (file-position in))
      (values (length octets) cut (file-position in)))))

(defun preview-demo ()
  "Read the start of a large file, and refuse the same file where all of it is needed."
  (uiop:with-temporary-file (:stream out :pathname path :element-type '(unsigned-byte 8))
    (write-sequence (make-array 200000 :element-type '(unsigned-byte 8) :initial-element 65) out)
    :close-stream
    (assert (equal '(4096 t 4097) (multiple-value-list (preview path 4096))))
    (assert (equal '(200000 nil 200000) (multiple-value-list (preview path 200000))))
    (with-open-file (in path :element-type '(unsigned-byte 8))
      (handler-case (progn (read-stream-octets in :max 4096)
                      (error "the limit did not hold"))
        (buffer-limit-exceeded (condition)
          (format t "~&All of it, at most 4096: ~A~%" condition))))))

(defun run-demos ()
  (packet-demo)
  (preview-demo)
  (format t "CFFI in this image: ~:[no~;yes~]~%" (find-package '#:cffi))
  t)
