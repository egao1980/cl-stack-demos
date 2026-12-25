(in-package #:harness-demos-encoding)

(defun %octets (&rest octets)
  (coerce octets '(vector (unsigned-byte 8))))

(defun demo-bom-stream ()
  "UTF-16 / UTF-32 BOM forms on text streams, and lone surrogates on ENCODE."
  ;; A Windows tool's UTF-16 file: BOM FF FE, then little-endian, as ENCODE.
  (let ((octets (%stream-octets :utf-16 :crlf
                                (lambda (s) (write-line "résumé 🎵" s)))))
    (assert (equalp octets (stack-encoding:encode (format nil "résumé 🎵~C~C" #\Return #\Newline)
                                                  :encoding :utf-16)))
    (format t "~&UTF-16 (BOM form) wire: ~{~2,'0X~^ ~}~%" (coerce octets 'list))
    (let ((line (%read-back octets :utf-16 :crlf #'read-line)))
      (assert (string= line "résumé 🎵"))
      (format t "~&UTF-16 read-line: ~S (the BOM is not read)~%" line)))
  ;; The reader takes the order from the BOM: FE FF is big-endian.
  (let ((line (%read-back (%octets #xFE #xFF 0 #x6F 0 #x6B) :utf-16 :lf #'read-line)))
    (assert (string= line "ok"))
    (format t "~&UTF-16 FE FF 00 6F 00 6B read-line: ~S~%" line))
  ;; UTF-32 without a BOM reads big-endian, as DECODE.
  (let ((line (%read-back (%octets 0 0 0 #x68 0 0 0 #x69) :utf-32 :lf #'read-line)))
    (assert (string= line (stack-encoding:decode (%octets 0 0 0 #x68 0 0 0 #x69)
                                                 :encoding :utf-32)))
    (format t "~&UTF-32 without a BOM read-line: ~S~%" line))
  ;; Failure path: a lone surrogate has no UTF-16 form (as Python).
  (let* ((text (format nil "a~Cb" (code-char #xD800)))
         (octets (handler-bind ((stack-encoding:encoding-transcode-error
                                  (lambda (c)
                                    (format t "~&Encode refused: ~A~%Restart: use-value U+FFFD~%" c)
                                    (use-value (string (code-char #xFFFD)) c))))
                   (stack-encoding:encode text :encoding :utf-16le))))
    (assert (equalp octets (%octets #x61 0 #xFD #xFF #x62 0)))
    (format t "~&UTF-16LE wire: ~{~2,'0X~^ ~}~%" (coerce octets 'list))))
