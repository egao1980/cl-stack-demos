(in-package #:harness-demos-dns-system)

;;; Output and checks.

(defvar *checks* 0)
(defvar *failures* 0)

(defun section (title)
  (format t "~&~%~78,,,'=A~%== ~A~%~78,,,'=A~%" "" title ""))

(defun note (fmt &rest args)
  (format t "~&  ~?~%" fmt args))

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&  [~:[FAIL~;ok~]] ~A~%" ok label)
  ok)

(defun show (records)
  (dolist (r records)
    (note "~A" (record-text r))))

(defun texts (records)
  (mapcar #'record-data-text records))

(defun record-data-text (record)
  "The value part of RECORD-TEXT (after type)."
  (let* ((text (record-text record))
         (type (string-upcase (string (record-type record))))
         (at (search (concatenate 'string " " type " ") text)))
    (if at (subseq text (+ at (length type) 2)) text)))

;;; A resolver that answers from a script: the seam the tests use.

(defclass scripted-resolver (system-resolver)
  ((script :initarg :script :accessor script
           :documentation "List of (answer status) for system-lookup-records, used in order.")
   (calls :initform 0 :accessor calls)))

(defmethod system-lookup-records ((r scripted-resolver) name type class)
  (declare (ignore name type class))
  (incf (calls r))
  (destructuring-bind (answer status) (if (rest (script r)) (pop (script r)) (first (script r)))
    (values answer status)))

(defclass counting-resolver (system-resolver)
  ((calls :initform 0 :accessor calls)))

(defmethod system-lookup-addresses :before ((r counting-resolver) name family)
  (declare (ignore name family))
  (incf (calls r)))

(defmacro live ((label) &body body)
  "Run BODY; a DNS-ERROR (no network here) is printed, not fatal."
  `(handler-case (progn ,@body)
     (dns-error (c) (note "~A: no answer from this machine (~A: ~A)" ,label (type-of c) c))))

;;; Sections.

(defun demo-default ()
  (section "1. Loading sets *dns-resolver*")
  (note "*dns-resolver* = ~A" (type-of *dns-resolver*))
  (check "the default resolver is a system-resolver" (typep *dns-resolver* 'system-resolver))
  (check "no search list of its own: the OS applies it"
         (equal (resolver-candidate-names *dns-resolver* "host") '("host"))))

(defun demo-localhost ()
  (section "2. A and AAAA through getaddrinfo (TTL 0)")
  (let* ((r (make-system-resolver))
         (a (resolve "localhost" :a :resolver r))
         (aaaa (resolve "localhost" :aaaa :resolver r)))
    (show a)
    (show aaaa)
    (check "localhost A has 127.0.0.1" (member "127.0.0.1" (texts a) :test #'string=))
    (check "localhost AAAA has ::1" (member "::1" (texts aaaa) :test #'string=))
    (check "every TTL is 0 (getaddrinfo has none)"
           (every (lambda (x) (eql 0 (record-ttl x))) (append a aaaa)))
    (let ((addresses (resolve-addresses "localhost" :resolver r)))
      (note "resolve-addresses: ~{~A~^ ~}" (mapcar #'ip-protocol:ip-string addresses))
      (check "A before AAAA"
             (eql 0 (position "127.0.0.1" (mapcar #'ip-protocol:ip-string addresses)
                              :test #'string=))))
    (let ((response (query (make-query "localhost" :a :id 4242 :edns nil) :resolver r)))
      (note "query id 4242 → response id ~D, rcode ~A, RA ~A"
            (dns-message-id response) (dns-message-rcode response) (dns-message-ra response))
      (check "the synthesized response keeps the query id"
             (eql 4242 (dns-message-id response))))))

(defun demo-live ()
  (section "3. Other types through res_nquery (live, this machine's DNS)")
  (let ((r (make-system-resolver)))
    (live ("gmail.com MX")
      (let ((mx (resolve "gmail.com" :mx :resolver r)))
        (show (sort (copy-list mx) #'< :key #'mx-preference))
        (check "gmail.com MX: mx-records with real TTLs from the wire"
               (and mx (every (lambda (x) (typep x 'mx-record)) mx)))))
    (live ("example.com TXT")
      (let ((txt (resolve "example.com" :txt :resolver r)))
        (show txt)
        (check "example.com TXT: txt-records" (and txt (every (lambda (x) (typep x 'txt-record)) txt)))))
    (live ("example.com SOA")
      (show (resolve "example.com" :soa :resolver r)))))

(defun demo-name-error ()
  (section "4. NXDOMAIN: dns-name-error, answered with use-value")
  (let ((r (make-system-resolver)))
    (handler-case (resolve "nonexistent.invalid" :a :resolver r)
      (dns-name-error (c)
        (note "signalled ~A: ~A" (type-of c) c)
        (check "nonexistent.invalid A is a name error" t)))
    (let ((answer
            (handler-bind ((dns-name-error
                             (lambda (c)
                               (note "handler: restarts ~{~A~^ ~}"
                                     (mapcar #'restart-name (compute-restarts c)))
                               (invoke-restart 'use-value '()))))
              (resolve "nonexistent.invalid" :mx :resolver r))))
      (check "(use-value '()) makes resolve return NIL" (null answer)))))

(defun demo-retry ()
  (section "5. A timeout through the seam, answered with retry")
  (let* ((mx (make-record :mx "example.com" :ttl 60 :preference 10 :exchange "mail.example.com"))
         (r (make-instance 'scripted-resolver :script (list (list nil :again)
                                                            (list (list mx) :ok))))
         (seen nil)
         (answer (handler-bind ((dns-timeout
                                  (lambda (c)
                                    (setf seen c)
                                    (note "signalled ~A: ~A" (type-of c) c)
                                    (invoke-restart 'retry))))
                   (resolve "example.com" :mx :resolver r))))
    (show answer)
    (check "status :again signals dns-timeout" (typep seen 'dns-timeout))
    (check "retry asks the OS again and gets the answer"
           (and (= 2 (calls r)) (eql 10 (mx-preference (first answer)))))))

(defun demo-failure-and-cache ()
  (section "6. SERVFAIL, and a cache that keeps nothing from getaddrinfo")
  (let ((r (make-instance 'scripted-resolver :script (list (list nil :failure)))))
    (handler-case (resolve "example.com" :mx :resolver r)
      (dns-server-failure (c)
        (check (format nil "status :failure → ~A" (type-of c)) t))))
  (let ((r (make-instance 'counting-resolver :cache t)))
    (resolve "localhost" :a :resolver r)
    (resolve "localhost" :a :resolver r)
    (note "two resolves with :cache t → ~D getaddrinfo calls" (calls r))
    (check "TTL 0: the cache keeps no A answers" (= 2 (calls r)))))

(defun demo-native-status ()
  (section "7. native-status: OS codes to status keywords")
  (loop for (source code) in '((:h-errno 1) (:h-errno 2) (:h-errno 3) (:h-errno 4)
                               (:windows 9003) (:windows 9501) (:windows 1460) (:windows 77))
        do (note "~8A ~5D → ~A" source code (native-status source code)))
  (check "h_errno HOST_NOT_FOUND is :name-error" (eq :name-error (native-status :h-errno 1)))
  (check "an unknown code is :failure" (eq :failure (native-status :windows 77))))

(defun demo-threads ()
  (section "8. Eight threads at once")
  (let* ((r (make-system-resolver))
         (threads (loop for i below 8
                        collect (concurrency-protocol:make-thread
                                 (lambda ()
                                   (loop repeat 10
                                         count (member "127.0.0.1"
                                                       (texts (resolve "localhost" :a :resolver r))
                                                       :test #'string=)))
                                 :name (format nil "dns-system demo ~D" i))))
         (counts (mapcar (lambda (th) (concurrency-protocol:join-thread th :timeout 60)) threads)))
    (note "answers per thread: ~{~D~^ ~}" counts)
    (check "80 of 80 lookups answered" (equal counts (make-list 8 :initial-element 10)))))

(defun demo-every-type ()
  (section "9. Every record type, ABCL included (dns-backend-system 0.2.0)")
  (note "SBCL / CCL: res_nquery wire answers. ABCL: JNDI asked by type code; its text goes to")
  (note "make-record :text, its byte[] RDATA (CAA, HTTPS, SVCB) to make-record :rdata (dns-protocol 0.13.0).")
  (let ((r (make-system-resolver)))
    (live ("cloudflare.com HTTPS")
      (let ((https (resolve "cloudflare.com" :https :resolver r)))
        (show https)
        (check "cloudflare.com HTTPS: https-records with an alpn param"
               (and https (every (lambda (x) (typep x 'https-record)) https)
                    (nth-value 1 (svcb-param (first https) :alpn))))))
    (live ("google.com CAA")
      (let ((caa (resolve "google.com" :caa :resolver r)))
        (show caa)
        (check "google.com CAA (no class in dns-protocol): RFC 3597 text that reads back"
               (and caa (every (lambda (x) (equal (record-text x)
                                                  (record-text (parse-record-text (record-text x)))))
                               caa)))))
    (live ("jabber.org XMPP SRV")
      (let ((srv (resolve "_xmpp-server._tcp.jabber.org" :srv :resolver r)))
        (show srv)
        (check "SRV: srv-records" (and srv (every (lambda (x) (typep x 'srv-record)) srv)))))
    (live ("www.github.com CNAME")
      (show (resolve "www.github.com" :cname :resolver r)))
    (live ("example.com NS")
      (show (resolve "example.com" :ns :resolver r)))))

(defun run-demos ()
  (setf *checks* 0 *failures* 0)
  (format t "~&dns-backend-system ~A, dns-protocol ~A, ~A ~A on ~A~%"
          (asdf:component-version (asdf:find-system "dns-backend-system"))
          (asdf:component-version (asdf:find-system "dns-protocol"))
          (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (demo-default)
  (demo-localhost)
  (demo-live)
  (demo-name-error)
  (demo-retry)
  (demo-failure-and-cache)
  (demo-native-status)
  (demo-threads)
  (demo-every-type)
  (format t "~&~%~D checks, ~D failed~%" *checks* *failures*)
  (zerop *failures*))
