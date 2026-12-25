;;;; schema-protocol 0.4.1: type-directed DUMP (#34) and parse of dump output (#39).

(in-package #:harness-demos-schema-dump)

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args) (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected mark &key (test #'equal))
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" mark actual expected)))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun table (&rest kvs)
  (let ((h (make-hash-table :test #'equal)))
    (loop for (k v) on kvs by #'cddr do (setf (gethash k h) v))
    h))

(defun to-json (value)
  (let ((json:*json-backend* (json-backend-jzon:make-jzon-backend)))
    (json:encode value)))

(schema:defschema mark ()
  (name string))

(schema:defschema ticket ()
  (id string)
  (tags (list string))
  (watchers list :optional t)
  (marks (list mark) :optional t)
  (scores (vector integer) :optional t)
  (meta t :optional t))

(schema:defschema account ()
  (name string)
  (role keyword)
  (groups (list string) :optional t))

(defun sample-ticket ()
  (make-instance 'ticket :id "T-1" :tags '("bug" "ui") :watchers nil
                         :marks (list (make-instance 'mark :name "p1"))
                         :scores #(3 5) :meta '(("source" . "mail"))))

;;; 1 ---------------------------------------------------------------------------

(defun demo-default ()
  (let* ((d (schema:dump (sample-ticket))))
    (out "(dump ticket) slot by slot:~%")
    (dolist (k '("id" "tags" "watchers" "marks" "scores" "meta"))
      (out "  ~10a ~s~%" k (gethash k d)))
    (check (gethash "tags" d) #("bug" "ui") "(list string) -> vector" :test #'equalp)
    (check (gethash "watchers" d) #() "NIL list -> #()" :test #'equalp)
    (check (vectorp (gethash "marks" d)) t "(list mark) -> vector of tables")
    (check (gethash "meta" d) '(("source" . "mail")) "t slot keeps the alist")
    (let ((text (to-json (schema:dump (make-instance 'ticket :id "T-2" :tags '("x") :watchers nil)))))
      (out "~%JSON of a ticket with no watchers (0.3.x wrote \"watchers\":false):~%  ~a~%" text)
      (check (search "\"watchers\":[]" text) t "watchers is []"
             :test (lambda (a e) (declare (ignore e)) (and a t))))
    (out "~%:as :plist carries the same values:~%  ~s~%"
         (getf (schema:dump (sample-ticket) :as :plist) :tags))))

;;; 2 ---------------------------------------------------------------------------

(defmethod schema:dump-field ((schema (eql 'account)) (slot (eql 'role)) value)
  ;; Wire names for the role enum: :team-admin -> "team_admin".
  (substitute #\_ #\- (string-downcase (symbol-name value))))

(defmethod schema:dump-field ((schema (eql 'account)) slot value)
  (declare (ignore slot))
  ;; Every other member slot: the default, then trim strings.
  (let ((v (call-next-method)))
    (if (stringp v) (string-trim " " v) v)))

(defun demo-methods ()
  (let* ((m (make-instance 'account :name "  ada " :role :team-admin :groups '("core")))
         (d (schema:dump m)))
    (out "Two DUMP-FIELD methods on ACCOUNT: role -> snake_case name, others trimmed.~%")
    (out "  JSON: ~a~%" (to-json d))
    (check (gethash "role" d) "team_admin" "role wire name")
    (check (gethash "name" d) "ada" "name trimmed")
    (check (gethash "groups" d) #("core") "call-next-method keeps the vector" :test #'equalp)))

;;; 3 ---------------------------------------------------------------------------

(defun demo-round-trip ()
  (let* ((d (schema:dump (sample-ticket)))
         (back (schema:parse 'ticket d)))
    (out "(parse 'ticket (dump ticket)) without :coerce (0.4.0 refused the vectors, #39):~%")
    (out "  tags ~s  watchers ~s  marks ~s~%"
         (slot-value back 'tags) (slot-value back 'watchers) (slot-value back 'marks))
    (check (slot-value back 'tags) '("bug" "ui") "tags back as a list")
    (check (slot-value back 'watchers) nil "[] back as NIL")
    (check (slot-value (first (slot-value back 'marks)) 'name) "p1" "nested mark")
    (let ((from-json (let ((json:*json-backend* (json-backend-jzon:make-jzon-backend)))
                       (json:decode "{\"id\":\"T-3\",\"tags\":[\"a\",\"b\"]}"))))
      (check (slot-value (schema:parse 'ticket from-json) 'tags) '("a" "b")
             "JSON array into a (list string) slot"))))

;;; 4 ---------------------------------------------------------------------------

(defmethod schema:validate-field ((schema (eql 'ticket)) (slot (eql 'id)) value)
  ;; A sequence slot's hook sees its elements, not the list (schema-protocol#41),
  ;; so the check is on a scalar slot.
  (if (and (> (length value) 2) (string= "T-" value :end2 2))
      value
      (schema:schema-fail '("id") "ticket ids start with T-" :value value :slot 'id)))

(defun demo-failure ()
  (handler-case (schema:parse 'ticket (table "id" "T-4" "tags" "bug"))
    (schema:schema-validation-error (c)
      (out "A string where (list string) is declared:~%  ~(~a~): ~a~%" (type-of c) c)
      (dolist (i (schema:schema-validation-error-issues c))
        (out "  issue path ~s message ~s~%" (schema:schema-issue-path i) (schema:schema-issue-message i)))
      (check (schema:schema-issue-message (first (schema:schema-validation-error-issues c)))
             "expected (LIST STRING)" "issue message")))
  (let ((fixed (handler-bind ((schema:schema-validation-error
                                (lambda (c)
                                  (out "~%id \"42\": ~a~%  handler-bind takes USE-VALUE (\"T-42\")~%" c)
                                  (invoke-restart 'use-value "T-42"))))
                 (schema:parse 'ticket (table "id" "42" "tags" #("bug"))))))
    (out "  id after the restart: ~s~%" (slot-value fixed 'id))
    (out "  dumped again: ~a~%" (to-json (schema:dump fixed)))
    (check (slot-value fixed 'id) "T-42" "use-value restart")))

(defun run-demos ()
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 110))
    (format t "~&schema-protocol ~a (~a ~a, ~a)~%"
            (asdf:component-version (asdf:find-system "schema-protocol"))
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (section "1. List slots dump as arrays, NIL as []" (demo-default))
    (section "2. dump-field methods shape the wire" (demo-methods))
    (section "3. parse takes dump output back" (demo-round-trip))
    (section "4. A validation error and its use-value restart" (demo-failure))
    (banner "Summary")
    (format t "~d results checked: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
