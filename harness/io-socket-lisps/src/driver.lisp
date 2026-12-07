(in-package #:harness-demos-io-socket-lisps)

;;; The driver (SBCL, started by `cl-repo run -- sbcl`). It runs the per-Lisp
;;; tour here and in CCL, ECL and ABCL children, one child at a time, then the
;;; cross-Lisp matrix: one server process and one client process at a time.
;;;
;;; Children start with the same source registry and fasl root that cl-repo
;;; gave this image (asdf's own parameters, printed readably), so they load the
;;; cl-repo-synced GHCR tree without a second `cl-repo run` per child.

(defparameter *ccl* "ccl-bin/1.14")
(defparameter *abcl* "abcl-bin")

(defun startup-form ()
  "The cl-repo startup form, rebuilt from this image's ASDF configuration."
  (let* ((registry asdf::*source-registry-parameter*)
         (client (find-if (lambda (e) (and (consp e) (stringp (second e)) (search "/cl-oci-" (second e))))
                          (rest registry)))
         (lock (and client (probe-file (merge-pathnames "roswell/fasl-lock.lisp" (second client))))))
    (with-standard-io-syntax
      (let ((*package* (find-package :keyword)) (*print-readably* nil))
        (format nil "(progn (require \"asdf\") ~
(funcall (find-symbol \"INITIALIZE-OUTPUT-TRANSLATIONS\" \"ASDF\") ~
(list :output-translations (list t (list (funcall (find-symbol \"XDG-CACHE-HOME\" \"UIOP\") \"common-lisp\" \"cl-repo\" :implementation) :**/ :*.*.*)) :inherit-configuration)) ~
~@[(unless (find-package \"CL-REPO-FASL-LOCK\") (load ~s))~] ~
(funcall (find-symbol \"INITIALIZE-SOURCE-REGISTRY\" \"ASDF\") '~s))"
                (and lock (namestring lock)) registry)))))

(defun lisp-command (lisp &rest forms)
  "argv that starts LISP (\"CCL\", \"ECL\" or \"ABCL\"), loads this system and evaluates FORMS."
  (let ((evals (list* (startup-form) "(asdf:load-system \"harness-demos-io-socket-lisps\")" forms)))
    (flet ((ros (impl)
             (append (list "ros" "+Q" "-L" impl "run" "--")
                     (loop for f in evals append (list "--eval" f)))))
      (cond ((string= lisp "CCL") (ros *ccl*))
            ((string= lisp "ABCL") (ros *abcl*))
            ((string= lisp "ECL") (cons "ecl" (cons "-norc" (loop for f in evals append (list "-eval" f)))))
            (t (error "no command for ~a" lisp))))))

(defun python-command (&rest args)
  (list* "uv" "run" "--no-project" "python"
         (namestring (asdf:system-relative-pathname "harness-demos-io-socket-lisps" "python/peer.py"))
         args))

(defun lisp-call (fn &rest args)
  "A form string calling harness-demos-io-socket-lisps::FN on ARGS."
  (with-standard-io-syntax
    (let ((*package* (find-package :keyword)) (*print-readably* nil))
      (format nil "(harness-demos-io-socket-lisps::~a~{ ~s~})" (symbol-name fn) args))))

(defun run-child (argv &key (timeout 600))
  "→ the child's standard output as a list of lines."
  (multiple-value-bind (code out err) (proc:run argv :output :string :error-output :string :timeout timeout)
    (declare (ignore code))
    (uiop:split-string (string-right-trim '(#\Newline) (concatenate 'string out err))
                       :separator '(#\Newline))))

(defun prefixed (prefix line)
  (and (>= (length line) (length prefix)) (string= prefix line :end2 (length prefix))
       (subseq line (length prefix))))

(defun read-plist (string)
  (let ((*read-eval* nil) (*package* (find-package :harness-demos-io-socket-lisps)))
    (ignore-errors (read-from-string string))))

;;; Part 1: the per-Lisp tour

(defun tour-in-child (lisp)
  "Run LISP-DEMOS in a child, print its lines from @@BEGIN, → its summary."
  (let* ((start (now))
         (lines (run-child (lisp-command lisp (lisp-call 'lisp-demos-main *tmp*))))
         (summary nil) (printing nil))
    (dolist (line lines)
      (cond ((prefixed "@@BEGIN" line) (setf printing t))
            ((prefixed "@@SUMMARY " line) (setf summary (read-plist (prefixed "@@SUMMARY " line)) printing nil))
            ((prefixed "@@ERROR " line) (note "!! ~a child: ~a" lisp line))
            (printing (format t "~a~%" line))))
    (note "(~a child: ~,1f s including start-up and load)" lisp (- (now) start))
    (unless summary
      (note "!! no summary from ~a; its last lines:" lisp)
      (dolist (l (last lines 15)) (note "   ~a" l)))
    summary))

;;; Part 2: the matrix

(defstruct server name port stop handle lines)

(defun start-server (name)
  (let ((path (format nil "~amatrix-~(~a~).sock" *tmp* name)))
    (if (string= name "SBCL")
        (multiple-value-bind (port stop) (start-matrix-server path)
          (make-server :name name :port port :stop stop))
        (let* ((h (proc:launch (if (string= name "PYTHON")
                                   (python-command "server" path)
                                   (lisp-command name (lisp-call 'matrix-server-main path)))
                               :error-output :output))
               (server (make-server :name name :handle h :lines '())))
          (spawn (format nil "~a stdout" name)
                 (lambda ()
                   (loop for line = (read-line (proc:stdout h) nil)
                         while line do (push line (server-lines server)))))
          (loop with end = (+ (now) 300)
                for ready = (some (lambda (l) (prefixed "@@READY " l)) (server-lines server))
                until (or ready (> (now) end) (not (proc:alive-p h)))
                do (sleep 0.05)
                finally (when ready (setf (server-port server) (parse-integer ready))))
          server))))

(defun stop-server (server)
  "→ (values datagrams connections) as the server counted them."
  (if (server-stop server)
      (funcall (server-stop server))
      (let ((h (server-handle server)))
        (ignore-errors (close (proc:stdin h)))
        (handler-case (proc:wait h :timeout 60)
          (error () (proc:kill h :force t) (proc:wait h :timeout 5)))
        (sleep 0.1)
        (let ((served (some (lambda (l) (prefixed "@@SERVED " l)) (server-lines server))))
          (dolist (l (reverse (server-lines server)))
            (when (prefixed "@@ERROR" l) (note "!! ~a server: ~a" (server-name server) l)))
          (if served
              (let ((parts (uiop:split-string served)))
                (values (parse-integer (first parts)) (parse-integer (second parts))))
              (values :? :?))))))

(defun run-client (name server)
  "→ the client's RESULT lines as a plist (:pid :udp :unix, or :udp-error ...)."
  (let* ((path (format nil "~amatrix-~(~a~).sock" *tmp* (server-name server)))
         (lines (cond ((string= name "SBCL") (matrix-client (server-port server) path))
                      ((string= name "PYTHON") (run-child (python-command "client" (princ-to-string (server-port server)) path)
                                                          :timeout 60))
                      (t (run-child (lisp-command name (lisp-call 'matrix-client-main (server-port server) path))))))
         (result '()))
    (dolist (line lines)
      (let ((r (prefixed "RESULT " line)))
        (when r
          (let* ((sp (position #\Space r))
                 (key (intern (string-upcase (subseq r 0 sp)) :keyword)))
            (setf (getf result key) (subseq r (1+ sp)))))))
    (unless result
      (note "!! ~a client printed no RESULT; last lines:" name)
      (dolist (l (last lines 10)) (note "   ~a" l)))
    result))

(defun judge (client server result)
  "→ (values udp-ok unix-ok credentials credentials-ok)."
  (let* ((pid (ignore-errors (parse-integer (getf result :pid))))
         (udp (getf result :udp))
         (unix (getf result :unix))
         (udp-ok (equal udp (format nil "~a echoes: hi from ~a" server client)))
         (head (format nil "~a got hi from ~a pid ~a peer " server client pid))
         (creds-text (and unix (prefixed head unix)))
         (creds (and creds-text (read-plist creds-text)))
         (creds-ok (and (consp creds)
                        (or (getf creds :pid) (getf creds :uid) (getf creds :user))
                        (or (null (getf creds :pid)) (eql (getf creds :pid) pid))
                        (or (null (getf creds :uid)) (eql (getf creds :uid) (parse-integer (id-of "-u"))))
                        (or (null (getf creds :user)) (equal (getf creds :user) (id-of "-un"))))))
    (values udp-ok (and creds-text t) creds (and creds-ok t) pid)))

(defparameter *peers* '("SBCL" "CCL" "ECL" "ABCL" "PYTHON"))

(defun run-matrix ()
  (banner "Part 2. Cross-Lisp matrix: each client against each server (UDP echo + Unix socket)")
  (note "server: udp-open on 127.0.0.1:0 echoing \"<SERVER> echoes: <datagram>\", and unix-listen <tmp>/matrix-<server>.sock")
  (note "answering one line with \"<SERVER> got <line> peer <socket-peer-credentials of the client>\".")
  (note "client: one datagram \"hi from <CLIENT>\"; one unix-connect sending \"hi from <CLIENT> pid <its pid>\".")
  (note "One server process and one client process at a time; SBCL is this image (threads), Python is python/peer.py.")
  (let ((cells (make-hash-table :test #'equal)) (start (now)))
    (dolist (s *peers*)
      (section "server ~a" s)
      (let ((server (start-server s)))
        (if (null (server-port server))
            (progn (note "!! ~a server did not start; its output:" s)
                   (dolist (l (reverse (server-lines server))) (note "   ~a" l))
                   (when (server-handle server) (ignore-errors (stop-server server))))
            (progn
              (note "~a server ready: UDP port ~d, ~amatrix-~(~a~).sock" s (server-port server) *tmp* s)
              (dolist (c *peers*)
                (unless (and (string= c "PYTHON") (string= s "PYTHON"))
                  (let ((result (run-client c server)))
                    (multiple-value-bind (udp-ok unix-ok creds creds-ok pid) (judge c s result)
                      (setf (gethash (cons c s) cells) (list udp-ok unix-ok creds-ok))
                      (note "~6a → ~6a  UDP ~:[FAIL~;ok~]: ~a" c s udp-ok (or (getf result :udp) (getf result :udp-error)))
                      (note "~6a → ~6a  Unix ~:[FAIL~;ok~]: ~a" c s unix-ok (or (getf result :unix) (getf result :unix-error)))
                      (note "~15a  server's socket-peer-credentials ~s: ~:[do NOT match~;match~] the client (~{~a~^, ~})"
                            "" creds creds-ok
                            (append (when (getf creds :pid) (list (format nil "pid ~a" pid)))
                                    (when (getf creds :uid) (list (format nil "uid ~a" (id-of "-u"))))
                                    (when (getf creds :user) (list (format nil "user ~a" (id-of "-un"))))))))))
              (multiple-value-bind (datagrams connections) (stop-server server)
                (note "~a server stopped: answered ~a datagrams and ~a Unix connections" s datagrams connections))))))
    (section "Matrix (rows: client, columns: server; UDP/Unix/credentials)")
    (format t "~&  ~8a~{~12a~}~%" "" *peers*)
    (dolist (c *peers*)
      (format t "  ~8a~{~12a~}~%" c
              (loop for s in *peers*
                    collect (let ((cell (gethash (cons c s) cells)))
                              (cond ((and (string= c "PYTHON") (string= s "PYTHON")) "-")
                                    ((null cell) "FAIL")
                                    (t (format nil "~:[X~;ok~]/~:[X~;ok~]/~:[X~;ok~]"
                                               (first cell) (second cell) (third cell))))))))
    (let* ((all (loop for v being the hash-values of cells collect v))
           (good (count-if (lambda (v) (every #'identity v)) all)))
      (note "~d of ~d pairs fully ok (24 expected: 5×5 without Python×Python) in ~,1f s" good (length all) (- (now) start))
      (check "every pair: UDP echo, Unix echo, peer credentials match" (= good 24)))))

;;; Part 3: the table

(defparameter *readme*
  ;; io-socket 0.10.1 README "Per Lisp" and Limits, read for macOS: IPv6 works
  ;; on SBCL, CCL and ABCL (a refused ::1 connect has code 61, io-protocol#42);
  ;; ECL signals io-unimplemented for every IPv6 call (io-protocol#41)
  '(("SBCL" :udp6 t :multicast6 :yes :peer-credentials (:pid :uid :gid)
     :tcp6-connect :socket-error :tcp6-connect-code 61 :tcp6 :yes)
    ("CCL" :udp6 t :multicast6 :yes :peer-credentials (:pid :uid :gid)
     :tcp6-connect :socket-error :tcp6-connect-code 61 :tcp6 :yes)
    ("ECL" :udp6 :unimplemented :multicast6 :unimplemented :peer-credentials (:uid :gid)
     :tcp6-connect :unimplemented :tcp6 :unimplemented)
    ("ABCL" :udp6 t :multicast6 :yes :peer-credentials (:user :group)
     :tcp6-connect :socket-error :tcp6-connect-code 61 :tcp6 :yes)))

(defun cell (v)
  (case v
    ((t :yes) "yes")
    ((nil :no) "no")
    (:unimplemented "unimpl")
    (:unimplemented-inside-socket-error "err>unimpl")
    (:socket-error "sock-err")
    (:io-socket-error "sock-err")
    (t (if (listp v) (format nil "~(~{~s~^ ~}~)" v) (format nil "~(~a~)" v)))))

(defun print-table (summaries)
  (banner "Part 3. Per-Lisp results (macOS) against the io-socket 0.10.1 README table")
  (let ((cols '((:udp "UDP") (:udp-connected "conn") (:read-timeout "timeout") (:udp6 "IPv6 UDP")
                (:broadcast "bcast") (:multicast4 "mcast4") (:multicast6 "mcast6") (:unix "Unix")
                (:peer-credentials "peer creds") (:tcp-credentials "TCP creds") (:abstract "abstract")
                (:pipes "pipes") (:tcp4-connect "refused v4") (:tcp6-connect "refused v6") (:tcp6 "TCP v6"))))
    (format t "~&  ~5a~{ ~14a~}  README~%" "" (mapcar #'second cols))
    (dolist (row summaries)
      (destructuring-bind (lisp . s) row
        (let* ((want (rest (assoc lisp *readme* :test #'string=)))
               (diffs (loop for (k v) on want by #'cddr
                            unless (equal (getf s k) v)
                              collect (format nil "~(~a~) ~a, README ~a" k (cell (getf s k)) (cell v)))))
          (format t "  ~5a~{ ~14a~}  ~:[matches~;DIFFERS: ~:*~{~a~^; ~}~]~%"
                  lisp (mapcar (lambda (c)
                                 (let ((code (getf s (intern (format nil "~a-CODE" (first c)) :keyword))))
                                   (format nil "~a~@[ ~a~]" (cell (getf s (first c))) code)))
                               cols) diffs)
          (check (format nil "~a matches the README row" lisp) (null diffs)))))
    (note "")
    (note "UDP, conn, timeout, bcast, Unix: the section ran and its checks passed. peer creds: the keys")
    (note "socket-peer-credentials returned. TCP creds: what it signals on a TCP stream (io-protocol#35).")
    (note "abstract / pipes: the condition class (unimpl = io-unimplemented, sock-err = io-socket-error,")
    (note "err>unimpl = an io-socket-error whose cause is an io-unimplemented). refused v4 / v6: socket-connect")
    (note "to 127.0.0.1 / ::1 port 9 with nobody listening, with io-socket-error-code (61 = ECONNREFUSED).")
    (note "TCP v6: with-listener \"::1\", then socket-connect to it. In 0.10.0 ECL's IPv6 calls gave")
    (note "io-socket-error (io-protocol#41) and CCL's refused v6 had no code (#42); 0.10.1 fixes both.")))

;;; Entry point

(defun run-demos ()
  (let* ((*tmp* (format nil "/tmp/iosl-~36r/" (random (expt 36 6) (make-random-state t))))
         (*checks* 0) (*failures* '()) (*print-right-margin* 250)
         (summaries '()))
    (ensure-directories-exist *tmp*)
    (unwind-protect
         (progn
           (format t "~&io-socket ~a (io-protocol ~a, usocket ~a) on four Lisps, macOS ~a~%"
                   (version-of "io-socket") (version-of "io-protocol") (version-of "usocket") (software-version))
           (note "sockets go in <tmp>/ = a fresh directory under /tmp")
           (note "children: CCL `ros -L ~a`, ECL `ecl` (Homebrew), ABCL `ros -L ~a`; Python ~a through uv"
                 *ccl* *abcl* (string-trim '(#\Newline)
                                           (nth-value 1 (proc:run '("uv" "run" "--no-project" "python" "-c"
                                                                    "import platform; print(platform.python_version())")
                                                                  :output :string :timeout 120))))
           (banner "Part 1. The same tour on each Lisp")
           (let ((*markers* nil))
             (push (cons "SBCL" (lisp-demos *tmp*)) summaries))
           (dolist (lisp '("CCL" "ECL" "ABCL"))
             (push (cons lisp (tour-in-child lisp)) summaries))
           (loop for (lisp . s) in (reverse summaries)
                 do (incf *checks* (or (getf s :checks) 0))
                    (setf *failures* (append (reverse (getf s :failures)) *failures*))
                    (unless s (push (format nil "~a: the tour gave no summary" lisp) *failures*)))
           (run-matrix)
           (print-table (reverse summaries)))
      (uiop:delete-directory-tree (pathname *tmp*) :validate t :if-does-not-exist :ignore))
    (format t "~&~%~78,,,'=a~%~d checks, ~d failed~{~%  FAILED: ~a~}~%"
            "" *checks* (length *failures*) (reverse *failures*))
    (finish-output)
    (null *failures*)))
