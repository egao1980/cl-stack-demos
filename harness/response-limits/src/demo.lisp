(in-package #:harness-demos-response-limits)

;;; Response size limits (http-protocol 0.8.0, #96) on both client backends.
;;; Each origin is a loopback listener that answers every request with
;;; canned octets and hangs up. Inputs stay small: the largest allocation
;;; is the 20 MB a declared length costs with no limit in the way.

(defun crlf (&rest lines)
  (format nil "~{~A~C~C~}" (loop for l in lines collect l collect #\Return collect #\Newline)))

(defun octets (&rest parts)
  "PARTS (strings as Latin-1, or octet vectors) joined into one octet vector."
  (apply #'concatenate '(vector (unsigned-byte 8))
         (mapcar (lambda (p) (if (stringp p) (babel:string-to-octets p :encoding :latin-1) p))
                 parts)))

(defun read-head (stream)
  (loop with tail = 0
        for b = (read-byte stream nil nil)
        while b
        do (setf tail (logand #xffffffff (logior (ash tail 8) b)))
        until (= tail #x0d0a0d0a)))

(defun call-with-origin (response fn)
  "Call FN with the port of a loopback origin that reads each request head,
   writes RESPONSE (octets) and closes the connection."
  (let* ((server (usocket:socket-listen "127.0.0.1" 0 :reuse-address t :backlog 16
                                                      :element-type '(unsigned-byte 8)))
         (port (usocket:get-local-port server))
         (thread (bt:make-thread
                  (lambda ()
                    (ignore-errors
                     (loop (let ((c (usocket:socket-accept server)))
                             (ignore-errors
                              (let ((s (usocket:socket-stream c)))
                                (read-head s)
                                (write-sequence response s)
                                (finish-output s)))
                             (ignore-errors (usocket:socket-close c))))))
                  :name "demo origin")))
    (unwind-protect (funcall fn port)
      (ignore-errors (usocket:socket-close server))
      (ignore-errors (bt:join-thread thread)))))

(defun bytes-consed ()
  #+sbcl (sb-ext:get-bytes-consed)
  #-sbcl 0)

(defun describe-outcome (thunk &key consed)
  "Run THUNK (it returns a response) and say what came of it; CONSED: with
   the octets consed meanwhile."
  (let* ((before (bytes-consed))
         (text (handler-case
                   (let* ((res (funcall thunk))
                          (body (hp:response-body res))
                          (octets (if (streamp body)
                                      (with-open-stream (s body) (hp:slurp-octets s))
                                      body)))
                     (format nil "~D, a ~:D-octet body" (hp:response-status res) (length octets)))
                 (hp:http-response-too-large (c)
                   (format nil "HTTP-RESPONSE-TOO-LARGE ~S ~:D (~A)"
                           (hp:http-response-too-large-limit-name c)
                           (hp:http-response-too-large-limit c)
                           (hp:http-response-too-large-detail c)))
                 (error (e)
                   (format nil "~A: ~A" (type-of e)
                           (let ((s (princ-to-string e))) (subseq s 0 (min 90 (length s)))))))))
    (format nil "~A~@[ [~:D octets consed]~]" text
            (and consed #+sbcl (- (bytes-consed) before)))))

(defun get-from (backend port &key defaults want-stream)
  (let ((client (hp:make-http-client backend :defaults defaults)))
    (hp:send backend client
             (hp:make-http-request :url (format nil "http://127.0.0.1:~D/" port)
                                   :timeout 10 :want-stream want-stream))))

(defvar *backends* '())

(defun row (label response &key defaults want-stream consed)
  "One line per backend: RESPONSE from a loopback origin, client :DEFAULTS."
  (format t "~&~A~@[~%  (:defaults ~S)~]~%" label defaults)
  (call-with-origin
   response
   (lambda (port)
     (loop for (name . backend) in *backends*
           do (format t "  ~8A => ~A~%" name
                      (describe-outcome
                       (lambda () (get-from backend port :defaults defaults
                                                         :want-stream want-stream))
                       :consed consed))))))

(defun banner (title)
  (format t "~&~%~72,,,'=A~%== ~A~%~72,,,'=A~%" "" title ""))

(defun gzip-zeros (n)
  (hp:encode-content-coding :gzip (make-array n :element-type '(unsigned-byte 8)
                                                :initial-element 0)))

(defun gzip-response (body &optional (coding "gzip"))
  (octets (crlf "HTTP/1.1 200 OK" (format nil "Content-Encoding: ~A" coding)
                (format nil "Content-Length: ~D" (length body)) "Connection: close" "")
          body))

(defun demo-defaults ()
  (banner "The four limits: client :defaults keys, else the specials")
  (format t "~{~&  ~S~40T~S = ~:D~%~}"
          (list :max-response-header-octets 'hp:*max-response-header-octets* hp:*max-response-header-octets*
                :max-interim-responses 'hp:*max-interim-responses* hp:*max-interim-responses*
                :max-response-body-octets 'hp:*max-response-body-octets* hp:*max-response-body-octets*
                :max-content-codings 'hp:*max-content-codings* hp:*max-content-codings*))
  (let ((client (hp:make-http-client (cdr (first *backends*))
                                     :defaults '(:max-response-body-octets 1000
                                                 :max-content-codings nil))))
    (format t "~&  client-response-limit on a client made with (:max-response-body-octets 1000 :max-content-codings nil):~%")
    (dolist (key '(:max-response-header-octets :max-response-body-octets :max-content-codings))
      (format t "    ~S => ~S~%" key (hp:client-response-limit client key)))))

(defun demo-head ()
  (banner "An endless head: a header line that never ends")
  (let ((endless (octets "HTTP/1.1 200 OK" (string #\Return) (string #\Newline)
                         "X-Long: " (make-string 20000 :initial-element #\x))))
    (row "20,000 octets of header, then the origin hangs up" endless
         :defaults '(:max-response-header-octets 8192))
    (row "the same with the default limit (1 MiB): the head never ends" endless)))

(defun demo-declared-length ()
  (banner "A declared Content-Length: refused before it is allocated")
  (let ((liar (octets (crlf "HTTP/1.1 200 OK" "Content-Length: 20000000" "Connection: close" ""))))
    (row "Content-Length: 20000000 and no body" liar
         :defaults '(:max-response-body-octets 1000) :consed t)
    (row "the same under the default limit (1 GiB): dexador makes the 20 MB array first" liar
         :consed t)))

(defun demo-decoded ()
  (banner "A gzip bomb: 256 KiB of zeros in a few KB")
  (let* ((body (gzip-zeros (* 256 1024)))
         (response (gzip-response body)))
    (format t "~&  the gzip body is ~:D octets, under the 10,000-octet limit on the wire~%"
            (length body))
    (row "decoded under a 10,000-octet limit" response
         :defaults '(:max-response-body-octets 10000))
    (row "no limit" response :defaults '(:max-response-body-octets nil))
    (format t "~&the special is the default for a client without the key:~%")
    (let ((hp:*max-response-body-octets* 10000))
      (row "(let ((http-protocol:*max-response-body-octets* 10000)) ...)" response))))

(defun demo-codings ()
  (banner "Stacked content codings")
  (row "Content-Encoding: identity six times, default :max-content-codings 5"
       (gzip-response (octets "plain") "identity, identity, identity, identity, identity, identity")))

(defun demo-stream ()
  (banner ":want-stream t: the caller reads what it wants")
  (row "a 3,000-octet body, read as a stream under a 1000-octet body limit"
       (octets (crlf "HTTP/1.1 200 OK" "Content-Length: 3000" "Connection: close" "")
               (make-string 3000 :initial-element #\a))
       :defaults '(:max-response-body-octets 1000)
       :want-stream t))

(defun demo-recover ()
  (banner "Handling it: catch the condition, raise the limit, ask again")
  (let ((response (gzip-response (gzip-zeros (* 256 1024)))))
    (call-with-origin
     response
     (lambda (port)
       (loop for (name . backend) in *backends*
             do (let ((limit 10000))
                  (format t "~&  ~A:~%" name)
                  (loop
                    (handler-case
                        (let ((res (get-from backend port
                                             :defaults (list :max-response-body-octets limit))))
                          (format t "    limit ~:D: ~D, ~:D octets~%" limit (hp:response-status res)
                                  (length (hp:response-body res)))
                          (return))
                      (hp:http-response-too-large (c)
                        (format t "    limit ~:D: ~S over ~:D, raising it to ~:D~%"
                                limit (hp:http-response-too-large-limit-name c)
                                (hp:http-response-too-large-limit c) (* limit 100))
                        (setf limit (* limit 100)))))))))))

(defun version-of (system)
  (or (ignore-errors (asdf:component-version (asdf:find-system system))) "?"))

(defun run-demos ()
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
  (let ((*backends* (list (cons "dexador" (http-backend-dexador:make-dexador-backend))
                          (cons "async" (http-backend-async:make-async-backend)))))
    (format t "http-protocol ~A, http-backend-dexador ~A (dexador ~A), http-backend-async ~A, ~A ~A~%"
            (version-of "http-protocol") (version-of "http-backend-dexador") (version-of "dexador")
            (version-of "http-backend-async")
            (lisp-implementation-type) (lisp-implementation-version))
    ;; One request per backend first: it loads the content-coding backends.
    (call-with-origin (octets (crlf "HTTP/1.1 200 OK" "Content-Length: 2" "Connection: close" "") "ok")
                      (lambda (port)
                        (loop for (nil . backend) in *backends*
                              do (ignore-errors (get-from backend port)))))
    (demo-defaults)
    (demo-head)
    (demo-declared-length)
    (demo-decoded)
    (demo-codings)
    (demo-stream)
    (demo-recover)
    (format t "~&~%done~%")))
