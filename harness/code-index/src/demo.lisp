(in-package #:harness-demos-code-index)

;;; lisp-mcp's code index (egao1980/lisp-mcp#91, 0.18.0) on a generated root
;;; of *REPOS* repositories: the tools called in process, timed cold and warm;
;;; then the index kept on disk across restarts (#93, 0.29.0).

(defparameter *repos* 40)
(defparameter *files* 50)
(defparameter *helpers* 20 "Extra defuns per file, for bulk.")

(defvar *server* nil)

(defun call (tool &rest kvs)
  "Call TOOL. → (values text error-p)."
  (let ((result (mcp:call-tool *server* tool (apply #'mcp:json-object kvs))))
    (values (format nil "~{~A~}" (map 'list (lambda (c) (gethash "text" c)) (gethash "content" result)))
            (gethash "isError" result))))

(defun timed (tool &rest kvs)
  "Call TOOL. → (values milliseconds text error-p)."
  (let ((start (get-internal-real-time)))
    (multiple-value-bind (text error) (apply #'call tool kvs)
      (values (round (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second)
              text error))))

(defun edit-call (path locator code)
  (timed "edit" "path" path
         "edits" (vector (mcp:json-object "op" "replace" "locator" locator "code" code))))

(defun write-file (root name text)
  (let ((path (merge-pathnames name root)))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output :if-exists :supersede :external-format :utf-8)
      (write-string text out))
    path))

(defun read-file (root name)
  (uiop:read-file-string (merge-pathnames name root)))

(defun first-line (text)
  (subseq text 0 (or (position #\Newline text) (length text))))

(defun row (label ms &optional note)
  (format t "  ~40A ~6D ms~@[   ~A~]~%" label ms note))

(defun heap-mb ()
  #+sbcl (progn (sb-ext:gc :full t) (round (sb-kernel:dynamic-usage) (* 1024 1024)))
  #-sbcl nil)

(defun generate (root)
  "*REPOS* repositories under ROOT: a package, a macro file and *FILES* files each."
  (dotimes (r *repos*)
    (let ((dir (format nil "repo-~2,'0D/" r)))
      (write-file root (format nil "~A.git" dir) "gitdir: elsewhere")
      (write-file root (format nil "~Apackage.lisp" dir)
                  (format nil "(defpackage #:repo-~D~%  (:use #:cl)~%  (:export #:with-step~{ #:f~D~}))~%"
                          r (loop for i below *files* collect i)))
      (write-file root (format nil "~Amacros.lisp" dir)
                  (format nil "(in-package #:repo-~D)~%~%(defmacro with-step ((name) &body body)~%  `(progn (format t \"~~A~~%\" ,name) ,@body))~%" r))
      (dotimes (i *files*)
        (write-file root (format nil "~Asrc/f~D.lisp" dir i)
                    (format nil "(in-package #:repo-~D)~%~%(defun f~D (x)~%  (with-step (\"f~D\")~%    (+ x ~D)))~%~{~%(defun helper-~D (y)~%  (* y ~:*~D))~%~}"
                            r i i i (loop for k below *helpers* collect (+ (* i 100) k))))))))

(defun banner (title)
  (format t "~%======== ~A~%" title))

(defun package-count (text)
  (count-if (lambda (line) (eql 0 (search "REPO-" line)))
            (uiop:split-string text :separator '(#\Newline))))

(defun head-of (root path)
  "PATH's text up to its helpers."
  (let ((text (read-file root path)))
    (subseq text 0 (search "(defun helper" text))))

(defun cache-file (dir)
  "The one index file in DIR."
  (first (uiop:directory-files dir)))

(defun header-of (dir)
  "The first form of DIR's index file, cut short."
  (let ((line (first-line (uiop:read-file-string (cache-file dir)))))
    (if (> (length line) 110) (format nil "~A…" (subseq line 0 110)) line)))

(defun fresh-server (root &optional cache)
  "A new server on ROOT, as after a restart; CACHE the --index-cache directory."
  (setf *server* (if cache
                     (lisp-mcp:make-lisp-mcp-server :root root :tools "code" :index-cache cache)
                     (lisp-mcp:make-lisp-mcp-server :root root :tools "code"))))

(defun index-cache-scene (root cache)
  (banner "5. the index on disk (0.29.0, #93): a restarted server reads only what changed")
  (fresh-server root)
  (multiple-value-bind (ms text) (timed "source-find-definitions" "symbol" "repo-7:f3")
    (row "restart, no index file: cold" ms (first-line text)))
  (fresh-server root cache)
  (multiple-value-bind (ms text) (timed "source-find-definitions" "symbol" "repo-7:f3")
    (row "first run with --index-cache: cold" ms (first-line text)))
  (format t "  index file ~A, ~D KB~%  ~A~%" (file-namestring (cache-file cache))
          (round (with-open-file (in (cache-file cache)) (file-length in)) 1024) (header-of cache))
  (fresh-server root cache)
  (multiple-value-bind (ms text) (timed "source-find-definitions" "symbol" "repo-7:f3")
    (row "restart, index file loaded" ms (first-line text)))
  ;; a file changes while no server runs: the next one reads that file again
  (write-file root "repo-12/src/f6.lisp"
              (format nil "(in-package #:repo-12)~%~%(defun f6 (x)~%  (+ x 6))~%~%(defun added-later (x)~%  (list x))~%"))
  (sleep 2)
  (fresh-server root cache)
  (multiple-value-bind (ms text) (timed "source-find-definitions" "symbol" "added-later" "package" "repo-12")
    (row "restart after repo-12/src/f6.lisp changed" ms (first-line text)))
  ;; failure path: an index file from another version is ignored, no error, and written again
  (with-open-file (out (cache-file cache) :direction :output :if-exists :supersede)
    (format out "(:lisp-mcp-index :version \"0.0.1\" :lisp \"other\")~%(:file #.(error \"never read\"))~%"))
  (format t "  index file replaced by: ~A~%" (header-of cache))
  (fresh-server root cache)
  (multiple-value-bind (ms text error) (timed "source-find-definitions" "symbol" "repo-7:f3")
    (row "restart on a stale index file: read again" ms (format nil "isError ~A: ~A" error (first-line text))))
  (format t "  written again: ~A~%" (header-of cache))
  (fresh-server root cache)
  (multiple-value-bind (ms text) (timed "source-find-definitions" "symbol" "repo-7:f3")
    (row "restart, index file loaded" ms (first-line text))))

(defun scenes (root)
  (generate root)
  (format t "~D repositories, ~D Lisp files under <tmp>/~A~%"
          *repos* (* *repos* (+ 2 *files*)) (car (last (pathname-directory root))))
  ;; the index trusts a file older than the second it read it in; younger ones
  ;; are read again (a later write in that second keeps the date)
  (sleep 2)
  (setf *server* (lisp-mcp:make-lisp-mcp-server :root root :tools "code"))
  (format t "heap at start: ~@[~D MB~]~%" (heap-mb))

  (banner "1. source-find-definitions over the root: cold builds the index, warm reads the files naming the symbol")
  (dolist (label '("cold (index built)" "warm" "warm" "warm"))
    (multiple-value-bind (ms text) (timed "source-find-definitions" "symbol" "repo-7:f3")
      (row label ms (first-line text))))
  (multiple-value-bind (ms text) (timed "source-find-definitions" "symbol" "helper-705" "package" "repo-31")
    (row "warm, an unexported helper" ms (first-line text)))

  (banner "2. source-find-references and source-packages, warm")
  (multiple-value-bind (ms text) (timed "source-find-references" "symbol" "repo-7:with-step")
    (row "find-references repo-7:with-step" ms (first-line text)))
  (multiple-value-bind (ms text) (timed "source-packages")
    (row "source-packages" ms (format nil "~D packages" (package-count text))))

  (banner "3. edit: the repository's macros indent the new code")
  (let ((path "repo-05/src/f1.lisp")
        (code (format nil "(defun f1 (x)~%(with-step (\"one\")~%(* x 2)))")))
    (row "first edit in repo-05" (edit-call path "defun f1" code))
    (row "second edit" (edit-call path "defun f1" code))
    (row "third edit" (edit-call path "defun f1" code))
    (format t "~A" (head-of root path))
    ;; another file of the repository changes on disk: only it is read again
    (write-file root "repo-05/src/f2.lisp" (format nil "(in-package #:repo-5)~%~%(defun f2 (x)~%  (- x 2))~%"))
    (row "edit after f2.lisp changed on disk" (edit-call path "defun f1" code))
    ;; a new macro: indentation is learned again, from the macro file
    (write-file root "repo-05/macros.lisp"
                (format nil "~A~%(defmacro with-two (a b &body body)~%  `(list ,a ,b (progn ,@body)))~%"
                        (read-file root "repo-05/macros.lisp")))
    (row "edit after a new macro in macros.lisp"
         (edit-call path "defun f1" (format nil "(defun f1 (x)~%(with-two 1 2~%(* x 2)))")))
    (format t "~A" (head-of root path))
    (row "edit in another repository (repo-30)" (edit-call "repo-30/src/f0.lisp" "defun f0" code))
    (row "back in repo-05" (edit-call path "defun f1" code)))
  (format t "heap after: ~@[~D MB~]~%" (heap-mb))

  (banner "4. failure paths")
  ;; a file that cannot be read (not UTF-8) is reported, and the call goes on
  (with-open-file (out (merge-pathnames "repo-09/src/broken.lisp" root)
                       :direction :output :element-type '(unsigned-byte 8) :if-exists :supersede)
    (write-sequence #(40 255 254 41 10) out))
  (multiple-value-bind (ms text) (timed "source-find-definitions" "symbol" "repo-9:f4")
    (row "find-definitions with an unreadable file" ms)
    (format t "~A" text))
  ;; a path outside the root: the tool answers with an error...
  (multiple-value-bind (text error) (call "source-outline" "path" "../outside.lisp")
    (format t "  source-outline ../outside.lisp: isError ~A: ~A~%" error text))
  ;; ...and in process the condition is PATH-OUTSIDE-ROOT, here with a restart
  (let ((resolved
          (handler-bind ((lisp-mcp:path-outside-root
                           (lambda (c)
                             (format t "  condition ~S: ~A~%" (type-of c) c)
                             (invoke-restart 'use-inside "repo-00/package.lisp"))))
            (restart-case (lisp-mcp:resolve-project-path "../outside.lisp")
              (use-inside (path)
                :report "Resolve another path inside the root."
                (lisp-mcp:resolve-project-path path))))))
    (format t "  restart USE-INSIDE resolved: ~A~%" (enough-namestring resolved root))))

(defun run-demos ()
  "Run the scenes on a fresh root under the temporary directory, then delete it."
  (let* ((n (random 1000000 (make-random-state t)))
         (root (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "code-index-demo-~D/" n) (uiop:temporary-directory))))
         (cache (uiop:ensure-directory-pathname
                 (merge-pathnames (format nil "code-index-cache-~D/" n) (uiop:temporary-directory)))))
    (ensure-directories-exist root)
    (ensure-directories-exist cache)
    (setf root (truename root)
          cache (truename cache))
    (unwind-protect (progn (scenes root)
                      (index-cache-scene root cache))
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore)
      (uiop:delete-directory-tree cache :validate t :if-does-not-exist :ignore))))
