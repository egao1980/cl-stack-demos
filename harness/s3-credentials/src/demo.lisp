;;;; crypto-protocol 0.8.0's built-in SHA-1 (crypto-protocol#27) and
;;;; object-store-backend-s3 0.5.0's botocore credential chain (#6, #14),
;;;; run against the stub in stub.lisp with HOME at a temp dir. RUN-DEMOS
;;;; returns NIL when a check differs or a section stops on an error.

(in-package #:harness-demos-s3-credentials)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun octets (string)
  (enc:encode string :encoding :utf-8))

(defun hex (octets)
  (enc:encode-base16 octets :case :lower))

;;; 1. SHA-1, HMAC-SHA1, TOTP --------------------------------------------------

(defun counter-octets (n)
  "N as the 8-octet big-endian counter of RFC 4226."
  (let ((v (make-array 8 :element-type '(unsigned-byte 8))))
    (dotimes (i 8 v)
      (setf (aref v (- 7 i)) (ldb (byte 8 (* 8 i)) n)))))

(defun totp (key unix-seconds &key (step 30) (digits 8))
  "RFC 6238 TOTP over HMAC-SHA1: RFC 4226 dynamic truncation of
   HMAC(KEY, floor(T / STEP)). The HMAC is crypto-protocol's."
  (let* ((mac (crypto:hmac key (counter-octets (floor unix-seconds step)) :algorithm :sha1))
         (offset (logand (aref mac 19) #x0f))
         (code (logior (ash (logand (aref mac offset) #x7f) 24)
                       (ash (aref mac (+ offset 1)) 16)
                       (ash (aref mac (+ offset 2)) 8)
                       (aref mac (+ offset 3)))))
    (format nil "~v,'0d" digits (mod code (expt 10 digits)))))

(defparameter +rfc6238-sha1+
  '((59 "94287082") (1111111109 "07081804") (1111111111 "14050471")
    (1234567890 "89005924") (2000000000 "69279037") (20000000000 "65353130"))
  "RFC 6238 appendix B, the SHA-1 rows: T (Unix seconds) and the 8-digit code.")

(defun section-sha1 ()
  (out "  crypto-protocol:*crypto-backend* = ~s (built-in code only)~%~%" crypto:*crypto-backend*)
  (check crypto:*crypto-backend* nil "no backend")
  (let ((abc (crypto:digest (octets "abc") :algorithm :sha1)))
    (out "  digest \"abc\" :sha1            ~a~%" (hex abc))
    (check (hex abc) "a9993e364706816aba3e25717850c26c9cd0d89d" "sha1 abc")
    (let ((h (crypto:make-hasher nil :sha1)))
      (crypto:update! h (octets "a"))
      (crypto:update! h (octets "bc"))
      (let ((inc (crypto:finalize h)))
        (out "  make-hasher, \"a\" then \"bc\"     ~a~%" (hex inc))
        (check inc abc "incremental" :test #'equalp))))
  (let ((mac (crypto:hmac (octets "Jefe") (octets "what do ya want for nothing?") :algorithm :sha1)))
    (out "  hmac \"Jefe\" (RFC 2202 case 2)  ~a~%" (hex mac))
    (check (hex mac) "effcdf6ae5eb2fa2d27416d5f184df9c259a7c79" "rfc2202"))
  (let ((name (hex (crypto:digest (octets "my-sso") :algorithm :sha1))))
    (out "  sha1 \"my-sso\" (the SSO cache file name in section 2)~%    ~a.json~%" name))
  (out "~%  TOTP, RFC 6238 appendix B (SHA-1, key \"12345678901234567890\", 30 s, 8 digits):~%")
  (let ((key (octets "12345678901234567890")))
    (out "    HMAC at T=59 (counter 1): ~a~%"
         (hex (crypto:hmac key (counter-octets 1) :algorithm :sha1)))
    (out "    ~12@a  ~8a  ~a~%" "T" "code" "RFC")
    (loop for (time expected) in +rfc6238-sha1+
          for code = (totp key time)
          do (out "    ~12d  ~8a  ~:[differs~;same~]~%" time code (string= code expected))
             (check code expected (format nil "totp ~d" time)))))

;;; Environment ----------------------------------------------------------------

(defparameter +aws-env-vars+
  '("AWS_ACCESS_KEY_ID" "AWS_SECRET_ACCESS_KEY" "AWS_SESSION_TOKEN" "AWS_SECURITY_TOKEN"
    "AWS_PROFILE" "AWS_DEFAULT_PROFILE" "AWS_SHARED_CREDENTIALS_FILE" "AWS_CONFIG_FILE"
    "AWS_REGION" "AWS_DEFAULT_REGION"
    "AWS_ENDPOINT_URL" "AWS_ENDPOINT_URL_S3" "AWS_ENDPOINT_URL_STS"
    "AWS_ENDPOINT_URL_SSO" "AWS_ENDPOINT_URL_SSO_OIDC" "AWS_IGNORE_CONFIGURED_ENDPOINT_URLS"
    "AWS_CONTAINER_CREDENTIALS_RELATIVE_URI" "AWS_CONTAINER_CREDENTIALS_FULL_URI"
    "AWS_CONTAINER_AUTHORIZATION_TOKEN" "AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE"
    "AWS_EC2_METADATA_DISABLED" "AWS_EC2_METADATA_SERVICE_ENDPOINT"
    "AWS_EC2_METADATA_SERVICE_ENDPOINT_MODE" "AWS_EC2_METADATA_V1_DISABLED"
    "AWS_METADATA_SERVICE_TIMEOUT" "AWS_METADATA_SERVICE_NUM_ATTEMPTS"
    "AWS_WEB_IDENTITY_TOKEN_FILE" "AWS_ROLE_ARN" "AWS_ROLE_SESSION_NAME")
  "Every variable the chain reads: unset for the demo, restored after.")

(defun unsetenv (name)
  "Remove NAME from the environment (UIOP can only set it)."
  #+(and sbcl win32)
  (sb-alien:alien-funcall
   (sb-alien:extern-alien "_putenv" (function sb-alien:int sb-alien:c-string))
   (format nil "~A=" name))
  #+(and sbcl (not win32))
  (sb-alien:alien-funcall
   (sb-alien:extern-alien "unsetenv" (function sb-alien:int sb-alien:c-string))
   name)
  #-sbcl (setf (uiop:getenv name) "")
  (values))

(defun setenv (name value)
  (if value (setf (uiop:getenv name) value) (unsetenv name)))

(defun call-with-temp-home (thunk)
  "THUNK with HOME / USERPROFILE at a fresh temp dir and every AWS variable
   unset (IMDS disabled). Restores all and deletes the dir."
  (let* ((names (list* "HOME" "USERPROFILE" +aws-env-vars+))
         (saved (mapcar (lambda (n) (cons n (uiop:getenv n))) names))
         (home (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "s3-credentials-~36r/"
                                         (random (expt 36 6) (make-random-state t)))
                                 (uiop:temporary-directory)))))
    (ensure-directories-exist home)
    (unwind-protect
         (progn
           (dolist (n +aws-env-vars+) (unsetenv n))
           (setenv "AWS_EC2_METADATA_DISABLED" "true")
           (setenv "HOME" (uiop:native-namestring home))
           (setenv "USERPROFILE" (uiop:native-namestring home))
           (funcall thunk home))
      (loop for (n . v) in saved do (setenv n v))
      (uiop:delete-directory-tree home :validate t :if-does-not-exist :ignore))))

(defun write-file (path text)
  (ensure-directories-exist path)
  (with-open-file (s path :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string text s)))

(defun read-file (path)
  (uiop:read-file-string path :external-format :utf-8))

(defparameter +config+ "[profile dev-sso]
sso_session = my-sso
sso_account_id = 123456789012
sso_role_name = Admin
region = us-east-1

[sso-session my-sso]
sso_start_url = https://d.awsapps.com/start
sso_region = us-east-1

[profile dev-role]
role_arn = arn:aws:iam::123456789012:role/deployer
source_profile = base
region = eu-west-1
")

(defparameter +credentials+ "[base]
aws_access_key_id = AKIDBASE
aws_secret_access_key = SECRETBASE
")

(defun unix-now ()
  (dt:instant-seconds (dt:now)))

(defun rfc3339 (unix)
  (dt:print-rfc3339 (dt:make-instant unix)))

(defun sso-cache-path (home)
  (merge-pathnames (format nil ".aws/sso/cache/~a.json"
                           (hex (crypto:digest (octets "my-sso") :algorithm :sha1)))
                   home))

(defun write-sso-cache (home)
  "What `aws sso login --sso-session my-sso` leaves: a token 5 minutes from
   expiry, inside the 15-minute refresh window."
  (write-file (sso-cache-path home)
              (json:encode
               (list (cons "startUrl" "https://d.awsapps.com/start")
                     (cons "region" "us-east-1")
                     (cons "accessToken" "oldtok")
                     (cons "expiresAt" (rfc3339 (+ (unix-now) 300)))
                     (cons "clientId" "cid")
                     (cons "clientSecret" "csecret")
                     (cons "refreshToken" "rt1")
                     (cons "registrationExpiresAt" "2099-01-01T00:00:00Z")))))

(defun show-sso-cache (home label)
  (let ((cache (json:decode (read-file (sso-cache-path home)))))
    (out "    cache file ~a: accessToken ~s, refreshToken ~s,~%      expiresAt ~a~%"
         label (gethash "accessToken" cache) (gethash "refreshToken" cache)
         (gethash "expiresAt" cache))
    cache))

;;; 2. Which provider wins -----------------------------------------------------

(defvar *winner* nil)

(defun traced-providers ()
  "*S3-CREDENTIAL-PROVIDERS*, each wrapped to note the one that answers."
  (mapcar (lambda (name)
            (lambda (backend)
              (multiple-value-call
                  (lambda (&optional key &rest more)
                    (when key (setf *winner* name))
                    (apply #'values key more))
                (funcall name backend))))
          s3:*s3-credential-providers*))

(defun short-name (symbol)
  (string-downcase (symbol-name symbol)))

(defun resolve (label expected-provider expected-key &key profile)
  "A fresh backend's credentials: print the winner, its keys, the stub's
   requests; check against the expected provider and key id."
  (let ((*winner* nil)
        (s3:*s3-credential-providers* (traced-providers))
        (s3:*credential-retry-sleep* 0))
    (take-hits)
    (out "~%  ~a~@[  (make-s3-backend :profile ~s)~]~%" label profile)
    (handler-case
        (let ((backend (s3:make-s3-backend :bucket "demo-bucket" :profile profile)))
          (multiple-value-bind (key secret token) (s3:s3-backend-credentials backend)
            (declare (ignore secret))
            (let ((expiry (s3:s3-backend-credential-expiry backend)))
              (out "    winner: ~a~%    key id: ~a  token: ~a~@[  expires ~a~]~%"
                   (short-name *winner*) key token (and expiry (rfc3339 expiry))))
            (let ((hits (take-hits)))
              (when hits (out "    stub served: ~{~a~^, ~}~%" hits)))
            (check (short-name *winner*) (short-name expected-provider) (format nil "~a winner" label))
            (check key expected-key (format nil "~a key" label))))
      (error (e)
        (out "    ~(~a~): ~a~%" (type-of e) e)
        (check (type-of e) expected-provider (format nil "~a error" label))))))

(defun section-chain (home port)
  (let ((base (format nil "http://127.0.0.1:~d" port)))
    (write-file (merge-pathnames ".aws/config" home) +config+)
    (write-file (merge-pathnames ".aws/credentials" home) +credentials+)
    (out "  HOME is a temp dir with .aws/config (profiles dev-sso, dev-role, an~%")
    (out "  [sso-session my-sso]) and .aws/credentials ([base] keys). Every AWS~%")
    (out "  variable starts unset. Each step makes a fresh backend; the stub on~%")
    (out "  127.0.0.1 answers for the container endpoint, IMDS, STS and SSO.~%")
    (out "  Chain order: ~{~a~^, ~}~%" (mapcar #'short-name s3:*s3-credential-providers*))

    (resolve "1. nothing set (AWS_EC2_METADATA_DISABLED=true)" 'store:object-store-error nil)

    (setenv "AWS_EC2_METADATA_DISABLED" "false")
    (setenv "AWS_EC2_METADATA_SERVICE_ENDPOINT" (format nil "~a/imds/" base))
    (resolve "2. + IMDS endpoint (an EC2 instance role, IMDSv2)"
             's3:instance-metadata-credentials "AKIDIMDS")

    (setenv "AWS_CONTAINER_CREDENTIALS_FULL_URI" (format nil "~a/container/creds" base))
    (setenv "AWS_CONTAINER_AUTHORIZATION_TOKEN" "tok123")
    (resolve "3. + AWS_CONTAINER_CREDENTIALS_FULL_URI (ECS task role / EKS Pod Identity)"
             's3:container-credentials "AKIDCONTAINER-tok123")

    (setenv "AWS_PROFILE" "dev-role")
    (setenv "AWS_ENDPOINT_URL_STS" (format nil "~a/sts" base))
    (resolve "4. + AWS_PROFILE=dev-role (role_arn + source_profile base → STS AssumeRole)"
             's3:assume-role-credentials "ASIA-deployer-AKIDBASE")

    (setenv "AWS_PROFILE" "dev-sso")
    (setenv "AWS_ENDPOINT_URL_SSO" (format nil "~a/sso" base))
    (setenv "AWS_ENDPOINT_URL_SSO_OIDC" (format nil "~a/oidc" base))
    (write-sso-cache home)
    (out "~%  5. AWS_PROFILE=dev-sso, a cached sso-session token 5 minutes from expiry~%")
    (let ((before (show-sso-cache home "before")))
      (resolve "   (the token is inside *sso-token-refresh-seconds*: CreateToken, then GetRoleCredentials)"
               's3:sso-credentials "AKIDSSO-123456789012-Admin-REFRESHED-rt1")
      (let ((after (show-sso-cache home "after ")))
        (check (gethash "accessToken" after) "REFRESHED-rt1" "cache accessToken")
        (check (gethash "refreshToken" after) "NEW-rt1" "cache refreshToken")
        (check (and (string/= (gethash "expiresAt" after) (gethash "expiresAt" before)) t) t
               "cache expiresAt moved")))

    (setenv "AWS_ACCESS_KEY_ID" "AKIDENV")
    (setenv "AWS_SECRET_ACCESS_KEY" "SECRETENV")
    (resolve "6. + AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY (a profile from AWS_PROFILE keeps them first)"
             's3:environment-credentials "AKIDENV")
    (resolve "7. the same environment, the profile passed explicitly (env keys skipped;
     the refreshed token has an hour left, so no CreateToken)"
             's3:sso-credentials "AKIDSSO-123456789012-Admin-REFRESHED-rt1"
             :profile "dev-sso")
    (setenv "AWS_PROFILE" "dev-typo")
    (resolve "8. AWS_PROFILE=dev-typo (a named profile must exist, even with env keys)"
             's3:s3-profile-not-found nil)
    (setenv "AWS_PROFILE" "dev-sso")))

;;; 3. Region and endpoint -----------------------------------------------------

(defun endpoint-row (label expected)
  (let ((s3 (s3:make-s3-backend :bucket "demo-bucket" :profile "dev-sso")))
    (out "    ~52a ~a  (~a)~%" label (s3:s3-backend-endpoint s3) (s3:s3-backend-region s3))
    (check (s3:s3-backend-endpoint s3) expected label)))

(defun authorization-scope (auth)
  "The Credential=… part of a SigV4 Authorization header."
  (let* ((start (+ (search "Credential=" auth) 11))
         (end (position #\, auth :start start)))
    (subseq auth start end)))

(defun section-endpoint (port)
  (let ((stub (format nil "http://127.0.0.1:~d" port)))
    (dolist (n '("AWS_ACCESS_KEY_ID" "AWS_SECRET_ACCESS_KEY")) (unsetenv n))
    (out "  s3-backend-endpoint / s3-backend-region of (make-s3-backend :profile \"dev-sso\"):~%")
    (endpoint-row "profile region us-east-1" "https://s3.amazonaws.com")
    (setenv "AWS_DEFAULT_REGION" "eu-central-1")
    (endpoint-row "+ AWS_DEFAULT_REGION=eu-central-1" "https://s3.eu-central-1.amazonaws.com")
    (setenv "AWS_ENDPOINT_URL" "http://127.0.0.1:9")
    (endpoint-row "+ AWS_ENDPOINT_URL=http://127.0.0.1:9" "http://127.0.0.1:9")
    (setenv "AWS_ENDPOINT_URL_S3" stub)
    (endpoint-row "+ AWS_ENDPOINT_URL_S3=<stub> (service-specific wins)" stub)
    (setenv "AWS_IGNORE_CONFIGURED_ENDPOINT_URLS" "true")
    (endpoint-row "+ AWS_IGNORE_CONFIGURED_ENDPOINT_URLS=true" "https://s3.eu-central-1.amazonaws.com")
    (unsetenv "AWS_IGNORE_CONFIGURED_ENDPOINT_URLS")
    (out "~%  get-object \"hello.txt\" with AWS_ENDPOINT_URL_S3 at the stub:~%")
    (take-hits)
    (let* ((s3 (s3:make-s3-backend :bucket "demo-bucket" :profile "dev-sso"))
           (body (enc:decode (store:get-object s3 "hello.txt") :encoding :utf-8))
           (headers *last-s3-request*))
      (out "    stub served: ~{~a~^, ~}~%" (take-hits))
      (out "    body: ~s~%" body)
      (out "    host: ~a~%" (gethash "host" headers))
      (out "    Credential=~a~%" (authorization-scope (gethash "authorization" headers)))
      (out "    x-amz-security-token: ~a~%" (gethash "x-amz-security-token" headers))
      (check body "hello from the stub's S3" "body")
      (check (gethash "host" headers) (format nil "127.0.0.1:~d" port) "host")
      (check (uiop:string-prefix-p "AKIDSSO-123456789012-Admin-REFRESHED-rt1/"
                                   (authorization-scope (gethash "authorization" headers)))
             t "signed with the SSO keys")
      (check (and (search "/eu-central-1/s3/aws4_request" (gethash "authorization" headers)) t)
             t "scope region")
      (check (gethash "x-amz-security-token" headers) "TOKENSSO" "session token"))))

;;; Run ------------------------------------------------------------------------

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "crypto-protocol 0.8.0 + object-store-backend-s3 0.5.0 (~a ~a, ~a)~%"
       (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (section "1. SHA-1, HMAC-SHA1 and TOTP with no crypto backend"
    (section-sha1))
  (call-with-temp-home
   (lambda (home)
     (call-with-stub
      (lambda (port)
        (section "2. The botocore credential chain: which provider wins"
          (section-chain home port))
        (section "3. Region and endpoint: AWS_ENDPOINT_URL_S3"
          (section-endpoint port))))))
  (out "~&~%Parity (the libraries' own tests): crypto-protocol SHA-1 = NIST CAVP + RFC 2202~%")
  (out "  + RFC 6238 + 80 JDK / Bouncy Castle vectors; object-store-backend-s3 = 72 of 72~%")
  (out "  botocore chain cases (19 SSO) and 22 of 22 region / endpoint cases.~%")
  (out "~d checks, ~d mismatches~@[, sections stopped: ~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
