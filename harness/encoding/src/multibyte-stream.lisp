(in-package #:harness-demos-encoding)

(defun %stream-octets (encoding line-end writer)
  "Run WRITER on a text stream over a temporary file; return the octets."
  (uiop:with-temporary-file (:pathname path :type "bin")
    (with-open-file (out path :direction :output :element-type '(unsigned-byte 8)
                              :if-exists :supersede)
      (let ((s (stack-encoding:make-text-stream out :encoding encoding
                                                    :line-end line-end)))
        (funcall writer s)
        (finish-output s)))
    (%file-octets path)))

(defun %read-back (octets encoding line-end reader)
  "Run READER on a text stream over OCTETS (written to a temporary file)."
  (uiop:with-temporary-file (:pathname path :type "bin")
    (with-open-file (out path :direction :output :element-type '(unsigned-byte 8)
                              :if-exists :supersede)
      (write-sequence octets out))
    (with-open-file (in path :element-type '(unsigned-byte 8))
      (funcall reader (stack-encoding:make-text-stream in :encoding encoding
                                                          :line-end line-end)))))

(defun demo-multibyte-stream ()
  "Child-process style output in GB18030, Big5, Shift_JIS and UTF-16LE."
  ;; GB18030 lines with CR LF, as a Windows child in a zh_CN.GB18030 locale.
  (let* ((lines '("构建: 完成" "警告: 𠀀 not in GBK"))
         (octets (%stream-octets :gb18030 :crlf
                                 (lambda (s) (dolist (l lines) (write-line l s))))))
    (assert (equalp octets (stack-encoding:encode
                            (format nil "~{~A~C~C~}"
                                    (loop for l in lines
                                          append (list l #\Return #\Newline)))
                            :encoding :gb18030)))
    (format t "~&GB18030 wire (~D octets): ~{~2,'0X~^ ~}~%" (length octets)
            (coerce octets 'list))
    (let ((back (%read-back octets :gb18030 :crlf
                            (lambda (s) (list (read-line s) (read-line s))))))
      (assert (equal back lines))
      (format t "~&GB18030 read-line: ~S~%" back)))
  ;; Big5: read-char takes one character's two octets; read-byte the next one.
  (let ((octets (stack-encoding:encode "中文!" :encoding :big5)))
    (%read-back octets :big5 :lf
                (lambda (s)
                  (let* ((c (read-char s))
                         (b (progn (unread-char c s) (read-byte s)))
                         (rest (progn (read-byte s) (read-line s))))
                    (assert (and (char= c #\中) (= b (aref octets 0))
                                 (string= rest "文!")))
                    (format t "~&Big5 ~{~2,'0X~^ ~}: read-char ~A, unread, read-byte ~2,'0X, rest ~S~%" (coerce octets 'list) c b rest)))))
  ;; UTF-16LE: the CR LF line end is encoded too.
  (let ((octets (%stream-octets :utf-16le :crlf (lambda (s) (write-line "ok 🎵" s)))))
    (assert (equalp (subseq octets (- (length octets) 4)) #(#x0D 0 #x0A 0)))
    (format t "~&UTF-16LE wire: ~{~2,'0X~^ ~}~%" (coerce octets 'list)))
  ;; Failure paths. Shift_JIS 81 20: the lead 81 is bad, the space is read again.
  (let ((back (%read-back (coerce #(#x61 #x81 #x20 #x62) '(vector (unsigned-byte 8)))
                          :shift_jis :lf
                          (lambda (s)
                            (handler-bind ((stack-encoding:encoding-transcode-error
                                             (lambda (c)
                                               (format t "~&Read refused: ~A~%Restart: use-value #\\?~%" c)
                                               (use-value #\? c))))
                              (read-line s))))))
    (assert (string= back "a? b"))
    (format t "~&Shift_JIS 61 81 20 62 read: ~S~%" back))
  ;; € has no Shift_JIS form: CONTINUE drops it; nothing reaches the file
  ;; before the whole write call encoded.
  (let ((octets (%stream-octets :shift_jis :lf
                                (lambda (s)
                                  (handler-bind ((stack-encoding:encoding-transcode-error
                                                   (lambda (c)
                                                     (format t "~&Write refused: ~A~%Restart: continue~%" c)
                                                     (continue c))))
                                    (write-string "5€円" s))))))
    (assert (equalp octets (stack-encoding:encode "5円" :encoding :shift_jis)))
    (format t "~&Shift_JIS wire: ~{~2,'0X~^ ~}~%" (coerce octets 'list))))
