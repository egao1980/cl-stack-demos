;;;; Sections 5 to 7: `cl-repo bundle` (cl-repository#321, PR 349, client
;;;; 0.30.0; fixes in 0.30.1, PR 354). The app template of section 3, an app
;;;; with a native library (cl-stack-snappy), and a TLS app (cl-stack-ssl). Each
;;;; bundle is copied out of its project and run from another directory with
;;;; a minimal environment and the store renamed away.

(in-package #:harness-demos-cl-repo-init-bundle)

(defvar *bundles* '()
  "(label files bytes first-seconds median-seconds) for the comparison table.")

(defun macos-p () (uiop:os-macosx-p))

(defun copy-out (dist-dir name)
  "Copy DIST-DIR (dist/<name>/) to <tmp>/elsewhere/<name>/ → that directory."
  (let ((target (merge-pathnames (format nil "elsewhere/~a/" name) *root*)))
    (when (probe-file target)
      (uiop:delete-directory-tree target :validate t))
    (ensure-directories-exist (merge-pathnames "elsewhere/" *root*))
    (run-program (list "/bin/cp" "-R" (string-right-trim "/" (native dist-dir))
                       (string-right-trim "/" (native target))))
    target))

(defun cwd-elsewhere ()
  "The working directory of the runs: an empty directory outside any project."
  (let ((dir (merge-pathnames "cwd/" *root*)))
    (ensure-directories-exist dir)
    dir))

(defun run-exe (exe args &key env (max 6) (filter #'shown-line-p) (label nil))
  "Run EXE ARGS from (CWD-ELSEWHERE) with (CLEAN-ENV ENV); print it →
   (values code stdout stderr seconds)."
  (multiple-value-bind (code stdout stderr seconds)
      (run-program (cons (native exe) args) :directory (cwd-elsewhere)
                                            :env (clean-env env) :env-mode :replace
                                            :timeout 120)
    (out "~&  $ ~@[~a ~]~a~{ ~a~}~%" label (scrub (native exe)) (mapcar (lambda (a) (shell-word (scrub a))) args))
    (show-output stdout :max max :filter filter)
    (show-output stderr :max max :filter filter :indent "    stderr: ")
    (out "    [exit ~a, ~,2f s]~%" code seconds)
    (values code stdout stderr seconds)))

(defun bundle-lines-p (line)
  (or (uiop:string-prefix-p "; cl-repo" line)
      (uiop:string-prefix-p ";   " line)
      (uiop:string-prefix-p "Bundled" line)
      (uiop:string-prefix-p "Error" line)
      (search "WARNING: cl-repo" line)
      (search "compress" line)))

(defvar *build-seconds* (quote ())
  "(project . seconds) of each cl-repo bundle, for the table.")

(defun bundle (dir args)
  "cl-repo bundle ARGS in DIR → exit code; the time goes into *BUILD-SECONDS*."
  (multiple-value-bind (code output seconds)
      (run-step dir (cons "bundle" args) :max 10 :filter #'bundle-lines-p)
    (declare (ignore output))
    (push (cons (format nil "~a~{ ~a~}" (car (last (pathname-directory dir))) args) seconds)
          *build-seconds*)
    code))

(defun dyld-path (line)
  "The library path of a DYLD_PRINT_LIBRARIES line, or NIL."
  (when (uiop:string-prefix-p "dyld[" line)
    (let ((at (search "> " line)))
      (and at (subseq line (+ at 2))))))

(defun os-path-p (path)
  (or (uiop:string-prefix-p "/usr/lib/" path) (uiop:string-prefix-p "/System/" path)))

(defun loaded-libraries (stderr)
  "The libraries dyld loaded, in order, from DYLD_PRINT_LIBRARIES output."
  (remove nil (mapcar #'dyld-path (text-lines stderr))))

(defun otool (file)
  "otool -L FILE: the libraries FILE links, without the header line."
  (rest (text-lines (nth-value 1 (run-program (list "/usr/bin/otool" "-L" (native file)))))))

(defun show-otool (file)
  (out "  otool -L ~a:~%" (scrub (native file)))
  (dolist (line (otool file))
    (out "    ~a~%" (string-trim '(#\Tab #\Space) line))))

;;; 5. The app template -----------------------------------------------------------

(defun record-bundle (label dir exe build)
  (multiple-value-bind (median first) (time-runs (list (native exe) "--name" "Ada")
                                                 :directory (cwd-elsewhere)
                                                 :env (clean-env) :env-mode :replace)
    (push (list label (cdr (assoc build *build-seconds* :test (function string=)))
                (length (tree-files dir)) (tree-size dir) first median)
          *bundles*)
    (out "  startup (\"--name Ada\", 5 runs): first ~,3f s, median ~,3f s~%" first median)))

(defun demo-bundle-app ()
  (let* ((hello (merge-pathnames "hello/" *work*))
         (dist (merge-pathnames "dist/hello/" hello)))
    (check (eql 0 (bundle hello '())) "cl-repo bundle exits 0")
    (out "  dist/:~%")
    (show-tree dist :sizes t)
    (check (and (member "hello" (tree-files dist) :test #'string=)
                (every (lambda (f) (or (string= f "hello") (uiop:string-prefix-p "lib/" f)
                                       (uiop:string-prefix-p "licenses/" f)))
                       (tree-files dist)))
           "the executable, lib/ only for what the SBCL runtime links from outside the OS, and its licence files")
    (out "~%  The same with --output and --compression:~%")
    (check (eql 0 (bundle hello '("--output" "dist-z/" "--compression"))) "exits 0")
    (let ((dist-z (merge-pathnames "dist-z/" hello)))
      (show-tree dist-z :sizes t)
      (check (< (tree-size dist-z) (tree-size dist)) "the compressed executable is smaller")
      (let ((there (copy-out dist "hello"))
            (there-z (copy-out dist-z "hello-z")))
        (out "~%  Copied to <tmp>/elsewhere/, run from an empty directory with only PATH=/usr/bin:/bin,~%  an empty HOME, and the store hidden:~%")
        (with-store-hidden ()
          (let ((exe (merge-pathnames "hello" there)))
            (multiple-value-bind (code stdout) (run-exe exe '("--name" "Ada"))
              (check (and (eql code 0) (string= stdout (format nil "Hello, Ada!~%")))
                     "prints Hello, Ada! and exits 0"))
            (multiple-value-bind (code stdout) (run-exe exe '())
              (check (and (eql code 0) (search "Hello, world!" stdout)) "the default name"))
            (run-exe exe '("--help") :max 12)
            (multiple-value-bind (code) (run-exe exe '("--bogus"))
              (check (eql code 2) "an unknown option: cli-protocol's usage error, exit 2"))
            (record-bundle "cl-repo bundle" there exe "hello")
            (let ((exe-z (merge-pathnames "hello" there-z)))
              (multiple-value-bind (code stdout) (run-exe exe-z '("--name" "Ada"))
                (check (and (eql code 0) (search "Hello, Ada!" stdout)) "the compressed one runs too"))
              (record-bundle "cl-repo bundle --compression" there-z exe-z "hello --output dist-z/ --compression"))))))
    (when (macos-p)
      (show-otool (merge-pathnames "hello" dist))
      (check (notany (lambda (l) (search "/opt/homebrew/" l)) (otool (merge-pathnames "hello" dist)))
             "the executable links nothing from Homebrew: the runtime's libzstd is in lib/ (cl-repository#353)")
      (when (probe-file (merge-pathnames "lib/libzstd.1.dylib" dist))
        (show-otool (merge-pathnames "lib/libzstd.1.dylib" dist))))
    (out "~%  5b. A system without :entry-point (the library of section 1):~%")
    (let ((lib (merge-pathnames "demo-lib/" *work*)))
      (multiple-value-bind (code) (bundle lib '())
        (check (not (eql code 0)) "bundle-no-entry-point, exit non-zero")
        (check (not (probe-file (merge-pathnames "dist/" lib))) "no dist/ written")))))

;;; 6. A native library ------------------------------------------------------------

(defparameter +snappy-asd+
  "(defsystem \"snappy-tool\"
  :description \"Round-trips its argument through Snappy.\"
  :depends-on (\"cl-stack-snappy\")
  :pathname \"src\"
  :components ((:file \"main\"))
  :entry-point \"snappy-tool:main\")
")

(defparameter +snappy-main+
  "(defpackage #:snappy-tool (:use #:cl) (:export #:main))
(in-package #:snappy-tool)

(defun main ()
  \"snappy-tool TEXT: compress TEXT, decompress it, print the sizes. Returns T
   when it came back the same. --nil returns NIL; --error signals an error.\"
  (let ((args (uiop:command-line-arguments)))
    (cond ((equal args '(\"--nil\")) nil)
          ((equal args '(\"--error\")) (error \"snappy-tool: asked to fail\"))
          (t (let* ((text (format nil \"~{~a~^ ~}\" (or args '(\"hello hello hello hello\"))))
                    (data (map '(vector (unsigned-byte 8)) #'char-code text))
                    (packed (cl-stack-snappy:compress data))
                    (back (cl-stack-snappy:decompress packed)))
               (format t \"~d bytes -> ~d compressed -> ~d back, ~:[DIFFERENT~;same~]~%\"
                       (length data) (length packed) (length back) (equalp data back))
               (equalp data back))))))
")

(defun demo-bundle-native ()
  (let* ((dir (fresh-dir "work/snappy-tool"))
         (dist (merge-pathnames "dist/snappy-tool/" dir)))
    (write-file (merge-pathnames "snappy-tool.asd" dir) +snappy-asd+)
    (write-file (merge-pathnames "src/main.lisp" dir) +snappy-main+)
    (out "  snappy-tool.asd:~%")
    (show-file (merge-pathnames "snappy-tool.asd" dir))
    (check (eql 0 (bundle dir '())) "cl-repo bundle exits 0")
    (out "  dist/:~%")
    (show-tree dist :sizes t)
    (check (find-if (lambda (f) (search "lib/libsnappy" f)) (tree-files dist))
           "libsnappy is copied into lib/")
    (check (find-if (lambda (f) (uiop:string-prefix-p "licenses/cl-stack-snappy/" f)) (tree-files dist))
           "its licence files are in licenses/cl-stack-snappy/ (cl-repository#580)")
    (when (macos-p)
      (show-otool (merge-pathnames "lib/libsnappy.1.dylib" dist)))
    (let* ((there (copy-out dist "snappy-tool"))
           (exe (merge-pathnames "snappy-tool" there))
           (text "the quick brown fox the quick brown fox the quick brown fox"))
      (out "~%  Run from elsewhere, the store hidden~:[~;, with DYLD_PRINT_LIBRARIES=1~]:~%" (macos-p))
      (with-store-hidden ()
        (multiple-value-bind (code stdout stderr)
            (run-exe exe (list text) :env (and (macos-p) '(("DYLD_PRINT_LIBRARIES" . "1")))
                                     :filter (lambda (l) (and (shown-line-p l)
                                                              (not (uiop:string-prefix-p "dyld[" l)))))
          (check (and (eql code 0) (search "same" stdout)) "the round trip works, exit 0")
          (when (macos-p)
            (let ((libs (remove-if #'os-path-p (loaded-libraries stderr))))
              (out "  dyld loaded, outside /usr/lib and /System (~d libraries in all):~%"
                   (length (loaded-libraries stderr)))
              (dolist (l libs) (out "    ~a~%" l))
              (check (find "<tmp>/elsewhere/snappy-tool/lib/libsnappy.1.dylib" libs :test #'string=)
                     "libsnappy comes from the bundle's lib/")
              (check (notany (lambda (l) (search "cl-repository" l)) libs)
                     "nothing from a cl-repo store"))))
        (out "  Exit codes:~%")
        (multiple-value-bind (code) (run-exe exe '("--nil"))
          (check (eql code 1) "main returns NIL: exit 1"))
        (multiple-value-bind (code stdout stderr)
            (run-exe exe '("--error") :max 4)
          (declare (ignore stdout))
          (check (and (eql code 1) (search "asked to fail" stderr))
                 "an unhandled error: the message and a backtrace on stderr, exit 1 as documented (cl-repository#352)"))))))

;;; 7. TLS: cl-stack-ssl -----------------------------------------------------------

(defparameter +tls-asd+
  "(defsystem \"tls-tool\"
  :description \"A TLS handshake on loopback, both ends in one process.\"
  :depends-on (\"cl-stack-ssl\" \"usocket\" \"bordeaux-threads\")
  :pathname \"src\"
  :components ((:file \"main\"))
  :entry-point \"tls-tool:main\")
")

(defparameter +tls-main+
  "(defpackage #:tls-tool (:use #:cl) (:export #:main))
(in-package #:tls-tool)

(defun openssl-version ()
  (cffi:foreign-funcall \"OpenSSL_version\" :int 0 :string))

(defun echo-once (listener cert key)
  \"Accept one connection on LISTENER, be its TLS server, echo one line.\"
  (let* ((conn (usocket:socket-accept listener :element-type '(unsigned-byte 8)))
         (tls (cl+ssl:make-ssl-server-stream (usocket:socket-stream conn)
                                             :certificate cert :key key
                                             :external-format :utf-8)))
    (unwind-protect
         (progn (write-line (format nil \"echo: ~a\" (read-line tls)) tls)
                (force-output tls))
      (close tls))))

(defun main ()
  \"tls-tool CERT KEY: print the OpenSSL in use, then a TLS round trip on
   127.0.0.1 with a thread as the server. T when the echo came back.\"
  (destructuring-bind (cert key) (uiop:command-line-arguments)
    (format t \"OpenSSL: ~a~%libssl: ~a~%\" (openssl-version)
            (cffi:foreign-library-pathname 'cl+ssl::libssl))
    (finish-output)
    (let* ((listener (usocket:socket-listen \"127.0.0.1\" 0 :reuse-address t
                                            :element-type '(unsigned-byte 8)))
           (port (usocket:get-local-port listener))
           (server (bt:make-thread (lambda () (echo-once listener cert key)))))
      (unwind-protect
           (let* ((conn (usocket:socket-connect \"127.0.0.1\" port
                                                :element-type '(unsigned-byte 8)))
                  (tls (cl+ssl:make-ssl-client-stream (usocket:socket-stream conn)
                                                      :verify nil :external-format :utf-8)))
             (write-line \"ping\" tls)
             (force-output tls)
             (let ((reply (read-line tls)))
               (format t \"TLS on 127.0.0.1: sent ping, got ~s~%\" reply)
               (close tls)
               (bt:join-thread server)
               (string= reply \"echo: ping\")))
        (usocket:socket-close listener)))))
")

(defun crash-line-p (line)
  "The lines of a run worth printing: everything before the backtrace frames,
   and the frame that lists the init hooks."
  (and (shown-line-p line)
       (not (uiop:string-prefix-p "dyld[" line))
       (or (search "CALL-HOOKS" line)
           (not (and (plusp (length line)) (digit-char-p (char line 0)))))
       (not (uiop:string-prefix-p "Backtrace for" line))
       (not (uiop:string-prefix-p "  {" line))))

(defun demo-bundle-tls ()
  (let* ((dir (fresh-dir "work/tls-tool"))
         (dist (merge-pathnames "dist/tls-tool/" dir))
         (certs (fresh-dir "certs"))
         (cert (native (merge-pathnames "cert.pem" certs)))
         (key (native (merge-pathnames "key.pem" certs))))
    (write-file (merge-pathnames "tls-tool.asd" dir) +tls-asd+)
    (write-file (merge-pathnames "src/main.lisp" dir) +tls-main+)
    (run-program (list "openssl" "req" "-x509" "-newkey" "rsa:2048" "-nodes"
                       "-keyout" key "-out" cert "-days" "1" "-subj" "/CN=localhost"))
    (out "  tls-tool.asd (src/main.lisp: a usocket listener on 127.0.0.1, a thread as the TLS~%  server with a throwaway self-signed certificate, the main thread as the client):~%")
    (show-file (merge-pathnames "tls-tool.asd" dir))
    (check (eql 0 (bundle dir '())) "cl-repo bundle exits 0")
    (show-tree dist :sizes t)
    (check (find-if (lambda (f) (search "lib/libssl" f)) (tree-files dist))
           "libssl and libcrypto are copied into lib/")
    (show-file (merge-pathnames "licenses/cl-stack-ssl/NOTICE" dist) :max 12)
    (check (and (member "licenses/cl-stack-ssl/LICENSE" (tree-files dist) :test #'string=)
                (member "licenses/cl-stack-ssl/NOTICE" (tree-files dist) :test #'string=))
           "cl-stack-ssl's LICENSE and NOTICE travel with its libraries (cl-repository#580)")
    (when (macos-p)
      (show-otool (merge-pathnames "lib/libssl.3.dylib" dist)))
    (let* ((there (copy-out dist "tls-tool"))
           (exe (merge-pathnames "tls-tool" there))
           (args (list cert key)))
      (out "~%  7a. Run from elsewhere, the store hidden:~%")
      (with-store-hidden ()
        (multiple-value-bind (code stdout)
            (run-exe exe args :max 12 :filter #'crash-line-p)
          (check (and (eql code 0) (search "OpenSSL: OpenSSL 3" stdout) (search "echo: ping" stdout))
                 "the bundled OpenSSL 3, the TLS round trip works, exit 0 (cl-repository#351)")
          (check (search "libssl: <tmp>/elsewhere/tls-tool/lib/" (scrub stdout))
                 "CFFI's libssl record names the bundled copy (cl-repository#350)")))
      (when (macos-p)
        (out "~%  7b. DYLD_PRINT_LIBRARIES: the ssl and crypto libraries in load order:~%")
        (multiple-value-bind (code stdout stderr)
            (run-program (list (native exe) cert key) :directory (cwd-elsewhere)
                                                      :env (clean-env '(("DYLD_PRINT_LIBRARIES" . "1")))
                                                      :env-mode :replace)
          (declare (ignore code stdout))
          (let ((libs (remove-if-not (lambda (l) (or (search "ssl" l) (search "crypto." l)))
                                     (loaded-libraries stderr))))
            (dolist (l libs) (out "    ~a~%" l))
            (let ((ours (position-if (lambda (l) (search "<tmp>/elsewhere/tls-tool/lib/libcrypto" l)) libs))
                  (libressl (position-if (lambda (l) (search "/usr/lib/libcrypto." l)) libs)))
              (check (and ours (or (null libressl) (< ours libressl)))
                     "the bundle's libcrypto loads before macOS's LibreSSL, so the OpenSSL symbols are its own"))))))
    (out "~%  7c. Control: the same system saved with plain sb-ext:save-lisp-and-die (no bundle),~%  which reopens each library from the path the build opened:~%")
    (let ((plain (merge-pathnames "plain/tls-tool" dir)))
      (ensure-directories-exist plain)
      (multiple-value-bind (code output)
          (cl-repo dir "run" "--" "sbcl" "--non-interactive" "--no-userinit"
                   "--eval" "(require \"asdf\")"
                   "--eval" "(asdf:load-system \"tls-tool\")"
                   "--eval" (format nil "(sb-ext:save-lisp-and-die ~s :executable t :toplevel (lambda () (sb-ext:exit :code (if (tls-tool:main) 0 1))))"
                                    (native plain)))
        (declare (ignore output))
        (out "  $ cl-repo run -- sbcl … --eval '(sb-ext:save-lisp-and-die \"plain/tls-tool\" …)'~%    [exit ~a]~%" code))
      (multiple-value-bind (code stdout)
          (run-exe plain (list cert key) :max 8 :filter #'crash-line-p)
        (check (and (eql code 0) (search "OpenSSL 3" stdout) (search "echo: ping" stdout))
               "the plain image: the same OpenSSL 3 and round trip, from the store's paths"))
      (out "  The bundle now matches the plain image, without the store.~%"))))
