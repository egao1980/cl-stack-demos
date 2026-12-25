(in-package #:harness-demos-http-wire)

;;; Two pipelined requests on one kept-alive connection, a refused one,
;;; and a chunked response with a trailer. Octets stay in memory (requests)
;;; or in a temporary file (responses).

(defun octets (&rest lines)
  "LINES joined with CRLF as ISO-8859-1 octets."
  (map '(vector (unsigned-byte 8)) #'char-code
       (format nil "~{~A~C~C~}"
               (loop for line in lines
                     append (list line #\Return #\Linefeed)))))

(defun show (octets)
  "OCTETS as text, CR and LF made visible."
  (with-output-to-string (out)
    (loop for o across octets
          do (case o
               (13 (write-string "\\r" out))
               (10 (write-string "\\n" out) (terpri out) (write-string "    " out))
               (t (write-char (code-char o) out))))))

(defun read-body (stream headers)
  "The request body as a string, framed as HEADERS say."
  (multiple-value-bind (kind length) (hp:request-body-framing headers)
    (format t "  framing: ~S~@[ ~D~]~%" kind length)
    (let ((body (ecase kind
                  (:none nil)
                  (:length (hp:make-content-length-input-stream stream length))
                  (:chunked (hp:make-chunked-input-stream stream)))))
      (if body
          (with-output-to-string (out)
            (loop for o = (read-byte body nil) while o
                  do (write-char (code-char o) out)))
          ""))))

(defun serve-connection (wire)
  "Read every request on WIRE, a binary stream, until the peer goes away."
  (loop for n from 1
        do (multiple-value-bind (method target version headers)
               (hp:read-request-head wire)
             (unless method
               (format t "Request ~D: clean EOF, connection closed~%" n)
               (return))
             (format t "Request ~D: ~A ~A ~S~%  headers: ~S~%"
                     n method target version headers)
             (format t "  body: ~S~%" (read-body wire headers)))))

(defun demo-pipelined ()
  (format t "~&== Two requests on one connection ==~%")
  (serve-connection
   (hp:make-octet-input-stream
    (concatenate '(vector (unsigned-byte 8))
                 (octets "POST /notes HTTP/1.1"
                         "Host: example.test"
                         "Transfer-Encoding: chunked"
                         ""
                         "5" "hello"
                         "7;ext=1" ", world"
                         "0"
                         "X-Checksum: 12"
                         "")
                 (octets "PUT /notes/1 HTTP/1.1"
                         "host: example.test"
                         "Content-Length: 4"
                         "")
                 (map '(vector (unsigned-byte 8)) #'char-code "done")))))

(defun status-for (wire)
  "Read one request head from WIRE; on a refusal answer what the condition says."
  (handler-case (progn (hp:read-request-head wire :max-head-octets 64) 200)
    (hp:http-request-error (c)
      (format t "  ~(~A~): ~A~%" (type-of c) c)
      (hp:request-error-status c))))

(defun demo-refused ()
  (format t "~&== Refused heads ==~%")
  (loop for (label . lines)
          in '(("no Host" "GET / HTTP/1.1" "")
               ("obs-fold" "GET / HTTP/1.1" "Host: a" "X-Secret: one" "  two" "")
               ("HTTP/2.0 line" "GET / HTTP/2.0" "Host: a" "")
               ("head over 64 octets" "GET / HTTP/1.1" "Host: a"
                "X-Long: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ""))
        do (format t "~A:~%" label)
           (let ((status (status-for (hp:make-octet-input-stream (apply #'octets lines)))))
             (format t "  -> answer ~D~%" status)))
  (format t "Framing both Content-Length and chunked:~%")
  (handler-case (hp:request-body-framing '(("content-length" . "3")
                                           ("transfer-encoding" . "chunked")))
    (hp:bad-body-framing (c)
      (format t "  ~(~A~) -> answer ~D~%" (type-of c) (hp:request-error-status c))))
  (format t "Chunked body cut short:~%")
  (let ((body (hp:make-chunked-input-stream
               (hp:make-octet-input-stream (octets "a" "only4")))))
    (handler-case (loop while (read-byte body nil))
      (hp:bad-request-body (c)
        (format t "  ~(~A~) -> answer ~D~%" (type-of c) (hp:request-error-status c))))))

(defun file-octets (path)
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (let ((v (make-array (file-length in) :element-type '(unsigned-byte 8))))
      (read-sequence v in)
      v)))

(defun demo-response ()
  (format t "~&== Chunked response with a trailer ==~%")
  (uiop:with-temporary-file (:pathname path :keep nil)
    (with-open-file (out path :direction :output :element-type '(unsigned-byte 8)
                              :if-exists :supersede)
      (hp:write-response-head out 200 '((:content-type . "text/plain")
                                        (:transfer-encoding . "chunked")
                                        ("Trailer" . "X-Count")))
      (let ((body (hp:make-chunked-output-stream out :buffer-size 8)))
        (write-sequence (map '(vector (unsigned-byte 8)) #'char-code "chunks of eight") body)
        (setf (hp:chunked-output-stream-trailers body) '((:x-count . 15)))
        (close body)
        (format t "  connection stream still open: ~S~%" (open-stream-p out))))
    (format t "  wire:~%    ~A~%" (string-right-trim '(#\Space #\Newline) (show (file-octets path)))))
  (format t "A header value with CR LF is refused before any octet:~%")
  (uiop:with-temporary-file (:pathname path :keep nil)
    (with-open-file (out path :direction :output :element-type '(unsigned-byte 8)
                              :if-exists :supersede)
      (handler-case (hp:write-response-head
                     out 302 `((:location . ,(format nil "/a~C~CSet-Cookie: x=1"
                                                     #\Return #\Linefeed))))
        (hp:http-protocol-error (c)
          (format t "  ~(~A~): ~A~%" (type-of c) c))))
    (format t "  octets written: ~D~%" (length (file-octets path)))))

(defun run-demos ()
  (demo-pipelined)
  (demo-refused)
  (demo-response)
  t)
