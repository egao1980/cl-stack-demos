;;;; cl-stack-oauth2 0.4.0: ID tokens checked against a JWKS fetched from a
;;;; loopback JWKS endpoint (an in-process http-protocol backend: nothing leaves
;;;; the process). Tokens and JWKS: fixtures/oidc-nimbus.json, made by Nimbus
;;;; JOSE+JWT 10.6 (cl-stack-oauth2 tests/fixtures/java/run.sh).

(in-package #:harness-demos-jwk)

(defclass jwks-endpoint (http-protocol:http-backend)
  ((body :initarg :body :accessor endpoint-body)
   (status :initform 200 :accessor endpoint-status)
   (gets :initform 0 :accessor endpoint-gets))
  (:default-initargs :name "jwks-endpoint")
  (:documentation "Loopback JWKS endpoint: answers every GET with BODY and STATUS."))

(defmethod http-protocol:send ((endpoint jwks-endpoint) client request &key)
  (declare (ignore client))
  (incf (endpoint-gets endpoint))
  (make-instance 'http-protocol:http-response
                 :status (endpoint-status endpoint)
                 :headers (let ((h (make-hash-table :test #'equal)))
                            (setf (gethash "content-type" h) "application/json")
                            h)
                 :body (enc:encode (endpoint-body endpoint))
                 :url (http-protocol:http-request-url request)))

(defparameter +jwks-url+ "http://127.0.0.1:8443/jwks")

(defvar *gold* nil)

(defun gold ()
  (or *gold* (setf *gold* (json:decode (read-text (fixture "oidc-nimbus.json"))))))

(defun gold-token (name)
  (gethash "token" (find name (gethash "cases" (gold))
                         :key (lambda (c) (gethash "name" c)) :test #'string=)))

(defun validate (token cache)
  (oauth2:validate-id-token token :jwks cache
                                  :algorithms '("RS256" "PS256" "ES256" "EdDSA" "HS256")
                                  :issuer "https://idp.example" :audience "app" :nonce "n1"
                                  :now (gethash "now" (gold))))

(defun header-of (token)
  (nth-value 1 (cl-stack-jwt:inspect-token token)))

(defun jwks-text ()
  (json:encode (gethash "jwks" (gold))))

(defun demo-oidc ()
  (let* ((jwks (jwks-text))
         (endpoint (make-instance 'jwks-endpoint :body jwks)))
    (http-protocol:with-http-backend (endpoint)
      (let ((cache (oauth2:make-jwks-cache :uri +jwks-url+)))
        (out "  JWKS at ~a: ~d keys, ~d octets~%" +jwks-url+
             (length (gethash "keys" (gethash "jwks" (gold)))) (length jwks))
        (dolist (name '("rs256-kid" "es256-kid" "eddsa-kid" "rs256-no-kid"))
          (let* ((token (gold-token name))
                 (h (header-of token))
                 (claims (validate token cache)))
            (out "  ~22a alg ~6a kid ~8s → sub ~s~%" name
                 (cdr (assoc "alg" h :test #'string=))
                 (cdr (assoc "kid" h :test #'string=))
                 (cdr (assoc "sub" claims :test #'string=)))
            (check (cdr (assoc "sub" claims :test #'string=)) "user" name)))
        (out "  GETs so far: ~d (fetched once, then cached)~%" (endpoint-gets endpoint))
        (check (endpoint-gets endpoint) 1 "one GET")
        (out "~%  Refused (no key fits the token's alg / kid, or a bad signature):~%")
        (dolist (name '("rs256-kid-of-ec-key" "rs256-enc-key" "ps256-key-alg-rs256"
                        "es256-p384-key" "hs256-public-key-as-secret" "rs256-wrong-signer"))
          (let* ((token (gold-token name))
                 (h (header-of token))
                 (alg (cdr (assoc "alg" h :test #'string=)))
                 (kid (cdr (assoc "kid" h :test #'string=)))
                 (fits (mapcar #'car (oauth2:jwks-cache-select cache alg :kid kid))))
            (check (handler-case (progn (validate token cache) :accepted)
                     (oauth2:oidc-id-token-error (c)
                       (out "  ~26a keys that fit: ~s~%    ~a~%" name fits c)
                       :refused))
                   :refused name)))
        (out "~%  Unknown kid twice, set fetched under 30 s ago: no GET (rate limit)~%")
        (dotimes (i 2)
          (check (handler-case (progn (validate (gold-token "rs256-unknown-kid") cache) :accepted)
                   (oauth2:oidc-id-token-error (c) (out "    ~a~%" c) :refused))
                 :refused "unknown kid"))
        (out "  GETs: ~d~%" (endpoint-gets endpoint))
        (progn
          (check (endpoint-gets endpoint) 1 "rate-limited refetch")
          (out "~%  Same with :min-refresh 0: one GET per unknown kid~%")
          (let ((eager (oauth2:make-jwks-cache :uri +jwks-url+ :min-refresh 0))
                (before (endpoint-gets endpoint)))
            (validate (gold-token "rs256-kid") eager)
            (handler-case (validate (gold-token "rs256-unknown-kid") eager)
              (oauth2:oidc-id-token-error (c) (out "    ~a~%" c)))
            (out "  GETs: ~d (first use, then the unknown kid)~%" (- (endpoint-gets endpoint) before))
            (check (- (endpoint-gets endpoint) before) 2 "refetch on unknown kid")))))))

(defun demo-oidc-outage ()
  "The endpoint fails while the cache holds keys: OIDC-JWKS-ERROR, and the
USE-CACHED-KEYS restart verifies with the cached set."
  (let* ((jwks (jwks-text))
         (endpoint (make-instance 'jwks-endpoint :body jwks)))
    (http-protocol:with-http-backend (endpoint)
      (let ((cache (oauth2:make-jwks-cache :uri +jwks-url+ :max-age 0 :min-refresh 0)))
        (oauth2:fetch-jwks +jwks-url+ :cache cache)
        (setf (endpoint-status endpoint) 503)
        (check (handler-case (validate (gold-token "rs256-kid") cache)
                 (oauth2:oidc-jwks-error (c) (out "  endpoint down: ~a~%" c) :error))
               :error "503 without a handler")
        (let ((claims (handler-bind ((oauth2:oidc-jwks-error
                                       (lambda (c)
                                         (declare (ignore c))
                                         (out "  handler: invoke USE-CACHED-KEYS~%")
                                         (invoke-restart 'oauth2:use-cached-keys))))
                        (validate (gold-token "rs256-kid") cache))))
          (out "  verified with the cached keys → sub ~s~%"
               (cdr (assoc "sub" claims :test #'string=)))
          (check (cdr (assoc "sub" claims :test #'string=)) "user" "use-cached-keys")))
      (setf (endpoint-status endpoint) 200)
      (check (handler-case (oauth2:fetch-jwks +jwks-url+
                                              :cache (oauth2:make-jwks-cache :max-bytes 1000))
               (oauth2:oidc-jwks-error (c) (out "  size cap: ~a~%" c) :capped))
             :capped "max-bytes")
      (check (handler-case (oauth2:fetch-jwks "http://idp.example/jwks")
               (oauth2:oidc-jwks-error (c) (out "  plain http: ~a~%" c) :refused))
             :refused "http off loopback"))))
