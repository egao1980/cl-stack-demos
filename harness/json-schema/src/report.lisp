;;;; Sections 8 to 10: the official test suite, the cross-check against ajv,
;;;; @hyperjump/json-schema and python-jsonschema, the benchmark. RUN-DEMOS.

(in-package #:harness-demos-json-schema)

;;; 8. JSON-Schema-Test-Suite ------------------------------------------------------------

(defparameter *suite-drafts* '((2020 :2020-12 "draft2020-12") (2019 :2019-09 "draft2019-09")
                               (7 :draft-07 "draft7") (6 :draft-06 "draft6") (4 :draft-04 "draft4")))

(defun suite-dir ()
  (asdf:system-relative-pathname "schema-protocol-json" "tests/suite/validation/tests/"))

(defun compatible-p (compat version)
  "Suite README: COMPAT is a disjunction of ranges, smallest first."
  (if (null compat)
      t
      (let ((ok t))
        (dolist (raw (uiop:split-string compat :separator ",") ok)
          (let* ((c (string-trim " " raw))
                 (op (cond ((uiop:string-prefix-p "<=" c) "<=")
                           ((uiop:string-prefix-p "=" c) "=")
                           (t "")))
                 (v (parse-integer c :start (length op))))
            (setf ok (cond ((string= op "") (>= version v))
                           ((string= op "<=") (<= version v))
                           (t (= version v))))
            (when (<= version v) (return ok)))))))

