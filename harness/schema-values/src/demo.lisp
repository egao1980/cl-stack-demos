(in-package #:harness-demos-schema-values)

;;;; schema-protocol 0.6.0: check one value against a bare type (#31).
;;;; The scene: option values from a command line or an environment
;;;; variable, all strings, each checked against the type and slot options
;;;; the option declares. No schema class per option.

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "  [~:[FAIL~;ok~]] ~A~%" ok label))

(defun issues-of (type value &rest options)
  "The issues VALIDATE-VALUE reports, as (path message value)."
  (handler-case (progn (apply #'sch:validate-value type value options) nil)
    (sch:schema-validation-error (c)
      (mapcar (lambda (i)
                (list (sch:schema-issue-path i)
                      (sch:schema-issue-message i)
                      (sch:schema-issue-value i)))
              (sch:schema-validation-error-issues c)))))

(defun show (form value)
  (format t "  ~A~%    => ~S~%" form value))

(sch:defschema endpoint ()
  (host string :min-length 1)
  (port (integer 1 65535)))

(defun section (n title)
  (format t "~%~D. ~A~%" n title))

(defun ht (&rest kvs)
  (let ((h (make-hash-table :test #'equal)))
    (loop for (k v) on kvs by #'cddr do (setf (gethash k h) v))
    h))

(defun demo-values ()
  (section 1 "Values that fit come back, coerced on request")
  (show "(validate-value '(integer 1 64) \"8\" :coerce t)"
        (sch:validate-value '(integer 1 64) "8" :coerce t))
  (check "--jobs 8 coerces to the integer 8"
         (eql 8 (sch:validate-value '(integer 1 64) "8" :coerce t)))
  (show "(validate-value '(member :debug :info :warn) \"warn\" :coerce t)"
        (sch:validate-value '(member :debug :info :warn) "warn" :coerce t))
  (check "--level warn coerces to :WARN"
         (eq :warn (sch:validate-value '(member :debug :info :warn) "warn" :coerce t)))
  (check "--email ada@example.com passes :format :email"
         (equal "ada@example.com"
                (sch:validate-value 'string "ada@example.com" :format :email)))
  (check "without :coerce the string \"8\" is not an integer"
         (not (sch:value-valid-p '(integer 1 64) "8"))))

(defun demo-issues ()
  (section 2 "Values that do not fit: every issue, paths relative to the value")
  (let ((jobs (issues-of '(integer 1 64) "100" :coerce t)))
    (show "--jobs 100" jobs)
    (check "out of range: one issue, path NIL"
           (equal jobs '((nil "expected (INTEGER 1 64)" 100)))))
  (let ((name (issues-of 'string "x" :min-length 3
                         :pattern (lambda (s) (every #'alpha-char-p s))
                         :max-length 16)))
    (show "--name x (min-length 3, max-length 16, letters only)" name)
    (check "too short: one message for both bounds"
           (equal name '((nil "string length must be in [3, 16]" "x")))))
  (let ((tags (issues-of '(list string) '("ok" 7 "fine" :no))))
    (show "--tags (\"ok\" 7 \"fine\" :no)" tags)
    (check "each bad element carries its index"
           (equal (mapcar #'first tags) '((1) (3)))))
  (let ((few (issues-of '(list integer) '(1) :min-length 2)))
    (show "--ports (1), min-length 2" few)
    (check "lengths bound the list, not the elements"
           (equal few '((nil "sequence length must be >= 2" (1)))))))

(defun demo-nested ()
  (section 3 "A schema type gives an instance; its issues name the field")
  (let ((ep (sch:validate-value 'endpoint (ht "host" "db" "port" 5432))))
    (show "(validate-value 'endpoint {host: db, port: 5432})" ep)
    (check "an ENDPOINT instance" (and (typep ep 'endpoint)
                                       (eql 5432 (slot-value ep 'port)))))
  (let ((bad (issues-of 'endpoint (ht "host" "" "port" 0))))
    (show "{host: \"\", port: 0}" bad)
    (check "two issues, at (\"host\") and (\"port\")"
           (equal (mapcar #'first bad) '(("host") ("port"))))))

(defun demo-failure-paths ()
  (section 4 "Failure paths: an unknown type, and the use-value restart")
  (let ((c (handler-case (sch:validate-value 'no-such-option-type "1")
             (sch:schema-error (c) c))))
    (format t "  unknown type => ~A: ~A~%" (type-of c) c)
    (check "a SCHEMA-UNKNOWN-TYPE, not a validation error"
           (and (typep c 'sch:schema-unknown-type)
                (not (typep c 'sch:schema-validation-error))
                (eq 'no-such-option-type (sch:schema-unknown-type-spec c)))))
  (check "value-valid-p lets the unknown type through too"
         (handler-case (progn (sch:value-valid-p 'no-such-option-type 1) nil)
           (sch:schema-unknown-type () t)))
  ;; A caller that falls back to a default instead of refusing the option.
  (let ((jobs (handler-bind ((sch:schema-validation-error
                               (lambda (c)
                                 (format t "  --jobs zero: ~A~%    -> use-value 4~%" c)
                                 (invoke-restart 'use-value 4))))
                (sch:validate-value '(integer 1 64) "zero" :coerce t))))
    (check "use-value returns the fallback 4" (eql jobs 4))))

(defun run-demos ()
  (setf *checks* 0 *failures* 0)
  (format t "schema-protocol ~A: validate-value / value-valid-p~%"
          (asdf:component-version (asdf:find-system "schema-protocol")))
  (demo-values)
  (demo-issues)
  (demo-nested)
  (demo-failure-paths)
  (format t "~%~D checks, ~D mismatches~%" *checks* *failures*)
  (zerop *failures*))
