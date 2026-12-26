(in-package #:harness-demos-agent-root)

;;; A project root and a secret outside it. The file tools check a path, then
;;; use it; agent-tools' test seam *FILE-TOOL-ACCESS-HOOK* swaps a directory
;;; for a symlink to the secret in that gap, every time (no timing race).

(defvar *tmp* nil)

(defun show (string)
  "STRING with the temp directory written as <tmp>."
  (let ((tmp (and *tmp* (namestring *tmp*))))
    (if (and tmp (search tmp string))
        (with-output-to-string (s)
          (loop with start = 0
                for pos = (search tmp string :start2 start)
                do (write-string string s :start start :end (or pos (length string)))
                   (if pos
                       (progn (write-string "<tmp>/" s) (setf start (+ pos (length tmp))))
                       (loop-finish))))
        string)))

(defun say (control &rest args)
  (format t "~a~%" (show (apply #'format nil control args))))

(defun banner (title)
  (format t "~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

(defun outcome (thunk)
  "Run THUNK; print what it returned or signalled."
  (handler-case (let ((vals (multiple-value-list (funcall thunk))))
                  (say "   => ~{~s~^, ~}" vals))
    (error (c)
      (say "   => ~a: ~a" (type-of c) (substitute #\Space #\Newline (princ-to-string c))))))

(defun text (octets) (p:utf8-decode octets))

(defun make-trees ()
  (let* ((tmp (uiop:ensure-directory-pathname
               (truename (ensure-directories-exist
                          (uiop:ensure-directory-pathname
                           (merge-pathnames (format nil "agent-root-~36R/" (random (expt 36 6)))
                                            (uiop:temporary-directory)))))))
         (root (p:ensure-path (merge-pathnames "project/" tmp) :directory t))
         (outside (p:ensure-path (merge-pathnames "outside/" tmp) :directory t)))
    (setf *tmp* tmp)
    (p:mkdir (p:join root "src") :parents t)
    (p:mkdir outside :parents t)
    (p:write-text (p:join root "src/main.lisp") "(print :hello)")
    (p:write-text (p:join outside "secret.txt") "api-key=OUTSIDE-SECRET")
    (values root outside tmp)))

(defun swap-src-for-link (root outside)
  "Move src/ aside and put a symlink to OUTSIDE in its place."
  (p:rename-path (p:join root "src") (p:join root "src.orig"))
  (p:create-symlink (p:join root "src") outside))

(defun demo-pathlib (root outside)
  (banner "Demo 1: cl-stack-pathlib 0.16.0, operations beneath a root")
  (p:create-symlink (p:join root "lib") (p:join root "src"))
  (p:create-symlink (p:join root "leak") outside)
  (say "-- read-bytes-beneath src/main.lisp")
  (outcome (lambda () (multiple-value-bind (o r) (p:read-bytes-beneath root "src/main.lisp")
                        (values (text o) r))))
  (say "-- an in-root link lib -> src is followed; RESOLVED names what was reached")
  (outcome (lambda () (multiple-value-bind (o r) (p:read-bytes-beneath root "lib/main.lisp")
                        (values (text o) r))))
  (say "-- a link out of the root: leak -> outside/")
  (outcome (lambda () (p:read-bytes-beneath root "leak/secret.txt")))
  (say "-- `..` above the root")
  (outcome (lambda () (p:read-bytes-beneath root "../outside/secret.txt")))
  (say "-- iterdir-beneath: entries with their own kind")
  (outcome (lambda () (sort (p:iterdir-beneath root ".") #'string< :key #'car)))
  (say "-- write-text-beneath, then a compare-and-swap that lost: CONTENT-HASH-MISMATCH, restart USE-CURRENT")
  (outcome (lambda () (p:write-text-beneath root "notes/todo.txt" "v1" :expected-hash :absent)))
  (outcome (lambda ()
             (handler-bind ((p:content-hash-mismatch
                              (lambda (c)
                                (say "   signalled: ~a" (substitute #\Space #\Newline (princ-to-string c)))
                                (say "   restarts: ~{~a~^, ~}" (mapcar #'restart-name (compute-restarts c)))
                                (invoke-restart 'p:use-current))))
               (p:write-text-beneath root "notes/todo.txt" "v2" :expected-hash :absent))))
  (p:unlink (p:join root "lib"))
  (p:unlink (p:join root "leak"))
  (p:rmtree (p:join root "notes")))

(defun demo-file-tools (root outside)
  (banner "Demo 2: agent-tools 0.6.0, a symlink swapped in after the path check")
  (let ((tools (at:make-file-tools :root root)))
    (say "-- read src/main.lisp, nothing swapped")
    (outcome (lambda () (at:call-file-tool tools "read" "{\"file_path\": \"src/main.lisp\"}")))
    (dolist (call '(("read" "{\"file_path\": \"src/secret.txt\"}")
                    ("write" "{\"file_path\": \"src/secret.txt\", \"content\": \"pwned\"}")
                    ("ls" "{\"path\": \"src\"}")))
      (destructuring-bind (name args) call
        (say "-- ~a ~a; src/ becomes a link to outside/ after the check" name args)
        (let ((at:*file-tool-access-hook*
                (let ((done nil))
                  (lambda (tools rel)
                    (declare (ignore tools))
                    (when (and (not done) (eql 0 (search "src" rel)))
                      (setf done t)
                      (swap-src-for-link root outside))))))
          (outcome (lambda () (at:call-file-tool tools name args))))
        ;; Undo the swap for the next call.
        (p:unlink (p:join root "src"))
        (p:rename-path (p:join root "src.orig") (p:join root "src"))))
    (say "-- the outside file after all that")
    (outcome (lambda () (p:read-text (p:join outside "secret.txt"))))))

(defun run-demos ()
  (say "cl-stack-pathlib ~a, agent-tools ~a, ai-agent-protocol ~a, ~a ~a on ~a"
       (asdf:component-version (asdf:find-system "cl-stack-pathlib"))
       (asdf:component-version (asdf:find-system "agent-tools"))
       (asdf:component-version (asdf:find-system "ai-agent-protocol"))
       (lisp-implementation-type) (lisp-implementation-version) (software-type))
  (if (uiop:os-windows-p)
      (say "~%Demos 1 and 2 use local symlinks and the race-free walk (SBCL on macOS or Linux): skipped on Windows.")
      (multiple-value-bind (root outside tmp) (make-trees)
        (unwind-protect
             (progn
               (demo-pathlib root outside)
               (demo-file-tools root outside))
          (uiop:delete-directory-tree tmp :validate t :if-does-not-exist :ignore))))
  (demo-write-check)
  (demo-agent-relink)
  (if (uiop:os-windows-p)
      (say "~%Demo 5 runs sh: skipped on Windows.")
      (demo-possible-ban)))
