;;;; mysql-protocol 0.3.0 and sql-orm 0.5.0 MySQL / MariaDB support, run with
;;;; no database server. The login sections talk to crosscheck/mysql_stub.py,
;;;; a Python stub of the MySQL wire protocol that checks what the client
;;;; sends (scrambles, the RSA-OAEP payload, TLS) and logs it. RUN-DEMOS
;;;; returns NIL when a check fails.

(in-package #:harness-demos-mysql-offline)

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())
(defvar *dir* nil "Temp directory shared with the stub.")
(defvar *port* nil)
(defvar *lan-ip* nil)
(defvar *log-pos* 0 "Characters of stub.log already printed.")

(defun out (control &rest args) (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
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

(defun file (name) (merge-pathnames name *dir*))

(defun text-file (name) (uiop:read-file-string (file name)))

;;; The stub ------------------------------------------------------------------

(defun start-stub ()
  (let ((handle (proc:launch (list "uv" "run" "--no-project" "--with" "cryptography" "python" "-I"
                                   (namestring (asdf:system-relative-pathname
                                                "harness-demos-mysql-offline"
                                                "crosscheck/mysql_stub.py"))
                                   (namestring *dir*))
                             :output (file "stub.out") :error-output (file "stub.err"))))
    (loop repeat 600
          until (probe-file (file "port"))
          do (sleep 0.1)
             (unless (proc:alive-p handle)
               (error "the stub exited: ~a" (text-file "stub.err"))))
    (setf *port* (parse-integer (text-file "port"))
          *lan-ip* (let ((ip (string-trim '(#\Newline #\Space) (text-file "lan-ip"))))
                     (and (plusp (length ip)) ip)))
    handle))

(defun stub-log ()
  "Print the stub's log lines written since the last call."
  (sleep 0.2)
  (let* ((all (text-file "stub.log"))
         (new (subseq all (min *log-pos* (length all)))))
    (setf *log-pos* (length all))
    (dolist (line (uiop:split-string (string-right-trim '(#\Newline) new) :separator '(#\Newline)))
      (when (plusp (length line)) (out "    stub| ~a~%" line)))
    new))

(defun condition-text (c)
  (format nil "~(~a~): ~a" (type-of c) (substitute #\Space #\Newline (princ-to-string c))))

(defun display-keys (keys)
  "KEYS for printing: the PEM, the temp path and the LAN address as placeholders."
  (loop for (k v) on keys by #'cddr
        collect k
        collect (cond ((eq k :server-public-key) (make-symbol "<server-key.pub.pem>"))
                      ((eq k :tls-ca-file) (make-symbol "<tmp>/ca.pem"))
                      ((and *lan-ip* (equal v *lan-ip*)) (make-symbol "<lan-ip>"))
                      (t v))))

(defun login (title &rest keys)
  "CONNECT to the stub with KEYS (plus :port), PING, DISCONNECT.
→ :ok, or the condition's type."
  (out "~%~a~%  (connect ~{~s~^ ~})~%" title (display-keys keys))
  (let ((result
          (handler-case
              (let ((c (apply #'my:connect :port *port* :connect-timeout 10 keys)))
                (unwind-protect
                     (progn
                       (out "  => connected: server ~s, plugin ~s, tls ~s~%"
                            (my:connection-server-version c) (my:connection-auth-plugin c)
                            (my:connection-tls-p c))
                       (my:ping c)
                       :ok)
                  (my:disconnect c)))
            (my:mysql-error (e)
              (out "  => ~a~%" (condition-text e))
              (type-of e)))))
    (stub-log)
    result))

(defun has (text needle) (and (search needle text) t))

;;; 1 ---------------------------------------------------------------------------

(defun demo-rsa-login ()
  (let ((pem (text-file "server-key.pub.pem")))
    (check (login "Cold cache, plain TCP, the server's RSA key given as PEM:"
                  :host "127.0.0.1" :user "app" :password "s3cret" :tls nil
                  :server-public-key pem)
           :ok "rsa login")
    (check (login "Same user again: the stub has it cached, so fast auth is enough:"
                  :host "127.0.0.1" :user "app" :password "s3cret" :tls nil)
           :ok "warm login")
    (check (login "Cold user, :get-server-public-key t (the key comes from the server):"
                  :host "127.0.0.1" :user "fetch" :password "s3cret" :tls nil
                  :get-server-public-key t)
           :ok "fetched key login")
    (check (login "Cold user, plain TCP, no key at all:"
                  :host "127.0.0.1" :user "nokey" :password "s3cret" :tls nil)
           'my:mysql-auth-error "no key -> mysql-auth-error")
    (check (login "Wrong password (full auth, RSA):"
                  :host "127.0.0.1" :user "nokey" :password "wrong" :tls nil
                  :server-public-key pem)
           'my:mysql-server-error "wrong password -> mysql-server-error 1045 (documented)")
    (check (login "Empty password, with a database name:"
                  :host "127.0.0.1" :user "nopw" :password "" :database "app" :tls nil)
           :ok "empty password")))

;;; 2 ---------------------------------------------------------------------------

(defun demo-tls ()
  (let ((ca (namestring (file "ca.pem"))))
    (check (login "TLS to 127.0.0.1, default :tls-verify :auto (loopback: no check, self-signed is fine):"
                  :host "127.0.0.1" :user "tls" :password "s3cret" :tls :required)
           :ok "tls loopback auto")
    (check (login "TLS to 127.0.0.1 with :tls-verify :required and no CA (the OS store does not know the stub's CA):"
                  :host "127.0.0.1" :user "tls" :password "s3cret" :tls :required
                  :tls-verify :required)
           'my:mysql-connection-error "tls loopback required no ca")
    (check (login "TLS to localhost with :tls-verify :required and :tls-ca-file (chain and host name checked):"
                  :host "localhost" :user "tls" :password "s3cret" :tls :required
                  :tls-verify :required :tls-ca-file ca)
           :ok "tls localhost required ca")
    (cond
      (*lan-ip*
       (out "~%(The stub also listens on this machine's LAN address, shown here as <lan-ip>.)~%")
       (let ((*print-pretty* nil))
         (check (login "TLS to <lan-ip>, default :tls-verify :auto (not loopback: verified, fails):"
                       :host *lan-ip* :user "lan" :password "s3cret" :tls :required)
                'my:mysql-connection-error "tls lan auto")
         (check (login "TLS to <lan-ip> with :tls-ca-file:"
                       :host *lan-ip* :user "lan" :password "s3cret" :tls :required
                       :tls-ca-file ca)
                :ok "tls lan ca")
         (check (login ":tls :preferred to <lan-ip> with :tls-verify nil (check off):"
                       :host *lan-ip* :user "lan" :password "s3cret" :tls-verify nil)
                :ok "tls lan verify nil")))
      (t (out "~%No LAN address: the non-loopback TLS cases are skipped.~%")))))

;;; 3 ---------------------------------------------------------------------------

(defun demo-refused ()
  (let* ((s (usocket:socket-listen "127.0.0.1" 0))
         (port (usocket:get-local-port s)))
    (usocket:socket-close s)
    (out "(connect :port ~a) on a port nobody listens on, RETRY counted, then given up:~%" "<closed>")
    (let ((tries 0))
      (handler-case
          (handler-bind ((my:mysql-connection-error
                           (lambda (e)
                             (incf tries)
                             (out "  try ~d: ~a~%  restarts: ~{~(~a~)~^, ~}~%" tries (condition-text e)
                                  (mapcar #'restart-name (compute-restarts e)))
                             (when (< tries 2) (invoke-restart 'my::retry)))))
            (my:connect :host "127.0.0.1" :port port :user "app" :password "x" :connect-timeout 3))
        (my:mysql-connection-error () nil))
      (check tries 2 "retry ran once"))))

;;; 4 ---------------------------------------------------------------------------

(defun demo-escape ()
  (loop for (label s) in (list (list "O'Reilly" "O'Reilly") (list "a\\b" "a\\b")
                               (list "line1<LF>line2" (format nil "line1~%line2"))
                               (list "nul<NUL>byte" (format nil "nul~cbyte" (code-char 0)))
                               (list "\"quoted\"" "\"quoted\"")
                               (list "ctrl-z<SUB>" (format nil "ctrl-z~c" (code-char 26))))
        do (out "  ~16a -> ~a~%" label (my:escape-string s)))
  (check (my:escape-string "O'Reilly") "O\\'Reilly" "escape quote"))

;;; 5 ---------------------------------------------------------------------------

(orm:defmodel note ()
  (id :integer :primary-key t :autoincrement t)
  (title :text :not-null t)
  (pinned :boolean)
  (score :double)
  (:table notes))

(defun demo-sql-orm ()
  (out "canonical-type-sql folds MySQL / MariaDB COLUMN_TYPE spellings:~%")
  (dolist (pair '(("int(11)" "INT") ("INTEGER" "INT") ("tinyint(1)" "BOOLEAN")
                  ("bigint(20) unsigned" "BIGINT UNSIGNED") ("double precision" "DOUBLE")
                  ("INT AUTO_INCREMENT" "INT") ("varchar(255)" "VARCHAR(255)")
                  ("decimal(10, 2)" "DECIMAL(10,2)")))
    (destructuring-bind (in want) pair
      (let ((my (orm:canonical-type-sql :mysql in))
            (ma (orm:canonical-type-sql :mariadb in)))
        (out "  ~22s :mysql ~18s :mariadb ~s~%" in my ma)
        (check my want (format nil "canonical ~a" in)))))
  (out "~%last-insert-id-sql:~%")
  (dolist (d '(:mysql :mariadb :sqlite3))
    (out "  ~10s ~s~%" d (orm:last-insert-id-sql d)))
  (check (orm:last-insert-id-sql :mysql) "SELECT LAST_INSERT_ID() AS id" "last-insert-id mysql")
  (out "~%(reflection-query :mysql :columns :schema \"app\"):~%")
  (multiple-value-bind (sql params) (orm:reflection-query :mysql :columns :schema "app")
    (out "~a~%  params ~s~%" sql params))
  (out "~%CREATE TABLE for the NOTE model, compiled per dialect:~%")
  (let ((op (make-instance 'orm:create-table-op
                           :table-name "notes"
                           :columns (cdr (first (orm:schema-snapshot '(note)))))))
    (dolist (d '(:mysql :mariadb))
      (dolist (stmt (orm:schema-op-upgrade op))
        (out "  ~(~8a~) ~a~%" d (sq:compile-sql stmt :dialect (gethash d sq:*sql-dialect-registry*)))))))

;;; ---------------------------------------------------------------------------

(defun run-demos ()
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '()) (*log-pos* 0)
        (*print-right-margin* 110)
        (*dir* (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "harness-demos-mysql-~d/" (random 1000000 (make-random-state t)))
                                 (uiop:temporary-directory))))
        (stub nil))
    (ensure-directories-exist *dir*)
    (format t "~&mysql-protocol ~a, sql-orm ~a, sql-query-mysql ~a (~a ~a, ~a)~%"
            (asdf:component-version (asdf:find-system "mysql-protocol"))
            (asdf:component-version (asdf:find-system "sql-orm"))
            (asdf:component-version (asdf:find-system "sql-query-mysql"))
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (unwind-protect
         (progn
           (section "0. The wire stub (crosscheck/mysql_stub.py through uv)"
             (setf stub (start-stub))
             (out "listening on a free port~:[ (loopback only)~; (loopback and the LAN address)~]~%" *lan-ip*))
           (when stub
             (section "1. caching_sha2_password logins on plain TCP (RSA-OAEP SHA-1)" (demo-rsa-login))
             (section "2. TLS: :tls-verify :auto, loopback and LAN, :tls-ca-file" (demo-tls)))
           (section "3. A refused connect and the RETRY restart" (demo-refused))
           (section "4. escape-string" (demo-escape))
           (section "5. sql-orm 0.5.0 for :mysql / :mariadb (no connection)" (demo-sql-orm)))
      (when stub (ignore-errors (proc:kill stub :tree t)))
      (uiop:delete-directory-tree *dir* :validate t :if-does-not-exist :ignore))
    (banner "Summary")
    (format t "~d results checked: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
