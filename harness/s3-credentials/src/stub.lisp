;;;; The local stand-in for AWS: ECS container endpoint, IMDSv2, STS, the
;;;; SSO portal, sso-oidc and one S3 object, on an http-server-protocol
;;;; server (Hunchentoot) bound to 127.0.0.1. The shapes follow
;;;; object-store-backend-s3's tests/chain-stub.lisp. Nothing leaves the
;;;; machine.

(in-package #:harness-demos-s3-credentials)

(defparameter +far-expiration+ "2099-01-01T00:00:00Z")

(defvar *hits* (list '())
  "Requests the stub served, newest first: \"METHOD /path\" strings.")

(defvar *last-s3-request* nil
  "Headers (a hash table) of the last S3 GET the stub served.")

(defun header (env name)
  (let ((headers (getf env :headers)))
    (and (hash-table-p headers) (values (gethash (string-downcase name) headers)))))

(defun body-text (env)
  (let ((in (getf env :raw-body))
        (n (getf env :content-length)))
    (if (and in n (plusp n))
        (let ((buf (make-array n :element-type '(unsigned-byte 8))))
          (read-sequence buf in)
          (enc:decode buf :encoding :utf-8))
        "")))

(defun reply (status body &optional (type "text/plain"))
  (list status (list :content-type type) (list body)))

(defun json-reply (status alist)
  (reply status (json:encode alist) "application/json"))

(defun creds-json (prefix)
  (json:encode (list (cons "Code" "Success")
                     (cons "AccessKeyId" (format nil "AKID~A" prefix))
                     (cons "SecretAccessKey" (format nil "SECRET~A" prefix))
                     (cons "Token" (format nil "TOKEN~A" prefix))
                     (cons "Expiration" +far-expiration+))))

(defun imds (env method path)
  (let ((token (header env "x-aws-ec2-metadata-token"))
        (base "/imds/latest/meta-data/iam/security-credentials/"))
    (cond ((and (string= path "/imds/latest/api/token") (eq method :put))
           (reply 200 "IMDSTOKEN"))
          ((not (equal token "IMDSTOKEN")) (reply 401 "token required"))
          ((string= path base) (reply 200 "demo-role"))
          ((string= path (concatenate 'string base "demo-role"))
           (reply 200 (creds-json "IMDS") "application/json"))
          (t (reply 404 "not found")))))

(defun sts (env)
  "AssumeRole: ASIA-<role>-<signing key id>."
  (let* ((form (let ((text (body-text env)))
                 (and (plusp (length text)) (quri:url-decode-params text))))
         (arn (or (cdr (assoc "RoleArn" form :test #'string=)) ""))
         (role (subseq arn (1+ (or (position #\/ arn :from-end t) -1))))
         (auth (or (header env "authorization") ""))
         (at (search "Credential=" auth))
         (source (if at
                     (subseq auth (+ at 11) (position #\/ auth :start (+ at 11)))
                     "UNSIGNED")))
    (reply 200 (format nil "<AssumeRoleResponse xmlns=\"https://sts.amazonaws.com/doc/2011-06-15/\"><AssumeRoleResult><Credentials><AccessKeyId>ASIA-~A-~A</AccessKeyId><SecretAccessKey>SECRET-~A</SecretAccessKey><SessionToken>TOKEN-STS</SessionToken><Expiration>~A</Expiration></Credentials></AssumeRoleResult></AssumeRoleResponse>"
                       role source role +far-expiration+)
           "text/xml")))

(defun sso (env)
  "GetRoleCredentials: AKIDSSO-<account>-<role>-<bearer token>."
  (let ((query (quri:url-decode-params (or (getf env :query-string) "")))
        (token (header env "x-amz-sso_bearer_token")))
    (json-reply 200
                (list (cons "roleCredentials"
                            (list (cons "accessKeyId"
                                        (format nil "AKIDSSO-~A-~A-~A"
                                                (cdr (assoc "account_id" query :test #'string=))
                                                (cdr (assoc "role_name" query :test #'string=))
                                                token))
                                  (cons "secretAccessKey" "SECRETSSO")
                                  (cons "sessionToken" "TOKENSSO")
                                  (cons "expiration" 4070908800000)))))))

(defun oidc (env)
  "CreateToken with grantType refresh_token: REFRESHED-<refreshToken>."
  (let* ((in (json:decode (body-text env)))
         (refresh (or (gethash "refreshToken" in) "")))
    (json-reply 200 (list (cons "accessToken" (concatenate 'string "REFRESHED-" refresh))
                          (cons "expiresIn" 3600)
                          (cons "refreshToken" (concatenate 'string "NEW-" refresh))
                          (cons "tokenType" "Bearer")))))

(defun s3-get (env)
  (setf *last-s3-request* (getf env :headers))
  (reply 200 "hello from the stub's S3"))

(defun app (hits)
  (lambda (env)
    (let ((method (getf env :request-method))
          (path (getf env :path-info)))
      (push (format nil "~A ~A" method path) (car hits))
      (cond ((uiop:string-prefix-p "/imds/" path) (imds env method path))
            ((string= path "/container/creds")
             (reply 200 (creds-json (format nil "CONTAINER-~A" (header env "authorization")))
                    "application/json"))
            ((uiop:string-prefix-p "/sts" path) (sts env))
            ((string= path "/sso/federation/credentials") (sso env))
            ((string= path "/oidc/token") (oidc env))
            ((uiop:string-prefix-p "/demo-bucket/" path) (s3-get env))
            (t (reply 404 "not found"))))))

(defun free-port ()
  (let ((socket (usocket:socket-listen "127.0.0.1" 0 :reuse-address t)))
    (prog1 (usocket:get-local-port socket) (usocket:socket-close socket))))

(defun call-with-stub (thunk)
  "THUNK with the stub's port; HTTP clients go through http-backend-async."
  (let* ((port (free-port))
         (server (http-server-protocol:serve
                  (app *hits*)
                  :port port :log (make-broadcast-stream)
                  :backend (http-server-backend-hunchentoot:make-hunchentoot-backend)))
         (http-protocol:*http-backend* (http-backend-async:make-async-backend)))
    (unwind-protect (funcall thunk port)
      (http-server-protocol:stop server))))

(defun take-hits ()
  "The requests served since the last call, oldest first."
  (prog1 (reverse (car *hits*)) (setf (car *hits*) '())))

(unless http-backend-async:*event-backend-maker*
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend))
