(in-package #:harness-demos-lisp-mcp-interface)

;;; lisp-mcp 0.31.0 (egao1980/lisp-mcp#153): a host built only on what
;;; lisp-mcp exports. No lm:: anywhere in this file.

(defun banner (title)
  (format t "~%======== ~A~%" title))

(defun show (label text &key (lines 10))
  "Print LABEL and the first LINES lines of TEXT."
  (let* ((all (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline)))
         (cut (subseq all 0 (min lines (length all)))))
    (format t "~A~%~{  ~A~%~}~:[~;  ... (~D more lines)~%~]" label cut (> (length all) lines)
            (- (length all) (length cut)))))

(defun args (&rest kvs)
  "A string-keyed argument table, as a tool handler takes it."
  (let ((table (make-hash-table :test 'equal)))
    (loop for (k v) on kvs by #'cddr do (setf (gethash k table) v))
    table))

(defun run-tool (state name &rest kvs)
  "Run tool NAME on STATE in process: its served handler with *STATE* bound."
  (let ((lm:*state* state)
        (lm:*server* nil))
    (funcall (lm:served-handler (lm:find-tool name)) (apply #'args kvs))))

(defun make-project ()
  (let ((root (uiop:ensure-directory-pathname
               (merge-pathnames (format nil "lisp-mcp-interface-~D/" (random 1000000 (make-random-state t)))
                                (uiop:temporary-directory)))))
    (ensure-directories-exist root)
    (with-open-file (out (merge-pathnames "shapes.lisp" root) :direction :output :if-exists :supersede)
      (format out "(in-package #:cl-user)~%~%(defun area (w h)~%  \"W times H.\"~%  (* w h))~%~%(defvar *unit* :cm)~%"))
    root))

(defun read-limit (table)
  "The `limit` argument of TABLE, an integer. A bad value signals BAD-ARGUMENT;
the USE-DEFAULT restart returns 10 instead."
  (restart-case (lm:arg-int table "limit" 10)
    (use-default ()
      :report "Use the default limit, 10."
      10)))

(defun pid-alive-p (pid)
  (zerop (nth-value 2 (uiop:run-program (list "kill" "-0" (princ-to-string pid))
                                        :ignore-error-status t :error-output nil))))

(defun image-pid (state)
  "The pid repl-list shows for the spawned image."
  (let* ((text (run-tool state "repl-list"))
         (at (search "pid " text)))
    (and at (parse-integer text :start (+ at 4) :junk-allowed t))))

(defun scenes (root)
  (let* ((state (lm:make-state :root root))
         (lm:*state* state))
    (banner "1. The catalog")
    (let* ((tools (lm:tool-catalog))
           (groups (remove-duplicates (mapcar #'lm:tool-def-group tools) :from-end t)))
      (format t "~D tools in ~D groups~%" (length tools) (length groups))
      (dolist (group groups)
        (let ((names (mapcar #'lm:tool-def-name
                             (remove group tools :key #'lm:tool-def-group :test-not #'eq))))
          (format t "  ~(~A~) (~D): ~{~A~^ ~}~%" group (length names)
                  (subseq names 0 (min 4 (length names)))))))
    (let ((tool (lm:find-tool "source-outline")))
      (format t "source-outline: group ~(~A~), read-only hint ~A~%  ~A~%"
              (lm:tool-def-group tool)
              (let ((a (lm:tool-def-annotations tool))) (and a (gethash "readOnlyHint" a)))
              (first (uiop:split-string (lm:tool-def-description tool) :separator '(#\Newline)))))
    (format t "state offers groups: ~(~{~A~^ ~}~)~%" (lm:state-tool-groups state))

    (banner "2. A tool run in process: source-outline, then source-read")
    (show "source-outline shapes.lisp" (run-tool state "source-outline" "path" "shapes.lisp"))
    (show "source-read defun area" (run-tool state "source-read" "path" "shapes.lisp" "locator" "defun area"))
    (multiple-value-bind (parsed name) (lm:read-project-file "shapes.lisp")
      (declare (ignore parsed))
      (format t "read-project-file: ~A~%" name))

    (banner "3. Arguments: lisp-mcp's readers")
    (let ((table (args "path" "shapes.lisp" "verbose" t "limit" 25)))
      (format t "arg-string path = ~S, arg-bool verbose = ~S, arg-int limit = ~S~%"
              (lm:arg-string table "path") (lm:arg-bool table "verbose") (read-limit table)))

    (banner "4. Failure path: BAD-ARGUMENT and a restart")
    (let ((table (args "limit" "12abc")))
      (handler-case (read-limit table)
        (lm:bad-argument (c)
          (format t "handler-case: ~A (a ~(~A~), a lisp-mcp-error: ~A)~%"
                  c (type-of c) (typep c 'lm:lisp-mcp-error))))
      (format t "handler-bind + use-default: limit = ~S~%"
              (handler-bind ((lm:bad-argument
                               (lambda (c)
                                 (format t "  restarts: ~{~(~A~)~^ ~}~%"
                                         (mapcar #'restart-name
                                                 (remove-if-not #'restart-name (compute-restarts c))))
                                 (invoke-restart 'use-default))))
                (read-limit table))))
    (format t "a tool error result: ~A~%"
            (handler-case (run-tool state "source-read" "path" "missing.lisp" "locator" "defun x")
              (lm:lisp-mcp-error (c) (format nil "~(~A~): ~A" (type-of c) c))))

    (banner "5. close-state: a spawned image is killed")
    (show "repl-spawn img" (run-tool state "repl-spawn" "name" "img") :lines 1)
    (show "repl-eval (+ 1 2)" (run-tool state "repl-eval" "connection" "img" "code" "(+ 1 2)"))
    (let ((pid (image-pid state)))
      (format t "connections: ~{~A~^ ~}; default ~A; image pid ~D alive: ~A~%"
              (connection-names state) (lm:state-default-connection state)
              pid (pid-alive-p pid))
      (format t "close-state -> ~S~%" (lm:close-state state))
      (loop repeat 50 while (pid-alive-p pid) do (sleep 0.1))
      (format t "after close-state: connections ~S; pid ~D alive: ~A~%"
              (connection-names state) pid (pid-alive-p pid))
      (format t "close-state again -> ~S~%" (lm:close-state state))
      (format t "repl-eval on img now: ~A~%"
              (handler-case (run-tool state "repl-eval" "connection" "img" "code" "1")
                (lm:lisp-mcp-error (c) (format nil "~(~A~): ~A" (type-of c) c)))))))

(defun connection-names (state)
  "Connection names of STATE, read under its lock."
  (let ((names '()))
    (bt2:with-lock-held ((lm:state-lock state))
      (maphash (lambda (k v) (declare (ignore v)) (push k names)) (lm:state-entries state)))
    (sort names #'string<)))

(defun run-demos ()
  (let ((root (make-project)))
    (unwind-protect (scenes root)
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))
    (format t "~%done~%")))
