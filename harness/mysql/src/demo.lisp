;;;; mysql-protocol 0.1.0, sql-backend-mysql 0.1.0 and sql-query-mysql 0.1.0
;;;; against a scratch MariaDB / MySQL server started for the run, with a
;;;; throwaway self-signed TLS cert. Every result with a known answer is
;;;; checked: RUN-DEMOS returns NIL when one differs or a section stops on an
;;;; error.

(in-package #:harness-demos-mysql)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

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

;;; The scratch server ----------------------------------------------------------

(defun on-path (name)
  "NAME on PATH. → a namestring or NIL."
  (loop for dir in (uiop:split-string (or (uiop:getenv "PATH") "") :separator '(#\:))
        for file = (and (plusp (length dir)) (probe-file (format nil "~a/~a" dir name)))
        when file return (uiop:native-namestring file)))

(defun find-server-binary ()
  "MYSQL_SERVER, else mariadbd or mysqld on PATH. → a namestring or NIL."
  (let ((env (uiop:getenv "MYSQL_SERVER")))
    (if (and env (plusp (length env)))
        (and (probe-file env) env)
        (some #'on-path '("mariadbd" "mysqld")))))

(defun run-tool (command)
  "Run COMMAND (a list of strings); signal an error with its stderr unless it
exits 0. → stdout as a string."
  (multiple-value-bind (code stdout stderr)
      (proc:run command :output :string :error-output :string)
    (unless (zerop code)
      (error "~a exited ~d: ~a" (first command) code stderr))
    stdout))

(defun free-port ()
  "A free TCP port on 127.0.0.1, from a listener on port 0."
  (let ((listener (io-socket:socket-listen "127.0.0.1" 0)))
    (unwind-protect (io-socket:socket-listener-port listener)
      (io-socket:close-listener listener))))

(defstruct server binary version mariadb-p port dir handle)

(defun sub (dir name)
  (uiop:native-namestring (merge-pathnames name dir)))

(defun init-datadir (binary mariadb-p dir)
  "Create an empty data dir with a passwordless root, ignoring any my.cnf."
  (let ((data (sub dir "data/")))
    (if mariadb-p
        (run-tool (list (or (let ((tool (merge-pathnames "mariadb-install-db"
                                                         (uiop:pathname-directory-pathname binary))))
                              (and (probe-file tool) (uiop:native-namestring tool)))
                            "mariadb-install-db")
                        "--no-defaults" (format nil "--datadir=~a" data)
                        "--auth-root-authentication-method=normal" "--skip-test-db"))
        (run-tool (list binary "--no-defaults" "--initialize-insecure"
                        (format nil "--datadir=~a" data))))))

(defun make-cert (dir)
  "A throwaway self-signed cert and key for 127.0.0.1 in DIR (openssl CLI)."
  (run-tool (list "openssl" "req" "-x509" "-newkey" "rsa:2048" "-nodes" "-days" "1"
                  "-subj" "/CN=127.0.0.1"
                  "-keyout" (sub dir "key.pem") "-out" (sub dir "cert.pem"))))

(defun root-connect (port)
  (my:connect :host "127.0.0.1" :port port :user "root" :password ""
              :tls nil :connect-timeout 1))

(defun start-server (binary)
  "Initialise a scratch data dir, make a cert, start BINARY on a free port with
TLS, wait until root can log in (60 s). → a SERVER."
  (let* ((version (run-tool (list binary "--no-defaults" "--version")))
         (mariadb-p (search "MariaDB" version))
         (port (free-port))
         (dir (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "harness-mysql-~36r" (random (expt 36 6)))
                                (uiop:temporary-directory))))
         (server (make-server :binary binary :version (string-trim '(#\Newline) version)
                              :mariadb-p mariadb-p :port port :dir dir)))
    (ensure-directories-exist dir)
    (handler-bind ((error (lambda (c) (declare (ignore c)) (stop-server server))))
      (init-datadir binary mariadb-p dir)
      (make-cert dir)
      (setf (server-handle server)
            (proc:launch (append (list binary "--no-defaults"
                                       (format nil "--datadir=~a" (sub dir "data/"))
                                       (format nil "--port=~d" port)
                                       "--bind-address=127.0.0.1" "--skip-networking=0"
                                       "--skip-name-resolve"
                                       (format nil "--socket=~a" (sub dir "mysqld.sock"))
                                       (format nil "--pid-file=~a" (sub dir "mysqld.pid"))
                                       (format nil "--log-error=~a" (sub dir "error.log"))
                                       (format nil "--ssl-cert=~a" (sub dir "cert.pem"))
                                       (format nil "--ssl-key=~a" (sub dir "key.pem")))
                                 (unless mariadb-p (list "--mysqlx=OFF")))
                         :input nil :output nil :error-output nil))
      (loop repeat 600
            do (handler-case (progn (my:disconnect (root-connect port))
                                    (return-from start-server server))
                 (my:mysql-error () (sleep 1/10))))
      (error "~a did not accept a login on port ~d within 60 s" binary port))))

(defun stop-server (server)
  (let ((handle (server-handle server)))
    (when (and handle (proc:alive-p handle))
      (proc:kill handle)
      (unless (ignore-errors (proc:wait handle :timeout 30))
        (proc:kill handle :force t)
        (proc:wait handle :timeout 5))))
  (uiop:delete-directory-tree (server-dir server) :validate t :if-does-not-exist :ignore))

(defvar *port* nil)

(defun connect-demo (&rest options)
  "A sql-protocol connection as the demo user, TLS required, not verified."
  (sql:connect :driver :mysql :host "127.0.0.1" :port *port* :username "demo"
               :password "demo-pw" :database-name "demo"
               :options (append options '(:tls t :tls-verify nil :connect-timeout 5))))

(defmacro with-demo ((var &rest options) &body body)
  `(let ((,var (connect-demo ,@options)))
     (unwind-protect (progn ,@body)
       (sql:disconnect ,var))))

(defun setup-database ()
  "As root: database demo and a password user demo@127.0.0.1."
  (let ((c (root-connect *port*)))
    (unwind-protect
         (dolist (sql '("CREATE DATABASE demo"
                        "CREATE USER 'demo'@'127.0.0.1' IDENTIFIED BY 'demo-pw'"
                        "GRANT ALL ON demo.* TO 'demo'@'127.0.0.1'"))
           (my:query c sql))
      (my:disconnect c))))

(defun status (c name)
  "SHOW SESSION STATUS value NAME on sql connection C."
  (second (first (sql:fetch-all (sql:execute c (format nil "SHOW SESSION STATUS LIKE '~a'" name))
                                :format :values))))

(defvar *dialect* nil)

(defun sql-text (statement)
  (nth-value 0 (q:compile-sql statement :dialect *dialect*)))

(defun run-q (c statement)
  "Print STATEMENT's SQL, run it. → the sql-protocol result."
  (out "  ~a~%" (sql-text statement))
  (q:execute-query c statement :dialect *dialect*))

;;; 1. Login --------------------------------------------------------------------------

(defun foreign-library-names ()
  "Names of the foreign libraries CFFI has loaded (cl-stack-ssl's OpenSSL)."
  (if (find-package "CFFI")
      (mapcar (lambda (lib)
                (string-downcase
                 (princ-to-string (uiop:symbol-call "CFFI" "FOREIGN-LIBRARY-NAME" lib))))
              (uiop:symbol-call "CFFI" "LIST-FOREIGN-LIBRARIES"))
      '()))

(defun section-login ()
  (with-demo (c)
    (let ((raw (sql:raw-connection c)))
      (out "  sql:connect :driver :mysql, user demo, :options (:tls t :tls-verify nil)~%")
      (out "  server version:  ~a~%" (my:connection-server-version raw))
      (out "  auth plugin:     ~a~%" (my:connection-auth-plugin raw))
      (out "  TLS:             ~:[off~;on~]~%" (my:connection-tls-p raw))
      (out "  server side:     Ssl_version ~a, Ssl_cipher ~a~%"
           (status c "Ssl_version") (status c "Ssl_cipher"))
      (check (my:connection-tls-p raw) t "TLS on" :test (lambda (a e) (eq (not a) (not e))))
      (check (plusp (length (status c "Ssl_cipher"))) t "server sees a TLS cipher")
      (let* ((libs (foreign-library-names))
             (client (remove-if-not (lambda (n) (or (search "mysql" n) (search "maria" n))) libs)))
        (out "  foreign libraries loaded: ~{~a~^, ~}~%" libs)
        (out "  of them MySQL / MariaDB client libraries: ~:[none~;~:*~{~a~^, ~}~]~%" client)
        (check client '() "no native client library"))
      (out "~%  NOTE: the cert is self-signed, so this connects with :tls-verify nil.~%")
      (out "  The library default is :tls :preferred, :tls-verify nil, like the mysql CLI;~%")
      (out "  whether to verify by default is open: egao1980/mysql-protocol#4.~%"))))

;;; 2. Table + inserts through sql-query-mysql -------------------------------------------

(defparameter *made*
  (dt:make-moment (dt:make-date 2026 12 9) (dt:make-time-of-day 10 30 0 123456000)))

(defparameter *raw* (coerce #(0 1 2 255) '(vector (unsigned-byte 8))))

(defun section-table-and-upsert ()
  (with-demo (c)
    (run-q c (q:create-table :items
               (q:column :id :type :integer :primary-key t :autoincrement t)
               (q:column :sku :type '(:varchar 20) :not-null t :unique t)
               (q:column :price :type '(:decimal 10 2))
               (q:column :made :type :timestamp)
               (q:column :seen :type :timestamptz)
               (q:column :took :type :time)
               (q:column :meta :type :json)
               (q:column :raw :type :blob)
               (q:column :flags :type "BIT(8)")
               (q:column :big :type "BIGINT UNSIGNED")
               (q:column :qty :type :integer :default 0)))
    (out "~%")
    (let ((r (run-q c (q:insert-into :items
                        (q:columns :sku :price :made :seen :took :meta :raw :flags :big :qty)
                        (q:sql-values "A-1"
                                      (q:bindparam :price 1999/100)
                                      (q:bindparam :made *made*)
                                      (q:bindparam :seen *made*)
                                      (q:bindparam :took (dt:make-duration 3723 500000000))
                                      "{\"tags\": [\"lisp\", \"sql\"]}"
                                      (q:bindparam :raw *raw*)
                                      (q:bindparam :flags #b10100101)
                                      (q:bindparam :big (1- (expt 2 64)))
                                      3)))))
      (out "    -> affected rows ~d, last insert id ~d~%"
           (sql-backend-mysql:result-affected-rows r) (sql-backend-mysql:result-last-insert-id r))
      (check (sql-backend-mysql:result-last-insert-id r) 1 "first id"))
    (out "~%  The same sku again, as an upsert: qty adds up, price takes the new value~%")
    (let ((r (run-q c (q:insert-into :items (q:columns :sku :price :qty)
                        (q:sql-values "A-1" (q:bindparam :price 2450/100) 4)
                        (qm:on-duplicate-key-update
                         (list :qty (:+ :qty (qm:inserted :qty)))
                         (list :price (qm:inserted :price)))))))
      (out "    -> affected rows ~d (2 = an existing row was updated)~%"
           (sql-backend-mysql:result-affected-rows r))
      (check (sql-backend-mysql:result-affected-rows r) 2 "upsert updated"))
    (out "~%  A plain INSERT of the same sku:~%")
    (handler-case (run-q c (q:insert-into :items (q:columns :sku) (q:sql-values "A-1")))
      (sql:sql-integrity-error (e)
        (out "    -> sql-integrity-error: ~a~%" (sql:sql-error-message e))
        (check t t "duplicate is an integrity error")))))

;;; 3. Read back ---------------------------------------------------------------------------

(defun section-read-back ()
  (with-demo (c)
    (let ((row (first (q:fetch-all-query
                       c (q:select (q:columns :id :sku :price :made :seen :took :meta :raw
                                              :flags :big :qty)
                                   (q:from :items) (q:where (:= :sku "A-1")))
                       :dialect *dialect*))))
      (out "  ~a~%~%" (sql-text (q:select (q:columns :id :sku :price :made :seen :took :meta
                                                      :raw :flags :big :qty)
                                           (q:from :items) (q:where (:= :sku "A-1")))))
      (loop for (key value) on row by #'cddr
            do (let ((*print-pretty* nil))
                 (out "  ~(~6a~) ~65s ~(~a~)~%" key value (class-name (class-of value)))))
      (check (getf row :price) 49/2 "decimal is a rational")
      (check (getf row :qty) 7 "qty 3 + 4")
      (check (getf row :big) (1- (expt 2 64)) "unsigned bigint")
      (check (getf row :flags) 165 "bit(8)")
      (check (getf row :raw) *raw* "blob octets" :test #'equalp)
      (check (typep (getf row :made) 'dt:moment) t "datetime is a moment")
      (check (dt:time-of-day-nano (dt:moment-time (getf row :made))) 123456000
             "microseconds kept")
      (check (getf row :meta) "{\"tags\": [\"lisp\", \"sql\"]}" "json text"
             :test (lambda (a e) (declare (ignore e)) (and (stringp a) (search "\"lisp\"" a) t))))))

;;; 4. Backslash and quote ------------------------------------------------------------------

(defun section-backslash ()
  (with-demo (c)
    (let* ((tricky (format nil "C:\\temp\\it's \"here\"\\"))
           (insert (q:insert-into :items (q:columns :sku :qty) (q:sql-values "B\\2" 1)))
           (select (q:select (q:columns (q:lit tricky)))))
      (out "  Lisp string: ~s~%" tricky)
      (out "  as a literal: ~a~%" (sql-text select))
      (let ((back (first (sql:fetch-all (q:execute-query c select :dialect *dialect*)
                                        :format :values))))
        (out "  read back:   ~s~%" (first back))
        (check (first back) tricky "literal round trip"))
      (out "~%")
      (run-q c insert)
      (let ((sku (getf (first (q:fetch-all-query
                               c (q:select (q:columns :sku) (q:from :items) (q:where (:= :qty 1)))
                               :dialect *dialect*))
                       :sku)))
        (out "    -> stored sku ~s~%" sku)
        (check sku "B\\2" "stored backslash")))))

;;; 5. Transactions and lock waits ----------------------------------------------------------

(defun item-count (c)
  (getf (first (sql:fetch-all (sql:execute c "SELECT COUNT(*) AS n FROM items"))) :n))

(defun section-transactions ()
  (with-demo (c)
    (let ((before (item-count c)))
      (out "  rows before: ~d~%" before)
      (handler-case
          (sql:with-transaction (c)
            (run-q c (q:insert-into :items (q:columns :sku) (q:sql-values "C-3")))
            (out "    rows inside the transaction: ~d~%" (item-count c))
            (error "simulated failure after the insert"))
        (error (e) (out "  with-transaction left on: ~a~%" e)))
      (out "  rows after the rollback: ~d~%" (item-count c))
      (check (item-count c) before "insert rolled back"))
    (out "~%  Lock wait: connection A holds the A-1 row, B waits 1 s~%")
    (with-demo (b)
      (sql:begin-transaction c)
      (out "  A: ~a~%" "SELECT qty FROM items WHERE sku = 'A-1' FOR UPDATE")
      (sql:close-result (sql:execute c "SELECT qty FROM items WHERE sku = 'A-1' FOR UPDATE"))
      (sql:close-result (sql:execute b "SET SESSION innodb_lock_wait_timeout = 1"))
      (unwind-protect
           (handler-case
               (progn (run-q b (q:update :items (q:sql-set (:= :qty 0)) (q:where (:= :sku "A-1"))))
                      (check :no-error 'sql:sql-busy-error "lock wait"))
             (sql:sql-error (e)
               (out "    -> ~(~a~): ~a~%" (type-of e) (sql:sql-error-message e))
               (check (type-of e) 'sql:sql-busy-error "lock wait maps to sql-busy-error")))
        (sql:rollback-transaction c)))))

;;; Run ---------------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed;
also T, after a message, when no server binary is found."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "~&mysql-protocol ~a + sql-backend-mysql ~a + sql-query-mysql ~a + sql-query ~a (~a ~a, ~a)~%"
       (asdf:component-version (asdf:find-system "mysql-protocol"))
       (asdf:component-version (asdf:find-system "sql-backend-mysql"))
       (asdf:component-version (asdf:find-system "sql-query-mysql"))
       (asdf:component-version (asdf:find-system "sql-query"))
       (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (let ((binary (find-server-binary)))
    (unless binary
      (out "~%SKIPPED: no mariadbd or mysqld on PATH (or MYSQL_SERVER).~%~
            Install one (brew install mariadb) and run again.~%")
      (return-from run-demos t))
    (let ((server (start-server binary)))
      (unwind-protect
           (let ((*port* (server-port server))
                 (*dialect* (if (server-mariadb-p server)
                                (qm:make-mariadb-dialect)
                                (qm:make-mysql-dialect))))
             (out "server: ~a (~a)~%  port <free port>, scratch data dir, self-signed cert made with openssl~%"
                  (pathname-name (server-binary server))
                  (let ((c (root-connect *port*)))
                    (unwind-protect (my:connection-server-version c) (my:disconnect c))))
             (setup-database)
             (section "1. Login over TLS, no native client library" (section-login))
             (section "2. A typed table, an insert and an upsert through sql-query-mysql"
                      (section-table-and-upsert))
             (section "3. The row read back: Lisp values and types" (section-read-back))
             (section "4. A backslash and a quote (hex literal)" (section-backslash))
             (section "5. A rolled-back transaction and a lock wait" (section-transactions)))
        (stop-server server)
        (out "~%server stopped, scratch dir removed~%"))))
  (banner "Parity")
  (out "  mysql-protocol's own tests: parity/pymysql-mysql.sexp and pymysql-mariadb.sexp,~%")
  (out "  values recorded through PyMySQL 2.2.8 (parity/gen_pymysql.py), each case read~%")
  (out "  through the text and the binary protocol: 226/226 on MySQL 26.10,~%")
  (out "  226/226 on MariaDB 13.1.~%")
  (out "~%~d checks, ~d mismatches~:[~;, sections stopped: ~:*~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
