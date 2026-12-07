(in-package #:harness-demos-private-dns)

;;;; The demo PKI, made at run time with crypto-protocol (Ironclad backend):
;;;; a demo CA, the server certificate for dns.test, a client certificate for
;;;; mutual TLS, and a rogue CA with its own dns.test certificate. PEM files
;;;; go to <tmp>/.

(defvar *server-pin* nil "SPKI pin of server.pem.")
(defvar *rogue-pin* nil "SPKI pin of rogue.pem (another key).")

(defun issue (ca ca-key subject sans eku)
  "A leaf for SUBJECT signed by CA → (values certificate private-key)."
  (let ((k (cp:generate-key-pair :ec :curve :p-256)))
    (values (cp:make-certificate :subject `(("O" . "private-dns demo") ("CN" . ,subject))
                                 :issuer ca
                                 :public-key (cp:private-key-public-key k)
                                 :signing-key ca-key
                                 :subject-alt-names sans
                                 :key-usage '(:digital-signature)
                                 :extended-key-usage eku
                                 :days 2)
            k)))

(defun make-ca (cn)
  (let ((k (cp:generate-key-pair :ec :curve :p-256)))
    (values (cp:make-self-signed-certificate k :subject `(("O" . "private-dns demo") ("CN" . ,cn))
                                               :ca t :path-length 0
                                               :key-usage '(:key-cert-sign :crl-sign :digital-signature)
                                               :days 2)
            k)))

(defun write-pair (name cert key)
  (save (format nil "~a.pem" name) (cp:encode-certificate cert))
  (save (format nil "~a-key.pem" name) (cp:encode-private-key key)))

(defun make-pki ()
  "Write ca.pem, server.pem / server-key.pem, client.pem / client-key.pem,
rogue-ca.pem, rogue.pem / rogue-key.pem. → a list of description lines."
  (multiple-value-bind (ca ca-key) (make-ca "private-dns demo CA")
    (multiple-value-bind (rogue-ca rogue-ca-key) (make-ca "rogue CA")
      (save "ca.pem" (cp:encode-certificate ca))
      (save "rogue-ca.pem" (cp:encode-certificate rogue-ca))
      (multiple-value-call #'write-pair "server"
        (issue ca ca-key "dns.test" '((:dns "dns.test") (:ip "127.0.0.1")) '(:server-auth)))
      (multiple-value-call #'write-pair "client"
        (issue ca ca-key "laptop-17" '((:dns "laptop-17.corp.test")) '(:client-auth)))
      (multiple-value-call #'write-pair "rogue"
        (issue rogue-ca rogue-ca-key "dns.test" '((:dns "dns.test") (:ip "127.0.0.1"))
               '(:server-auth)))
      (setf *server-pin* (doh:spki-pin (pathname (tmp-file "server.pem")))
            *rogue-pin* (doh:spki-pin (pathname (tmp-file "rogue.pem"))))
      (list (format nil "ca.pem         ~a" ca)
            (format nil "server.pem     dns.test, SAN dns.test + 127.0.0.1, signed by the demo CA")
            (format nil "client.pem     laptop-17 (client-auth), signed by the demo CA")
            (format nil "rogue.pem      dns.test again, signed by ~a" rogue-ca)))))

(defun openssl-pin (pem)
  "The SPKI pin of PEM by the openssl CLI pipeline from the READMEs."
  (multiple-value-bind (code out)
      (proc:run (list "sh" "-c"
                      (format nil "openssl x509 -in '~a' -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64"
                              pem))
                :output :string :error-output :string :timeout 30)
    (and (eql code 0) (string-trim '(#\Newline #\Space) out))))