(defun suite-file (path version draft counts optional)
  "Run one suite file; add pass / total to COUNTS (a plist :required :optional :format)."
  (let ((doc (read-json-file path)))
    (loop for tc across (gethash "tests" doc)
          for tags = (coerce (gethash "tags" tc #()) 'list)
          for assertion = (and (member "format-assertion" tags :test #'string=) t)
          for bucket = (cond (optional :optional) (assertion :format) (t :required))
          when (compatible-p (gethash "compatibility" tc) version)
            do (let ((validator
                       (handler-case
                           (let ((reg (js:make-schema-registry))
                                 (ext (gethash "externalSchemas" tc)))
                             (when (hash-table-p ext)
                               (maphash (lambda (uri s) (js:register-schema uri s :registry reg :draft draft))
                                        ext))
                             (js:compile-validator (gethash "schema" tc) :draft draft :registry reg
                                                                         :format-assertion assertion))
                         (error (e) e))))
                 (loop for test across (gethash "tests" tc)
                       for ok = (and (not (typep validator 'error))
                                     (let ((got (handler-case (js:valid-instance-p validator (gethash "data" test))
                                                  (error (e) e))))
                                       (and (not (typep got 'error))
                                            (eq (and got t) (and (gethash "valid" test) t)))))
                       do (incf (cdr (getf counts bucket)))
                          (when ok (incf (car (getf counts bucket)))))))))

(defun suite-counts (version draft)
  (let ((counts (list :required (cons 0 0) :optional (cons 0 0) :format (cons 0 0))))
    (dolist (p (directory (merge-pathnames "*.json" (suite-dir))))
      (suite-file p version draft counts nil))
    (dolist (p (directory (merge-pathnames "optional/*.json" (suite-dir))))
      (suite-file p version draft counts t))
    counts))

(defun demo-suite ()
  (let ((pin (uiop:read-file-lines (asdf:system-relative-pathname "schema-protocol-json"
                                                                  "tests/suite/PIN"))))
    (out "The suite copy inside the schema-protocol-json 0.5.0 package (tests/suite/PIN:~%")
    (out "~{  ~a~%~}" pin))
  (out ")~%Every compatible case, per draft, counted as the package README does.~%")
  (out "  required: tests/*.json without the format-assertion tag~%")
  (out "  optional/: optional/*.json (its format-assertion cases included)~%")
  (out "  format-assertion: the tagged cases of tests/format-*.json, with :format-assertion t~%")
  (out "  and the /formats checkers. Gaps are in the README's issue list.~%~%")
  (out "  ~9a ~13a ~13a ~17a ~a~%" "draft" "required" "optional/" "format-assertion" "ms")
  (dolist (d *suite-drafts*)
    (destructuring-bind (version draft name) d
      (declare (ignore name))
      (let* ((start (get-internal-real-time))
             (c (suite-counts version draft))
             (secs (/ (- (get-internal-real-time) start) internal-time-units-per-second)))
        (flet ((cell (k) (format nil "~d / ~d" (car (getf c k)) (cdr (getf c k)))))
          (check (car (getf c :required)) (cdr (getf c :required)) (format nil "suite ~a required" draft))
          (out "  ~(~9a~) ~13a ~13a ~17a ~d~%" draft (cell :required) (cell :optional) (cell :format)
               (round (* 1000 secs))))))))

;;; 9. Cross-check ----------------------------------------------------------------------

(defun node-version ()
  (string-trim '(#\Space #\Newline) (nth-value 1 (sh "node --version" (project-file "node/")))))

(defun package-version (name)
  (jget (read-json-file (project-file (format nil "node/node_modules/~a/package.json" name)))
        "version"))

(defun run-node-check ()
  (multiple-value-bind (code text) (sh "node check.mjs \"$1\"" (project-file "node/")
                                       (uiop:native-namestring (project-file "cases.json")))
    (unless (zerop code) (out "  !! node check.mjs exit ~d:~%~a~%" code (short text 400)))
    (json-lines text)))

(defparameter *uv* "uv run -q --with 'jsonschema[format]' python -I")

(defun run-python-check ()
  (multiple-value-bind (code text) (sh (format nil "~a python/check.py cases.json" *uv*)
                                       (project-file ""))
    (unless (zerop code) (out "  !! python/check.py exit ~d:~%~a~%" code (short text 400)))
    (json-lines text)))

(defun python-version ()
  (string-trim '(#\Space #\Newline)
               (nth-value 1 (sh (format nil "~a -c \"import importlib.metadata as m, sys; print(m.version('jsonschema'), 'on Python', sys.version.split()[0])\"" *uv*)
                                (project-file "")))))

(defun cell (value)
  (cond ((eq value t) "valid")
        ((null value) "invalid")
        ((stringp value) "error")
        (t "?")))

(defun same-result-p (a b)
  "Same validity; two schema errors count as the same."
  (or (eq a b) (and (stringp a) (stringp b))))

(defun demo-crosscheck ()
  (out "cases.json runs through three reference validators:~%")
  (out "  ajv ~a + ajv-formats ~a (ajv-draft-04 ~a) and @hyperjump/json-schema ~a, Node ~a~%"
       (package-version "ajv") (package-version "ajv-formats") (package-version "ajv-draft-04")
       (package-version "@hyperjump/json-schema") (node-version))
  (out "    (node/check.mjs; node/package-lock.json, npm ci, nothing global)~%")
  (out "  python-jsonschema ~a with the [format] extras~%" (python-version))
  (out "    (python/check.py, uv run --with 'jsonschema[format]')~%")
  (let* ((node (run-node-check))
         (py (run-python-check))
         (by-id (make-hash-table :test #'equal))
         (reasons (or (gethash "reasons" (cases)) (make-hash-table :test #'equal)))
         (rows '()) (unexplained 0)
         (tally (list :ours 0 :ajv 0 :hyperjump 0 :python 0)) (runs 0))
    (dolist (r node) (setf (gethash (gethash "id" r) by-id) r))
    (dolist (r py)
      (setf (gethash "python" (or (gethash (gethash "id" r) by-id)
                                  (setf (gethash (gethash "id" r) by-id) (obj))))
            (gethash "python" r)))
    (map-runs
     (lambda (g inst draft fmt id)
       (let* ((ours (our-result g inst draft fmt))
              (exp (first (expected inst draft fmt)))
              (ref (gethash id by-id (obj)))
              (vals (list :ours ours
                          :ajv (multiple-value-bind (v f) (gethash "ajv" ref) (if f v :missing))
                          :hyperjump (multiple-value-bind (v f) (gethash "hyperjump" ref) (if f v :missing))
                          :python (multiple-value-bind (v f) (gethash "python" ref) (if f v :missing)))))
         (incf runs)
         (loop for (k v) on vals by #'cddr
               when (eq v exp) do (incf (getf tally k)))
         (push (list id exp vals) rows))))
    (setf rows (nreverse rows))
    (out "~%~d runs (instance × draft × format off/on). Expected = the spec's answer.~%" runs)
    (out "  ~14a ~6d / ~d match the expected result~%" "ours" (getf tally :ours) runs)
    (out "  ~14a ~6d / ~d~%" "ajv" (getf tally :ajv) runs)
    (out "  ~14a ~6d / ~d~%" "hyperjump" (getf tally :hyperjump) runs)
    (out "  ~14a ~6d / ~d~%" "python" (getf tally :python) runs)
    (let ((agree (count-if (lambda (row)
                             (destructuring-bind (id exp vals) row
                               (declare (ignore id exp))
                               (let ((o (getf vals :ours)))
                                 (loop for (k v) on vals by #'cddr always (same-result-p v o)))))
                           rows)))
      (out "  all four agree on ~d / ~d runs~%" agree runs))
    (out "~%Every run where any validator differs from ours or from the expected result:~%~%")
    (out "  ~36a ~8a ~8a ~8a ~9a ~8a~%" "run" "expected" "ours" "ajv" "hyperjump" "python")
    (dolist (row rows)
      (destructuring-bind (id exp vals) row
        (let ((o (getf vals :ours)))
          (unless (and (eq o exp)
                       (loop for (k v) on vals by #'cddr always (same-result-p v o)))
            (out "  ~36a ~8a ~8a ~8a ~9a ~8a~%" (short id 36) (cell exp) (cell o)
                 (cell (getf vals :ajv)) (cell (getf vals :hyperjump)) (cell (getf vals :python)))
            (loop for (k v) on vals by #'cddr
                  unless (same-result-p v exp)
                    do (let ((why (jget reasons id (string-downcase (symbol-name k)))))
                         (if why
                             (progn (when (eq k :ours) (note-gap (subseq why 0 (position #\: why))))
                                    (out "      ~(~a~): ~a~%" k why))
                             (progn (incf unexplained)
                                    (out "      ~(~a~): !! no reason recorded (~a)~%" k
                                         (if (stringp v) v (cell v)))))))))))
    (when (plusp unexplained)
      (out "~%  !! ~d differences without a reason in cases.json~%" unexplained))
    (check unexplained 0 "every difference has a reason")))

;;; 10. Benchmark ---------------------------------------------------------------------

(defun lisp-bench (n)
  (let* ((g (group "order"))
         (v (js:compile-validator (group-schema g)))
         (docs (vector (gethash "data" (group-instance g "company-pickup-ok"))
                       (gethash "data" (group-instance g "many-errors"))))
         (valid 0))
    (dotimes (i 2000) (js:valid-instance-p v (svref docs (mod i 2))))
    (let ((start (get-internal-real-time)))
      (dotimes (i n) (when (js:valid-instance-p v (svref docs (mod i 2))) (incf valid)))
      (let ((ms (* 1000.0 (/ (- (get-internal-real-time) start) internal-time-units-per-second))))
        (list "schema-protocol-json" n ms (/ (* ms 1000) n) valid)))))

(defun demo-bench ()
  (out "Compile once, then validate N times, alternating company-pickup-ok (valid) and~%")
  (out "many-errors (invalid) against schemas/order-api.json. Flag output, formats off.~%")
  (out "One laptop run (Apple M-series); a rough guide, not a gate.~%~%")
  (let* ((rows (list (lisp-bench 100000)))
         (node (json-lines (nth-value 1 (sh "node bench.mjs \"$1\" 100000" (project-file "node/")
                                            (uiop:native-namestring (project-file "cases.json"))))))
         (py (json-lines (nth-value 1 (sh (format nil "~a python/bench.py cases.json 10000" *uv*)
                                          (project-file ""))))))
    (dolist (r (append node py))
      (push (list (gethash "name" r) (gethash "n" r) (gethash "ms" r) (gethash "us" r) (gethash "valid" r))
            rows))
    (setf rows (sort rows #'< :key #'fourth))
    (out "  ~22a ~8a ~9a ~10a ~a~%" "validator" "n" "ms" "µs each" "valid")
    (dolist (r rows)
      (destructuring-bind (name n ms us valid) r
        (out "  ~22a ~8d ~9,1f ~10,2f ~d~%" name n (float ms) (float us) valid)))
    (out "  ajv: generated JavaScript per schema; ours: a closure graph (SBCL ~a);~%"
         (lisp-implementation-version))
    (out "  hyperjump: an interpreter over the schema; python-jsonschema: an interpreter.~%")
))

;;; Entry -----------------------------------------------------------------------------

(defun run-demos (&key (port *port*))
  (json-backend-jzon:use-jzon-backend)
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
  (take-server-log)
  (let* ((*port* port)
         (*cases* nil)
         (*checks* 0) (*mismatches* 0) (*failed-sections* '()) (*known-gaps* '())
         (*print-pretty* nil)
         (hp:*http-backend* (http-backend-async:make-async-backend))
         (hp:*http-client* (hp:make-http-client hp:*http-backend*)))
    (out "schema-protocol-json ~a (with /formats and /http), schema-protocol ~a, json-protocol ~a~%"
         (version-of "schema-protocol-json") (version-of "schema-protocol") (version-of "json-protocol"))
    (out "http-server-protocol ~a on hunchentoot ~a; http-protocol ~a, http-backend-async ~a,~%"
         (version-of "http-server-protocol") (version-of "http-server-backend-hunchentoot")
         (version-of "http-protocol") (version-of "http-backend-async"))
    (out "event-backend-libuv ~a (~a ~a)~%" (version-of "event-backend-libuv")
         (lisp-implementation-type) (lisp-implementation-version))
    (section "1. An order API in 2020-12: one compiled validator, many documents" (demo-order))
    (section "2. Error output: flag, basic, detailed, and the condition" (demo-output))
    (section "3. Dialects: draft-04, draft-07, 2019-09, 2020-12" (demo-dialects))
    (section "4. format: annotation or assertion (/formats)" (demo-formats))
    (srv:with-server (server #'schema-app :port port)
      (section "5. Remote $ref: offline by default, restarts, the /http resolver"
        (out "Schema server: http://~a:~d/schemas/~%" (srv:server-host server) (srv:server-port server))
        (demo-remote)))
    (section "6. Schema-classes: compile a schema to CLOS, parse, emit back" (demo-classes))
    (section "7. Conditions: bad schemas, cycles, depth, dialects, vocabularies" (demo-conditions))
    (section "8. JSON-Schema-Test-Suite, the copy vendored in the package" (demo-suite))
    (section "9. Cross-check: ajv, @hyperjump/json-schema, python-jsonschema" (demo-crosscheck))
    (section "10. Benchmark: compile once, validate many" (demo-bench))
    (banner "Summary")
    (out "~d checks, ~d mismatches~:[~;, sections stopped: ~:*~{~a~^; ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (out "Known gaps shown above (filed issues): ~{~a~^, ~}~%" (sort (copy-list *known-gaps*) #'string<))
    (values *mismatches*)))
