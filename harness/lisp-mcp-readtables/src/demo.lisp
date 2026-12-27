(in-package #:harness-demos-lisp-mcp-readtables)

;;; lisp-mcp 0.24.0 on lisp-source-protocol 0.5.0 (egao1980/lisp-mcp#135):
;;; files in another readtable's syntax are indexed and edited. Nothing is
;;; evaluated and no readtable is loaded: each region the standard readtable
;;; cannot read is one opaque form, kept as written.

(defvar *server* nil)

(defparameter *source*
  "(in-package #:wat-demo)

(named-readtables:in-readtable :interpol-syntax)

(defun greet (name)
  #?\"Hello ${name}, \\\"quoted\\\" (\")

(defun pairs ()
  (list [1, 2] {:a 1, :b 2}))

(eval-when (:compile-toplevel :load-toplevel :execute)
  (setf *readtable* (wasm-protocol:wat-readtable)))

(defparameter *add*
  '#w(func $add (param $a i32) (param $b i32) (result i32)
       ;; a comment with a stray ) in it
       (i32.add (local.get $a) (local.get $b))))

(defun add-module ()
  (wat #w(module (func (export \"add\") (result i32) (i32.const 0x2a)))))
")

(defun call (tool &rest kvs)
  "Call TOOL. -> (values text error-p)."
  (let ((result (mcp:call-tool *server* tool (apply #'mcp:json-object kvs))))
    (values (format nil "~{~A~}" (map 'list (lambda (c) (gethash "text" c)) (gethash "content" result)))
            (gethash "isError" result))))

(defun edit-call (path items &rest call-args)
  (apply #'call "edit" "path" path
         "edits" (map 'vector (lambda (kvs) (apply #'mcp:json-object kvs)) items)
         call-args))

(defun write-file (root name text)
  (let ((path (merge-pathnames name root)))
    (ensure-directories-exist path)
    (with-open-file (out path :direction :output :if-exists :supersede :external-format :utf-8)
      (write-string text out))
    path))

(defun read-file (root name)
  (uiop:read-file-string (merge-pathnames name root)))

(defun banner (title)
  (format t "~%======== ~A~%" title))

(defun show (label text)
  (format t "~A~%~A~&" label text))

(defun regions (text)
  "Texts of the :OPAQUE forms of TEXT, read by lisp-source-protocol."
  (let ((out '()))
    (src:walk-nodes (lambda (n) (when (eq (src:node-kind n) :opaque) (push (src:node-text n) out)))
                    (src:parsed-source-nodes (src:read-source text)))
    (nreverse out)))

(defun scenes (root)
  (let ((file "src/wat-demo.lisp"))
    (write-file root file *source*)
    (banner "1. The file, as written")
    (write-string *source*)
    (let ((before (regions *source*)))
      (format t "~%~D opaque regions:~%~{  ~S~%~}" (length before) before)
      (banner "2. source-outline, source-check, source-read, source-find-definitions")
      (show "source-outline:" (call "source-outline" "path" file))
      (show "source-check (rules none):" (call "source-check" "path" file "rules" "none"))
      (show "source-read (wat (:target _)):" (call "source-read" "path" file "locator" "(wat (:target _))"))
      (show "source-find-definitions add-module:"
            (call "source-find-definitions" "symbol" "add-module" "package" "wat-demo"))
      (banner "3. One batched edit around and on the regions (dry run diff, then written)")
      (let ((items '(("op" "insert" "locator" "(defparameter *add* _)" "where" "after"
                      "code" "(defparameter *sub* '#w(func $sub (result i32) (i32.const 1)))")
                     ("op" "wrap" "locator" "(wat _)" "head" "progn")
                     ("op" "move" "locator" "defun pairs" "target_locator" "defun add-module" "where" "after")
                     ("op" "insert" "locator" "(defun pairs ___)" "where" "after"
                      "code" "(defun more-pairs () [3, 4])")
                     ("op" "rename-symbol" "symbol" "wat-demo:greet" "new_name" "hello"))))
        (show "dry run:" (edit-call file items "dry_run" t "verbose" t))
        (multiple-value-bind (text error) (edit-call file items)
          (show (format nil "written (error: ~A):" error) text)))
      (let* ((after (read-file root file))
             (kept (remove-if-not (lambda (r) (search r after)) before)))
        (format t "~%~D of ~D original regions found byte for byte in the new file~%" (length kept) (length before))
        (format t "regions now: ~D~%" (length (regions after)))
        (show "source-check after:" (call "source-check" "path" file "rules" "none"))
        (banner "4. Failure path: a region the rule cannot close")
        ;; WAT's (; ;) block comment is not Lisp's: ; eats the rest of the
        ;; line, so the opaque rule finds no end for the region
        (multiple-value-bind (text error)
            (edit-call file '(("op" "replace" "locator" "(wat (:target _))" "code" "#w(module (; ) ;)")))
          (show (format nil "edit refused (error: ~A):" error) text))
        (format t "file unchanged: ~A~%" (string= after (read-file root file)))
        (format t "~%In process, the same edit through lisp-source-protocol:~%")
        (let* ((ps (src:read-source-file (merge-pathnames file root)))
               (node (src:locate ps "(wat (:target _))")))
          (handler-case (src:replace-node ps node "#w(module (; ) ;)")
            (src:edit-input-unreadable (c)
              (format t "  ~S: ~{~A~^; ~}~%" (type-of c)
                      (mapcar (lambda (d) (format nil "~(~A~) ~A" (src:diagnostic-kind d)
                                                  (substitute #\Space #\Newline (src:diagnostic-message d))))
                              (src:edit-input-diagnostics c)))))
          (format t "~%A stale hash is a condition with a CONTINUE restart; the region edit then goes through:~%")
          (handler-bind ((src:stale-source
                           (lambda (c)
                             (format t "  ~S: expected ~A, file is ~A; restarts: ~{~A~^, ~}~%"
                                     (type-of c) (src:stale-source-expected c) (src:stale-source-actual c)
                                     (mapcar #'restart-name (compute-restarts c)))
                             (continue c))))
            (let ((result (src:commit-plan (src:replace-node ps node "#w(module (func $b (result i32) (i32.const 7)))")
                                           :dry-run t :expected-hash "0000000000000000")))
              (format t "  dry-run diff after CONTINUE:~%~A~&" (src:edit-result-diff result)))))))))

(defparameter *issue-137-file*
  "(in-package :cl-user)

(defun plain (x) (1+ x))

(defvar *m* #w(module (func $f (result i32) (i32.const 0x1))))

(defun after (y) (* 2 y))
")

(defun scene-137 (root)
  "lisp-mcp#137: the file whose source-check killed the shared 0.24.0 server.
It sat in no repository, so the check read every Lisp file under the root
(a home directory: 159 MB of source). Here: the file plus 300 others, no
.git; lisp-mcp 0.24.1 bounds such a scan (48 MB of source, heap under 60%)."
  (banner "5. lisp-mcp#137: the crash file, in no repository, beside 300 other files")
  (write-file root "probe.lisp" *issue-137-file*)
  (dotimes (i 300)
    (write-file root (format nil "other/f~3,'0D.lisp" i)
                (format nil "(defun f~D (x) (list x ~D))~%(defmacro m~D (&body b) `(progn ,@b))~%" i i i)))
  (write-string *issue-137-file*)
  (let ((start (get-internal-real-time)))
    (show "source-check (all rules, reads the 300 others):" (call "source-check" "path" "probe.lisp"))
    (multiple-value-bind (text error)
        (edit-call "probe.lisp" '(("op" "replace" "locator" "(defun after ___)" "code" "(defun after (y) (* 3 y))")))
      (show (format nil "edit next to the region (error: ~A):" error) text))
    (format t "region kept byte for byte: ~A~%"
            (and (search "#w(module (func $f (result i32) (i32.const 0x1)))" (read-file root "probe.lisp")) t))
    (format t "server still answering: ~A~%"
            (and (search "defun after" (call "source-outline" "path" "probe.lisp")) t))
    (format t "both calls took under 60 s: ~A~%"
            (< (- (get-internal-real-time) start) (* 60 internal-time-units-per-second)))))

;;; lisp-mcp 0.35.0 (#201): with an image, a form is compiled in the syntax its
;;; file selects.

(defparameter *readtable-file*
  "(defpackage #:bracket-demo (:use #:cl) (:export #:read-vector #:corners))
(in-package #:bracket-demo)

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defun read-vector (stream char)
    (declare (ignore char))
    (cons 'vector (read-delimited-list #\\] stream t))))

(named-readtables:defreadtable :brackets
  (:merge :standard)
  (:macro-char #\\[ #'read-vector)
  (:syntax-from :standard #\\) #\\]))
")

(defparameter *bracket-file*
  "(in-package #:bracket-demo)
(named-readtables:in-readtable :brackets)

(defun corners (w h)
  [[0 0] [w 0] [w h] [0 h]])
")

(defun scene-201 (root)
  (banner "6. lisp-mcp#201: repl-compile and edit compile:true use the file's readtable")
  (write-file root "readtable.lisp" *readtable-file*)
  (write-file root "corners.lisp" *bracket-file*)
  (write-string *bracket-file*)
  (let ((text (call "repl-spawn" "name" "demo")))
    (unless (search "common-lisp " text) (error "No image: ~A" text)))
  (unwind-protect
       (flet ((image (code) (string-trim '(#\Newline) (call "repl-eval" "code" code))))
         (format t "~%The image has no :brackets readtable yet: its own error comes back.~%")
         (let ((text (image (format nil "(progn ~{(asdf:load-asd ~S) ~}(asdf:load-system \"named-readtables\") (find-package \"NAMED-READTABLES\"))"
                                    ;; this image's ASDF finds them, the spawned one's does not
                                    (loop for system in '("mgl-pax-bootstrap" "named-readtables")
                                          collect (namestring (asdf:system-source-file system)))))))
           (unless (search "#<PACKAGE" text) (error "named-readtables did not load: ~A" text)))
         (image "(defpackage #:bracket-demo (:use #:cl))")
         (let ((text (call "repl-compile" "path" "corners.lisp" "locator" "defun corners")))
           (format t "~A~%" (subseq text 0 (position #\Newline text)))
           (assert (search "DEBUGGER" text)))
         (call "debug-invoke-restart" "restart" 0)
         (call "repl-compile" "path" "readtable.lisp")
         (show "With it, repl-compile of corners:"
               (call "repl-compile" "path" "corners.lisp" "locator" "defun corners"))
         (let ((value (image "(bracket-demo:corners 4 3)")))
           (format t "(corners 4 3) ~A~%" value)
           (assert (search "#(#(0 0) #(4 0) #(4 3) #(0 3))" value)))
         (show "edit with compile: true:"
               (edit-call "corners.lisp"
                          '(("op" "replace" "locator" "(defun corners ___)"
                             "code" "(defun corners (w h) [[0 0] [w h]])"))
                          "compile" t))
         (let ((value (image "(bracket-demo:corners 4 3)")))
           (format t "(corners 4 3) ~A~%" value)
           (assert (search "#(#(0 0) #(4 3))" value)))
         (let ((value (image "(symbol-name '[a)")))
           (format t "The image's own readtable is as before: '[a names ~A~%" value)
           (assert (search "\"[A\"" value))))
    (call "repl-disconnect")))

(defun run-demos ()
  (flet ((in-fresh-root (function &rest server-keys)
           (let ((root (uiop:ensure-directory-pathname
                        (merge-pathnames (format nil "lisp-mcp-readtables-~D/" (random 1000000 (make-random-state t)))
                                         (uiop:temporary-directory)))))
             (ensure-directories-exist root)
             (let ((*server* (apply #'lisp-mcp:make-lisp-mcp-server :root root server-keys)))
               (unwind-protect (funcall function root)
                 (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))))
    (in-fresh-root #'scenes :tools "code")
    (in-fresh-root #'scene-137 :tools "code")
    (in-fresh-root #'scene-201)
    (values)))
