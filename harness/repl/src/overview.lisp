;;;; Sections 1 and 2: every runtime through the same calls, and the capability
;;;; matrix read from the live connections.

(in-package #:harness-demos-repl)

(defun runtime-variable (runtime)
  "The variable name the transcript uses for RUNTIME's connection."
  (intern (symbol-name (runtime-key runtime)) '#:harness-demos-repl))

(defun one-plus-two (language)
  "\"1 + 2\" in LANGUAGE (a CONNECTION-INFO-LANGUAGE keyword)."
  (case language
    (:common-lisp "(+ 1 2)")
    (:shell "echo $((1 + 2))")
    (t "1 + 2")))

(defun open-all (&key announce)
  (dolist (runtime *runtimes*)
    (unless (or (runtime-conn runtime) (runtime-reason runtime))
      (when announce (out "~%"))
      (open-runtime runtime :announce (and announce (runtime-variable runtime)))
      (when (and announce (runtime-conn runtime))
        (first-contact runtime)))))

(defun first-contact (runtime)
  "Evaluate 1 + 2 and ask what the session is."
  (let* ((conn (runtime-conn runtime))
         (var (runtime-variable runtime))
         (info (repl-connection-info conn))
         (code (one-plus-two (connection-info-language info)))
         (result (show-step `(repl-eval ,var ,code) (lambda () (repl-eval conn code)))))
    (check (and (typep result 'eval-result)
                (or (equal (eval-result-values result) '("3"))
                    (search "3" (eval-result-output result))))
           (format nil "1 + 2 is 3 in ~(~a~)" (runtime-key runtime)))
    (show-step `(repl-connection-info ,var) (lambda () info))))

(defsection 1 "One API, many runtimes"
  (note "Each session is a process of its own. The calls are the same generic functions.")
  (open-all :announce t)
  (out "~%")
  (note "A shell's value is the exit status; what the command printed is the output.")
  (let ((missing (remove nil *runtimes* :key #'runtime-reason)))
    (when missing
      (note "Not here: ~{~a~^; ~}."
            (mapcar (lambda (r) (format nil "~(~a~) (~a)" (runtime-key r) (runtime-reason r)))
                    missing))))
  (scene "The Lisp image, where the protocol started: the debugger is a value"
    (let ((lisp (session :lisp)))
      (show (repl-compile-string lisp "(defun share (count total) (/ count total))"
                                 :filename (work-file "share.lisp")))
      (check (stopped-p (show (repl-eval lisp "(+ 1 (share 1 0))"))) "the error is a debugger-state")
      (show (repl-backtrace lisp :end 3))
      (note "Lisp has restarts of its own. The other runtimes get ABORT plus RETRY or CONTINUE.")
      (show (repl-invoke-restart lisp 0))
      (note "A compiler note and a definition carry a source location:")
      (let* ((result (show (repl-compile-string lisp "(defun half (x) (/ x 2 unknown-variable))"
                                                :filename (work-file "share.lisp"))))
             (note (first (compile-result-notes result))))
        (check (and note (compiler-note-location note)
                    (source-location-file (compiler-note-location note)))
               "the Lisp compiler note has a file (repl-protocol:parse-location)"))
      (let ((found (show (repl-find-definitions lisp "share"))))
        (check (and found (xref-entry-location (first found))
                    (source-location-file (xref-entry-location (first found))))
               "the Lisp definition has a file (repl-protocol:parse-location)")))))

;;; The matrix ------------------------------------------------------------------

(defparameter *capability-groups*
  '((:eval . "Eval") (:load-unit . "Load") (:compile-string . "Redefine")
    (:break-on-error . "Debug") (:restarts . "Resume") (:inspect . "Inspect")
    (:describe . "Look-up") (:trace-function . "Trace") (:threads . "Runtime"))
  "First capability of each group of the repl-protocol README table, and the group's name.")

(defun capability-rows (runtimes)
  "Rows of the matrix: one per known capability, a title row before each group, totals last."
  (let ((sets (mapcar (lambda (r) (repl-capabilities (runtime-conn r))) runtimes)))
    (append
     (loop for capability in (known-capabilities)
           for group = (cdr (assoc capability *capability-groups*))
           when group collect (cons group (mapcar (constantly "") runtimes))
           collect (cons (format nil "  ~(~s~)" capability)
                         (mapcar (lambda (set) (if (member capability set) "yes" "·")) sets)))
     (list (cons (format nil "of ~d" (length (known-capabilities)))
                 (mapcar (lambda (set)
                           (princ-to-string (count-if (lambda (c) (member c (known-capabilities))) set)))
                         sets))))))

(defun refused-operations (conn)
  "Protocol functions whose capability CONN does not have."
  (loop for capability in (known-capabilities)
        unless (repl-capability-p conn capability)
          append (capability-operations capability)))

(defsection 2 "The capability matrix, measured"
  (open-all)
  (let ((runtimes (live-runtimes)))
    (note "Every cell is (repl-capability-p connection capability) of a running session.")
    (note "Rows: (repl-protocol:known-capabilities), in the groups of the repl-protocol README.")
    (out "~%")
    (print-table (cons "capability" (mapcar #'runtime-column runtimes))
                 (capability-rows runtimes))
    (out "~%")
    (pause 3)
    (dolist (runtime runtimes)
      (let ((info (repl-connection-info (runtime-conn runtime))))
        (out "  ~6a = ~a~@[ ~a~]~@[  (~{~a~^, ~})~]~%" (runtime-column runtime)
             (connection-info-implementation info) (connection-info-version info)
             (and (not (eq (connection-info-language info) :common-lisp))
                  (connection-info-features info)))))
    (dolist (runtime *runtimes*)
      (when (runtime-reason runtime)
        (out "  ~6a   no column: ~a~%" (runtime-column runtime) (runtime-reason runtime))))
    (dolist (runtime runtimes)
      (let ((unknown (set-difference (repl-capabilities (runtime-conn runtime)) (known-capabilities))))
        (check (null unknown)
               (format nil "~(~a~) claims only known capabilities (extra: ~(~s~))"
                       (runtime-key runtime) unknown))))
    (pause 2))
  (scene "An operation without its capability refuses"
    (let* ((runtime (or (find-if #'runtime-conn (mapcar #'runtime '(:sh :bash3 :bash :python))) (skip "no session")))
           (conn (runtime-conn runtime))
           (var (runtime-variable runtime))
           (refused (refused-operations conn)))
      (note "~(~a~) lacks ~d of the ~d capabilities. These ~d operations signal repl-not-supported:"
            var
            (- (length (known-capabilities)) (length (repl-capabilities conn)))
            (length (known-capabilities)) (length refused))
      (indent (format nil "~{~<~%~1,84:;~(~a~)~>~^ ~}" refused))
      (flet ((refusal (form thunk)
               (when (member (first form) refused)
                 (show-refusal-step form thunk 'repl-not-supported))))
        (refusal `(repl-backtrace ,var) (lambda () (repl-backtrace conn)))
        (refusal `(repl-inspect ,var "HOME") (lambda () (repl-inspect conn "HOME")))
        (refusal `(repl-find-definitions ,var "ls") (lambda () (repl-find-definitions conn "ls")))
        (refusal `(repl-xref ,var :calls "ls") (lambda () (repl-xref conn :calls "ls"))))
      (show-step `(repl-capability-p ,var :find-definitions)
                 (lambda () (repl-capability-p conn :find-definitions)))
      (show-step `(operation-capability 'repl-find-definitions)
                 (lambda () (operation-capability 'repl-find-definitions))))))
