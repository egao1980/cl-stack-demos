;;;; Output helpers, the shared cases (cases.json) and child processes.

(in-package #:harness-demos-json-schema)

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")
(defvar *known-gaps* '() "Issues behind results that differ from the spec, already filed.")

(defun note-gap (issue)
  (pushnew issue *known-gaps* :test #'string=))

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun project-file (name)
  (asdf:system-relative-pathname "harness-demos-json-schema" name))

(defun read-json-file (path)
  (json:decode (uiop:read-file-string path :external-format :utf-8)))

(defun jget (object &rest keys)
  "Walk OBJECT (hash-tables) through KEYS."
  (dolist (k keys object)
    (setf object (and (hash-table-p object) (gethash k object)))))

(defun obj (&rest kvs)
  "A JSON object (equal hash) from KEY VALUE …"
  (let ((ht (make-hash-table :test #'equal)))
    (loop for (k v) on kvs by #'cddr do (setf (gethash k ht) v))
    ht))

(defun parse (text) (json:decode text))

(defun compact (value)
  "VALUE as one line of JSON."
  (json:encode value))

(defun short (text &optional (n 72))
  (let ((text (substitute #\Space #\Newline (princ-to-string text))))
    (if (> (length text) n) (concatenate 'string (subseq text 0 (1- n)) "…") text)))

(defun yes-no (valid)
  (cond ((stringp valid) "error") (valid "valid") (t "invalid")))

;;; Cases ---------------------------------------------------------------------------

(defvar *cases* nil "cases.json, decoded.")

(defun cases () (or *cases* (setf *cases* (read-json-file (project-file "cases.json")))))

(defun group (id)
  (find id (coerce (gethash "groups" (cases)) 'list)
        :key (lambda (g) (gethash "id" g)) :test #'string=))

(defun group-schema (g)
  (let ((s (gethash "schema" g)))
    (if (stringp s) (read-json-file (project-file s)) s)))

(defun group-instance (g id)
  (find id (coerce (gethash "instances" g) 'list)
        :key (lambda (i) (gethash "id" i)) :test #'string=))

(defun expected (instance draft fmt)
  "The spec's answer for INSTANCE (a boolean, or keyed by draft / off-on)."
  (let ((e (gethash "expect" instance)))
    (if (hash-table-p e)
        (or (and draft (multiple-value-bind (v found) (gethash draft e)
                         (and found (list v))))
            (multiple-value-bind (v found) (gethash (if fmt "on" "off") e)
              (and found (list v))))
        (list e))))

(defun draft-keyword (name)
  (cdr (assoc name '(("2020-12" . :2020-12) ("2019-09" . :2019-09)
                     ("draft-07" . :draft-07) ("draft-06" . :draft-06)
                     ("draft-04" . :draft-04))
              :test #'string=)))

(defun run-id (g instance draft fmt)
  (format nil "~a/~a~@[@~a~]~a" (gethash "id" g) (gethash "id" instance)
          (and (gethash "drafts" g) draft)
          (cond ((not (gethash "format" g)) "")
                (fmt " on")
                (t " off"))))

(defun group-registry (g)
  "A fresh registry with the group's registry documents in it."
  (let ((reg (js:make-schema-registry))
        (entries (gethash "registry" g)))
    (when entries
      (maphash (lambda (uri file) (js:register-schema uri (read-json-file (project-file file))
                                                      :registry reg))
               entries))
    reg))

(defun map-runs (fn)
  "Call FN with group, instance, draft (string or NIL), format flag and run id,
for every run in cases.json, in file order."
  (loop for g across (gethash "groups" (cases))
        do (dolist (draft (or (coerce (or (gethash "drafts" g) #()) 'list) '(nil)))
             (dolist (fmt (if (gethash "format" g) '(nil t) '(nil)))
               (loop for inst across (gethash "instances" g)
                     do (funcall fn g inst draft fmt (run-id g inst draft fmt)))))))

(defun our-result (g instance draft fmt)
  "T / NIL, or \"error: …\" when the schema did not compile."
  (handler-case
      (let ((v (js:compile-validator (group-schema g)
                                     :draft (and draft (draft-keyword draft))
                                     :registry (group-registry g)
                                     :format-assertion fmt)))
        (and (js:valid-instance-p v (gethash "data" instance)) t))
    (error (e) (format nil "error: ~a" (short e 60)))))

;;; Child processes -------------------------------------------------------------------

(defun sh (script directory &rest args)
  "Run /bin/sh -c SCRIPT with ARGS in DIRECTORY → exit code, output (stdout+stderr)."
  (multiple-value-bind (code output)
      (proc:run (list* "/bin/sh" "-c" (format nil "exec ~a </dev/null 2>&1" script) "sh" args)
                :directory (uiop:native-namestring directory)
                :output :string :timeout 600)
    (values code (or output ""))))

(defun json-lines (text)
  "The lines of TEXT that are JSON objects, decoded."
  (loop for line in (uiop:split-string text :separator '(#\Newline))
        when (and (plusp (length line)) (char= (char line 0) #\{))
          collect (json:decode line)))
