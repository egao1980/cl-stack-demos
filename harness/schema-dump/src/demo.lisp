;;;; schema-protocol 0.9.0: type-directed DUMP (#34), parse of dump output (#39),
;;;; (:nil-is-absent t) (#35), field restarts on a type mismatch (#43),
;;;; VALIDATE-FIELD on a whole sequence (#41).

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

;;; 5 ---------------------------------------------------------------------------

(schema:defschema contact ()
  (name string)
  (nickname string :optional t)
  (vip boolean :optional t)
  (tags (list string) :optional t)
  (manager (or :null string) :optional t)
  (:nil-is-absent t))

(schema:defschema staff-contact (contact)
  (desk string :optional t))

(schema:defschema legacy-contact (contact)
  (:nil-is-absent nil))

(defmethod schema:validate-field ((schema (eql 'contact)) (slot (eql 'name)) value)
  (if (plusp (length value))
      value
      (schema:schema-fail '("name") "name must not be empty" :value value :slot 'name)))

(defun demo-nil-is-absent ()
  (out "(:nil-is-absent t) on CONTACT: NIL in an optional slot is absent (0.5.0, #35).~%")
  (let* ((c (make-instance 'contact :name "Ada" :nickname nil :vip nil :tags nil :manager :null))
         (d (schema:dump c)))
    (out "  JSON: ~a~%" (to-json d))
    (check (nth-value 1 (gethash "nickname" d)) nil "NIL string slot omitted")
    (check (nth-value 1 (gethash "vip" d)) nil "NIL boolean slot omitted")
    (check (nth-value 1 (gethash "tags" d)) nil "NIL list slot omitted, not []")
    (check (gethash "manager" d) :null ":null is a value and is written")
    (check (schema:validp 'contact c) t "validate skips NIL optional slots")
    (setf (slot-value c 'nickname) "countess")
    (out "  after (setf nickname \"countess\"): ~a~%" (to-json (schema:dump c)))
    (check (gethash "nickname" (schema:dump c)) "countess" "set slot is written")
    (setf (slot-value c 'nickname) nil)
    (out "  after (setf nickname nil):        ~a~%" (to-json (schema:dump c)))
    (check (nth-value 1 (gethash "nickname" (schema:dump c))) nil "NIL again: omitted, no slot-makunbound"))
  (out "~%Inherited, and turned off by an explicit (:nil-is-absent nil):~%")
  (dolist (s '(contact staff-contact legacy-contact))
    (out "  ~(~15a~) schema-nil-is-absent-p ~s~%" s (schema:schema-nil-is-absent-p s)))
  (check (schema:schema-nil-is-absent-p 'staff-contact) t "child inherits")
  (check (schema:schema-nil-is-absent-p 'legacy-contact) nil "explicit off")
  (let ((legacy (make-instance 'legacy-contact :name "Bob" :nickname nil)))
    (out "  legacy-contact with nickname NIL: validp ~s (NIL is not a string there)~%"
         (schema:validp 'legacy-contact legacy))
    (check (schema:validp 'legacy-contact legacy) nil "option off: NIL is type-checked"))
  (let* ((json (let ((json:*json-backend* (json-backend-jzon:make-jzon-backend)))
                 (json:decode "{\"name\":\"Cy\",\"nickname\":false,\"vip\":false}")))
         (p (schema:parse 'contact json)))
    (out "~%parse of {\"name\":\"Cy\",\"nickname\":false,\"vip\":false}:~%")
    (out "  nickname ~s  vip ~s  dumped again: ~a~%"
         (slot-value p 'nickname) (slot-value p 'vip) (to-json (schema:dump p)))
    (check (slot-value p 'nickname) nil "false -> NIL in an optional string slot"))
  (out "~%A required slot is unchanged: false for name still fails.~%")
  (progn
    (handler-case (schema:parse 'contact (table "name" nil))
      (schema:schema-validation-error (c)
        (out "  ~(~a~): ~a~%" (type-of c) c)
        (check (schema:schema-issue-message (first (schema:schema-validation-error-issues c)))
               "expected STRING" "required NIL is type-checked")))
    (out "~%An empty name: a VALIDATE-FIELD check calls SCHEMA-FAIL; the restart repairs it.~%")
    (out "(A type error has field restarts too since 0.8.0: section 6.)~%")
    (let ((fixed (handler-bind ((schema:schema-validation-error
                                  (lambda (c)
                                    (out "  ~(~a~): ~a~%  handler-bind takes USE-VALUE (\"anonymous\")~%"
                                         (type-of c) c)
                                    (invoke-restart 'use-value "anonymous"))))
                   (schema:parse 'contact (table "name" "")))))
      (out "  name after the restart: ~s  dumped: ~a~%" (slot-value fixed 'name) (to-json (schema:dump fixed)))
      (check (slot-value fixed 'name) "anonymous" "use-value restart"))))

;;; 6 ---------------------------------------------------------------------------

(schema:defschema signup ()
  (name string)
  (age (integer 0 150) :optional t)
  (plan string :default "free"))

(defun demo-field-restarts ()
  (out "PARSE signals SCHEMA-FIELD-INVALID for each bad field, inside its restarts (0.8.0, #43).~%")
  (out "Input: name false, age \"old\", plan 7.~%")
  (let* ((source (table "name" nil "age" "old" "plan" 7))
         (s (handler-bind ((schema:schema-field-invalid
                             (lambda (c)
                               (let* ((i (schema:schema-field-invalid-issue c))
                                      (field (first (schema:schema-issue-path i))))
                                 (out "  ~a~%" c)
                                 (cond
                                   ((equal field "name")
                                    (out "    -> USE-VALUE \"guest\"~%")
                                    (invoke-restart 'use-value "guest"))
                                   ((equal field "age")
                                    (out "    -> SKIP-FIELD~%")
                                    (invoke-restart 'schema:skip-field))
                                   (t
                                    (out "    -> USE-DEFAULT~%")
                                    (invoke-restart 'schema:use-default)))))))
              (schema:parse 'signup source))))
    (out "  result: name ~s, age bound ~s, plan ~s~%  dumped: ~a~%"
         (slot-value s 'name) (slot-boundp s 'age) (slot-value s 'plan)
         (to-json (schema:dump s)))
    (check (slot-value s 'name) "guest" "use-value on a type mismatch")
    (check (slot-boundp s 'age) nil "skip-field leaves the slot unset")
    (check (slot-value s 'plan) "free" "use-default gives the initform")
    (out "~%Failure path: a handler that declines. Every issue is collected and~%")
    (out "SCHEMA-VALIDATION-ERROR comes after the last field, as before 0.8.0.~%")
    (let* ((seen 0)
           (err (handler-case
                    (handler-bind ((schema:schema-field-invalid
                                     (lambda (c) (declare (ignore c)) (incf seen))))
                      (schema:parse 'signup source))
                  (schema:schema-validation-error (e) e))))
      (out "  signals seen ~d; ~(~a~): ~a" seen (type-of err) err)
      (check seen 3 "one signal per bad field")
      (check (mapcar (lambda (i) (first (schema:schema-issue-path i)))
                     (schema:schema-validation-error-issues err))
             '("name" "age" "plan") "all issues collected"))))

;;; 7 ---------------------------------------------------------------------------

(schema:defschema team ()
  (name string)
  (members (list string))
  (marks (list mark) :optional t))

(defvar *hook-calls* '())

(defmethod schema:validate-field ((schema (eql 'team)) (slot (eql 'members)) value)
  ;; One call with the whole list (0.9.0, #41): checks on the list are possible.
  (push value *hook-calls*)
  (cond ((null value)
         (schema:schema-fail '("members") "a team needs at least one member"
                             :value value :slot 'members))
        ((/= (length value) (length (remove-duplicates value :test #'string=)))
         (schema:schema-fail '("members") "members must be unique"
                             :value value :slot 'members))
        (t value)))

(defmethod schema:validate-field ((schema (eql 'mark)) (slot (eql 'name)) value)
  ;; Elements that are schema objects keep their own fields' hooks.
  (push (list :mark value) *hook-calls*)
  value)

(defun demo-sequence-hook ()
  (out "VALIDATE-FIELD on a (list string) slot gets the whole list, once (0.9.0, #41).~%")
  (let* ((*hook-calls* '())
         (team (schema:parse 'team (table "name" "core" "members" #("ada" "alan")
                                          "marks" (vector (table "name" "lead"))))))
    (out "  members ~s; hook calls ~s~%" (slot-value team 'members) (reverse *hook-calls*))
    (check (reverse *hook-calls*) '(("ada" "alan") (:mark "lead"))
           "one call with the list, nested mark keeps its hook"))
  (let ((*hook-calls* '()))
    (handler-case (schema:parse 'team (table "name" "core" "members" "ada"))
      (schema:schema-validation-error (c)
        (out "  members \"ada\" (not a list): ~a  hook calls ~s~%" c *hook-calls*)
        (check *hook-calls* nil "no hook call when the field already has an issue"))))
  (handler-case (schema:parse 'team (table "name" "core" "members" #("ada" "ada")))
    (schema:schema-validation-error (c)
      (out "  members [ada, ada]: ~a~%" c)
      (check (schema:schema-issue-message (first (schema:schema-validation-error-issues c)))
             "members must be unique" "duplicate check on the list")))
  (out "~%Failure path: an empty list reaches the hook (0.8.0 never called it).~%")
  (let ((fixed (handler-bind ((schema:schema-validation-error
                                (lambda (c)
                                  (out "  ~a  issue path ~s~%  handler-bind takes USE-VALUE ((\"owner\"))~%"
                                       c (schema:schema-issue-path
                                          (first (schema:schema-validation-error-issues c))))
                                  (invoke-restart 'use-value '("owner")))))
                 (schema:parse 'team (table "name" "core" "members" #())))))
    (out "  members after the restart: ~s~%  dumped: ~a~%"
         (slot-value fixed 'members) (to-json (schema:dump fixed)))
    (check (slot-value fixed 'members) '("owner") "use-value on the empty list")))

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
    (section "5. (:nil-is-absent t): NIL in an optional slot is absent" (demo-nil-is-absent))
    (section "6. Field restarts on a type mismatch" (demo-field-restarts))
    (section "7. validate-field on a whole list" (demo-sequence-hook))
    (banner "Summary")
    (format t "~d results checked: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
