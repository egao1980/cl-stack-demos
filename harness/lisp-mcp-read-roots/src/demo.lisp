(in-package #:harness-demos-lisp-mcp-read-roots)

;;; lisp-mcp 0.30.0 (egao1980/lisp-mcp#172): read-only roots. The read root is
;;; the installed source of a published system, as cl-repo put it on disk.

(defvar *server*)

(defun call (tool &rest kvs)
  "Call TOOL. -> (values text error-p)."
  (let ((result (mcp:call-tool *server* tool (apply #'mcp:json-object kvs))))
    (values (format nil "~{~A~}" (map 'list (lambda (c) (gethash "text" c)) (gethash "content" result)))
            (gethash "isError" result))))

(defun banner (title)
  (format t "~%======== ~A~%" title))

(defun show (label text &key (lines 12))
  "Print LABEL and the first LINES lines of TEXT."
  (let* ((all (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline)))
         (cut (subseq all 0 (min lines (length all)))))
    (format t "~A~%~{  ~A~%~}~:[~;  … (~D more lines)~%~]" label cut (> (length all) lines)
            (- (length all) (length cut)))))

(defun call-shown (label tool &rest kvs)
  (multiple-value-bind (text error-p) (apply #'call tool kvs)
    (show (format nil "~A~:[~; [tool error]~]" label error-p) text)
    (values text error-p)))

(defun published-root ()
  "The installed source directory of lisp-source-protocol: a read root."
  (truename (asdf:system-source-directory "lisp-source-protocol")))

(defun make-project ()
  (let ((root (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "lisp-mcp-read-roots-~D/" (random 1000000 (make-random-state t)))
                                (uiop:temporary-directory)))))
    (ensure-directories-exist root)
    (with-open-file (out (merge-pathnames "own.lisp" root) :direction :output :if-exists :supersede)
      (format out "(in-package #:cl-user)~%~%(defun own-fn ()~%  :mine)~%"))
    root))

(defun scenes (root lib)
  (let ((file (namestring (merge-pathnames "src/conditions.lisp" lib))))
    (banner "1. Roots")
    (format t "project root:  ~A~%read root:     ~A~%file:          ~A~%" root lib file)
    (banner "2. source-outline on the published file, by absolute path")
    (call-shown "source-outline" "source-outline" "path" file)
    (banner "3. source-read one form")
    (call-shown "source-read (:nth 1 (define-condition ___))" "source-read" "path" file
                "locator" "(:nth 1 (define-condition ___))")
    (banner "4. source-check")
    (call-shown "source-check" "source-check" "path" file :lines 6)
    (banner "5. Failure path: edit refuses the read root")
    (let ((before (uiop:read-file-string file)))
      (multiple-value-bind (text error-p)
          (call-shown "edit (delete the first define-condition)" "edit" "path" file
                      "edits" (vector (mcp:json-object "op" "delete" "locator" "(:nth 1 (define-condition ___))")))
        (format t "tool error: ~A; says read-only: ~A; file unchanged: ~A~%"
                (and error-p t) (and (search "read-only" text) t)
                (string= before (uiop:read-file-string file)))))
    (banner "6. source-find-* do not scan the read root")
    (call-shown "source-find-definitions own-fn (project)" "source-find-definitions" "symbol" "own-fn" :lines 4)
    (call-shown "source-find-definitions lisp-source-error (read root)" "source-find-definitions"
                "symbol" "lisp-source-protocol:lisp-source-error" :lines 4)))

(defun scene-without (root lib)
  (banner "7. The same server without --read-root")
  (let ((*server* (lisp-mcp:make-lisp-mcp-server :root root :tools "code")))
    (call-shown "source-outline" "source-outline" "path" (namestring (merge-pathnames "src/conditions.lisp" lib))
                :lines 4)))

(defun scene-cli ()
  (banner "8. The option on the command line")
  (let ((help (with-output-to-string (*standard-output*)
                (lisp-mcp:main :args '("--help")))))
    (show "lisp-mcp --help, the --read-root line"
          (or (find-if (lambda (line) (search "--read-root" line))
                       (uiop:split-string help :separator '(#\Newline)))
              "(missing)"))))

(defun run-demos ()
  (let ((root (make-project))
        (lib (published-root)))
    (unwind-protect
         (progn
           (let ((*server* (lisp-mcp:make-lisp-mcp-server :root root :read-roots (list lib) :tools "code")))
             (scenes root lib))
           (scene-without root lib)
           (scene-cli))
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))
    (values)))
