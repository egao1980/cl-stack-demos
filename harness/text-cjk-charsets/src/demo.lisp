(in-package #:harness-demos-text-cjk-charsets)

;;; Expected octets come from Python 3.12: str.encode(codec) / bytes.decode(codec).

(defvar *mismatches* 0)

(defun hex (octets)
  (format nil "~{~2,'0X~^ ~}" (coerce octets 'list)))

(defun u (&rest codes)
  (map 'string #'code-char codes))

(defun cps (string)
  (format nil "~{U+~4,'0X~^ ~}" (map 'list #'char-code string)))

(defun check (label got expect)
  (format t "~&  ~a~%    => ~a~%" label got)
  (unless (equalp got expect)
    (incf *mismatches*)
    (format t "    !! expected ~a~%" expect)))

(defun section (title)
  (format t "~&~%~a~%" title))

(defun try-encode (text encoding)
  "Octets as hex, or the condition's type when ENCODING cannot hold TEXT."
  (handler-case (hex (enc:encode text :encoding encoding))
    (enc:encoding-transcode-error (c) (type-of c))))

(defun demo-on-demand ()
  (section "1. Charsets load on first use (auto-load off: the LOAD-CHARSET-SYSTEM restart)")
  (let ((enc:*auto-load-charsets* nil))
    (check "\"cp932\" before its system is loaded, restart LOAD-CHARSET-SYSTEM"
           (hex (handler-bind ((enc:encoding-unknown-encoding
                                 (lambda (c)
                                   (format t "    condition: ~a~%    restarts: ~{~a~^, ~}~%"
                                           c (mapcar #'restart-name (compute-restarts c)))
                                   (invoke-restart 'enc:load-charset-system))))
                  (enc:encode (u #x2460) :encoding "cp932")))
           "87 40")))

(defparameter *names*
  '(("Shift_JIS" . :shift-jis) ("sjis" . :shift-jis) ("windows-31j" . :cp932)
    ("MS932" . :cp932) ("EUC-JP" . :euc-jp) ("ujis" . :euc-jp)
    ("GB2312" . :gb2312) ("EUC-CN" . :gb2312) ("GBK" . :gbk) ("cp936" . :gbk)))

(defun demo-names ()
  (section "2. One encoding per Python codec")
  (loop for (name . keyword) in *names*
        do (check (format nil "find-encoding ~s" name) (enc:find-encoding name) keyword)))

(defparameter *encodes*
  ;; text, encoding, Python's octets (or the error)
  (list (list (u #x301C) :shift-jis "81 60")
        (list (u #xFF5E) :shift-jis 'enc:encoding-transcode-error)
        (list (u #xFF5E) :cp932 "81 60")
        (list (u #x2460) :shift-jis 'enc:encoding-transcode-error)
        (list (u #x2460) :cp932 "87 40")
        (list (u #xFF71) :shift-jis "B1")
        (list (u #xFF71) :euc-jp "8E B1")
        (list (u #x65E5 #x672C) :euc-jp "C6 FC CB DC")
        (list (u #xE9) :euc-jp "8F AB B1")
        (list (u #x4E2D #x6587) :gb2312 "D6 D0 CE C4")
        (list (u #x6E2C) :gb2312 'enc:encoding-transcode-error)
        (list (u #x6E2C) :gbk "9C 79")))

(defun demo-codecs ()
  (section "3. Octets equal Python's (encode, then decode 81 60)")
  (loop for (text encoding expect) in *encodes*
        do (check (format nil "~a ~(~s~)" (cps text) encoding)
                  (try-encode text encoding) expect))
  (check "81 60 as :shift-jis (Python: U+301C)"
         (cps (enc:decode (coerce #(#x81 #x60) '(vector (unsigned-byte 8))) :encoding :shift-jis))
         "U+301C")
  (check "81 60 as :cp932 (Python: U+FF5E)"
         (cps (enc:decode (coerce #(#x81 #x60) '(vector (unsigned-byte 8))) :encoding :cp932))
         "U+FF5E"))

(defun demo-mail-labels ()
  (section "4. Mail labels: mime-protocol reads shift_jis as CP932, gb2312 as GBK")
  (check "(mime:charset-superset :shift-jis)" (mime:charset-superset :shift-jis) :cp932)
  (check "(mime:charset-superset :gb2312)" (mime:charset-superset :gb2312) :gbk)
  (check "=?shift_jis?q?=87=40=81=60?="
         (cps (mime:decode-header-text "=?shift_jis?q?=87=40=81=60?=")) "U+2460 U+FF5E")
  (check "=?gb2312?q?=9C=79?="
         (cps (mime:decode-header-text "=?gb2312?q?=9C=79?=")) "U+6E2C"))

(defun demo-errors ()
  (section "5. Failure path: strict Shift_JIS refuses U+2460, the caller falls back to CP932")
  (let ((text (u #x65E5 #x2460)))
    (check "encode U+65E5 U+2460 as :shift-jis, on ENCODING-TRANSCODE-ERROR use :cp932"
           (hex (handler-case (enc:encode text :encoding :shift-jis)
                  (enc:encoding-transcode-error (c)
                    (format t "    condition: ~a~%" c)
                    (enc:encode text :encoding :cp932))))
           "93 FA 87 40")
    (check "decode a truncated EUC-JP JIS X 0212 sequence (8F AB)"
           (handler-case (enc:decode (coerce #(#x8F #xAB) '(vector (unsigned-byte 8))) :encoding :euc-jp)
             (enc:encoding-transcode-error (c) (type-of c)))
           'enc:encoding-transcode-error)))

(defun run-demos ()
  (setf *mismatches* 0)
  (format t "encoding-protocol ~a, mime-protocol ~a~%"
          (asdf:component-version (asdf:find-system "encoding-protocol"))
          (asdf:component-version (asdf:find-system "mime-protocol")))
  (demo-on-demand)
  (demo-names)
  (demo-codecs)
  (demo-mail-labels)
  (demo-errors)
  (format t "~&~%mismatches: ~D~%" *mismatches*)
  (zerop *mismatches*))
