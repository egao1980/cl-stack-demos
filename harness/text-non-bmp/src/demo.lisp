(in-package #:harness-demos-text-non-bmp)

;;; Source is ASCII only: ABCL 1.9.2 misreads a 4-octet UTF-8 sequence in a
;;; source file, so non-BMP text is built with ENC:CODE-POINT-STRING.

(defvar *mismatches* 0)

(defun octets (&rest bytes)
  (coerce bytes '(vector (unsigned-byte 8))))

(defun hex (octets)
  (format nil "~{~2,'0X~^ ~}" (coerce octets 'list)))

(defun cps (string)
  (format nil "~{U+~4,'0X~^ ~}" (enc:string-code-points string)))

(defun check (label got expect)
  (format t "~&  ~a~%    => ~a~%" label got)
  (unless (equalp got expect)
    (incf *mismatches*)
    (format t "    !! expected ~a~%" expect)))

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defparameter *samples*
  ;; code point, then octets per codec (Python 3 str.encode)
  '((#x1D11E "MUSICAL SYMBOL G CLEF"
     (:utf-8 #xF0 #x9D #x84 #x9E) (:utf-16le #x34 #xD8 #x1E #xDD)
     (:utf-16be #xD8 #x34 #xDD #x1E) (:utf-32le #x1E #xD1 #x01 #x00)
     (:gb18030 #x94 #x32 #xBE #x34))
    (#x1F600 "GRINNING FACE"
     (:utf-8 #xF0 #x9F #x98 #x80) (:utf-16le #x3D #xD8 #x00 #xDE)
     (:utf-16be #xD8 #x3D #xDE #x00) (:utf-32le #x00 #xF6 #x01 #x00)
     (:gb18030 #x94 #x39 #xFC #x36))))

(defun demo-host ()
  (section "1. This Lisp")
  (format t "~&  ~a ~a, char-code-limit #x~X~%"
          (lisp-implementation-type) (lisp-implementation-version) char-code-limit)
  (let ((s (enc:code-point-string #x1F600)))
    (format t "  (code-point-string #x1F600): ~D character~:P, char codes ~{#x~X~^ ~}~%"
            (length s) (map 'list #'char-code s))
    (check "string-code-points sees one code point" (cps s) "U+1F600")))

(defun demo-codecs ()
  (section "2. Decode, then encode back, per codec")
  (loop for (code name . rows) in *samples*
        for string = (enc:code-point-string code)
        do (format t "~&  U+~X ~a~%" code name)
           (loop for (encoding . bytes) in rows
                 for in = (apply #'octets bytes)
                 for text = (enc:decode in :encoding encoding)
                 for out = (enc:encode text :encoding encoding)
                 do (format t "    ~10a ~a -> ~a -> ~a~%" encoding (hex in) (cps text) (hex out))
                    (unless (and (equalp in out) (string= text string))
                      (incf *mismatches*)
                      (format t "    !! round trip changed the octets~%")))))

(defun demo-bom-and-decoders ()
  (section "3. BOM forms, UTF-8 decoders, percent and HTML")
  (let ((s (concatenate 'string "a" (enc:code-point-string #x1F600) "b")))
    (check ":utf-16 output (BOM, native order)" (hex (enc:encode s :encoding :utf-16))
           "FF FE 61 00 3D D8 00 DE 62 00")
    (check ":utf-32 decode without BOM reads big-endian"
           (cps (enc:decode (octets 0 1 #xD1 #x1E) :encoding :utf-32)) "U+1D11E")
    (check "decode-utf-8-strict" (cps (enc:decode-utf-8-strict (octets #xF4 #x8F #xBF #xBF)))
           "U+10FFFF")
    (let* ((decoder (enc:make-utf-8-decoder))
           (a (enc:utf-8-decoder-feed decoder (octets #x61 #xF0 #x9F)))
           (b (enc:utf-8-decoder-feed decoder (octets #x98 #x80 #x62) :final t)))
      (check "incremental decoder, sequence cut between chunks"
             (cps (concatenate 'string a b)) (cps s)))
    (check "percent-decode" (cps (enc:percent-decode "a%F0%9F%98%80b")) (cps s))
    (check "percent-encode" (enc:percent-encode s) "a%F0%9F%98%80b")
    (check "HTML &#x1D11E; and &Afr;"
           (cps (enc:decode "&#x1D11E;&Afr;" :encoding :html)) "U+1D11E U+1D504")))

(defun demo-errors ()
  (section "4. Failure paths")
  (let ((s (enc:code-point-string #x1F600)))
    (check "Shift_JIS has no U+1F600: ENCODING-TRANSCODE-ERROR"
           (handler-case (enc:encode s :encoding :shift_jis)
             (enc:encoding-transcode-error (c) (type-of c)))
           'enc:encoding-transcode-error)
    (check "a lone high surrogate in UTF-16LE input: ENCODING-TRANSCODE-ERROR"
           (handler-case (enc:decode (octets #x3D #xD8 #x61 #x00) :encoding :utf-16le)
             (enc:encoding-transcode-error (c) (type-of c)))
           'enc:encoding-transcode-error)
    (check "unknown encoding :utf-17, USE-VALUE restart picks :utf-16le"
           (hex (handler-bind ((enc:encoding-unknown-encoding
                                 (lambda (c)
                                   (format t "    condition: ~a~%" c)
                                   (use-value :utf-16le c))))
                  (enc:encode s :encoding :utf-17)))
           "3D D8 00 DE")))

(defun run-demos ()
  (setf *mismatches* 0)
  (format t "encoding-protocol ~a~%" (asdf:component-version (asdf:find-system "encoding-protocol")))
  (demo-host)
  (demo-codecs)
  (demo-bom-and-decoders)
  (demo-errors)
  (format t "~&~%mismatches: ~D~%" *mismatches*)
  (zerop *mismatches*))
