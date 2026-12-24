(in-package #:harness-demos-yaml)

;;;; A short tour of what yaml-protocol 0.9.0 and 0.10.0 changed for callers.

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

(defun para (&rest lines)
  (format t "~&~{~a~%~}~%" lines))

(defun code-text (object)
  (let ((*package* (find-package '#:harness-demos-yaml))
        (*print-case* :downcase)
        (*print-pretty* nil))
    (prin1-to-string object)))

(defun plain (value)
  "VALUE with hash-tables as sorted alists, for printing and comparing."
  (typecase value
    (hash-table
     (sort (loop for k being the hash-keys of value using (hash-value v)
                 collect (cons k (plain v)))
           #'string< :key (lambda (pair) (princ-to-string (car pair)))))
    (string value)
    (vector (map 'vector #'plain value))
    (cons (cons (plain (car value)) (plain (cdr value))))
    (t value)))

(defun check (value expected what)
  (incf *checks*)
  (unless (equalp value expected)
    (incf *mismatches*)
    (format t "~&  !! ~a: got ~a, expected ~a~%" what (code-text value) (code-text expected)))
  value)

(defmacro show (form expected)
  "Print FORM and its value (hash-tables as alists); check it against EXPECTED."
  (let ((value (gensym)))
    `(let ((,value (plain ,form)))
       (format t "~&  ~a~%    => ~a~%" (code-text ',form) (code-text ,value))
       (check ,value ,expected (code-text ',form)))))

(defmacro show-signal (form type)
  `(handler-case (progn ,form
                        (format t "~&  ~a  (no condition)~%" (code-text ',form))
                        (check :returned :signalled (code-text ',form)))
     (,type (c)
       (format t "~&  ~a~%    -> ~(~a~): ~a~%" (code-text ',form) (type-of c) c))))

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (e)
         (push ,title *failed-sections*)
         (format t "~&!! unexpected ~s: ~a~%" (type-of e) e)))))

(defun lines (&rest lines)
  (format nil "~{~a~%~}" lines))

;;; 1. Duplicate keys ---------------------------------------------------------

(defparameter *config* (lines "host: a.example" "port: 80" "host: b.example"))

(defun demo-duplicate-keys ()
  (para "YAML 1.2.2 says mapping keys are unique. A repeated key in a config"
        "file is a common silent mistake. :duplicate-keys (default"
        "json-protocol:*json-duplicate-keys*, :backend = last wins) picks the rule.")
  (format t "~a~%" *config*)
  (show (y:decode *config*) '(("host" . "b.example") ("port" . 80)))
  (show (y:decode *config* :duplicate-keys :first) '(("host" . "a.example") ("port" . 80)))
  (show-signal (y:decode *config* :duplicate-keys :error) y:yaml-duplicate-key-error)
  (para "" "The condition is also a json-protocol:json-duplicate-name-error and a"
        "yaml-parse-error with line and column. CONTINUE keeps the first value,"
        "USE-VALUE stores another:")
  (show (handler-bind ((y:yaml-duplicate-key-error #'continue))
          (y:decode *config* :duplicate-keys :error))
        '(("host" . "a.example") ("port" . 80)))
  (show (handler-bind ((y:yaml-duplicate-key-error
                         (lambda (c) (declare (ignore c)) (use-value "c.example"))))
          (y:decode *config* :duplicate-keys :error))
        '(("host" . "c.example") ("port" . 80)))
  (show (handler-case (y:decode *config* :duplicate-keys :error)
          (y:yaml-parse-error (e) (list (y:yaml-parse-error-line e) (y:yaml-parse-error-column e))))
        '(3 15))
  (para "" "A key that a << merge put there is no repeat: the explicit one wins.")
  (show (y:decode (lines "base: &b {port: 80, tls: false}" "site:" "  <<: *b" "  port: 443")
                  :duplicate-keys :error)
        '(("base" ("port" . 80) ("tls")) ("site" ("port" . 443) ("tls")))))

;;; 2. UTF-16 and UTF-32 input ------------------------------------------------

(defun utf-16le (string)
  (let ((out (make-array 0 :element-type '(unsigned-byte 8) :adjustable t :fill-pointer t)))
    (dolist (code (cons #xfeff (map 'list #'char-code string)) out)
      (vector-push-extend (ldb (byte 8 0) code) out)
      (vector-push-extend (ldb (byte 8 8) code) out))))

(defun demo-encodings ()
  (para "Octets are read as UTF-8, UTF-16 or UTF-32, told apart by the BOM or by"
        "where the first character's zero bytes are (YAML 1.2.2 5.2). Windows"
        "tools often write UTF-16 with a BOM:")
  (let ((octets (coerce (utf-16le (lines "name: Zoë" "tags: [a, b]")) '(vector (unsigned-byte 8)))))
    (show (subseq octets 0 8) #(255 254 110 0 97 0 109 0))
    (show (y:decode octets) '(("name" . "Zoë") ("tags" . #("a" "b")))))
  (show (y:decode (coerce #(0 0 0 49) '(vector (unsigned-byte 8)))) 1)
  (show-signal (y:decode 42) y:yaml-parse-error))

;;; 3. Encoding values outside the mapping -----------------------------------

(defun demo-unsupported ()
  (para "A value with no YAML form signals yaml-unsupported-value-error, which is"
        "also json-protocol:json-unsupported-value-error. USE-VALUE writes a"
        "stand-in:")
  (show-signal (y:encode (vector 1 #\a)) y:yaml-unsupported-value-error)
  (show (handler-bind ((y:yaml-unsupported-value-error
                         (lambda (c) (use-value (string (json:json-error-datum c))))))
          (y:encode (vector 1 #\a)))
        (lines "- 1" "- a"))
  (para "" "Symbol keys get the same text in :block and :json (json-member-name):")
  (let ((json:*json-backend* nil))
    (show (y:encode '((:max-retries . 3))) (lines "max-retries: 3"))
    (show (y:encode '((:max-retries . 3)) :style :json) "{\"max-retries\":3}")))

;;; 4. No backend -------------------------------------------------------------

(defun demo-backend ()
  (para "With *yaml-backend* NIL, calls signal yaml-backend-missing. USE-VALUE"
        "gives a backend for one call; STORE-VALUE installs the native one.")
  (let ((y:*yaml-backend* nil))
    (show-signal (y:decode "a: 1") y:yaml-backend-missing)
    (show (handler-bind ((y:yaml-backend-missing
                           (lambda (c) (declare (ignore c)) (invoke-restart 'store-value))))
            (y:decode "a: 1"))
          '(("a" . 1)))
    (show (not (null y:*yaml-backend*)) t)))

;;; 5. Core schema and merge keys --------------------------------------------

(defun demo-core ()
  (para "Core schema per YAML 1.2.2 10.3.2, whatever the caller's printer says:")
  (show (y:decode "[007, 0o17, 0x1F, 0X1F, ~, ~/bin, .inf]")
        (vector 7 15 31 "0X1F" :null "~/bin" (y:decode ".inf")))
  (show (let ((*print-base* 16) (*print-radix* t)) (y:encode (vector 10 255)))
        (lines "- 10" "- 255"))
  (show-signal (y:decode "!!int abc") y:yaml-tag-error)
  (para "" "<<: an inline mapping merges too; in a list the earlier one wins:")
  (show (y:decode "{<<: [{a: 1}, {a: 2, b: 2}], c: 3}")
        '(("a" . 1) ("b" . 2) ("c" . 3))))

;;; Running -------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '()))
    (format t "~&yaml-protocol ~a, json-protocol ~a~%"
            (asdf:component-version (asdf:find-system "yaml-protocol"))
            (asdf:component-version (asdf:find-system "json-protocol")))
    (section "1. Duplicate keys" (demo-duplicate-keys))
    (section "2. UTF-16 and UTF-32 input" (demo-encodings))
    (section "3. Values with no YAML form" (demo-unsupported))
    (section "4. No backend: STORE-VALUE" (demo-backend))
    (section "5. Core schema and merge keys" (demo-core))
    (banner "Summary")
    (format t "~d results checked: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
