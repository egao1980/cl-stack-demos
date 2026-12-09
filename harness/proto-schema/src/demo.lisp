;;;; schema-protocol-proto 0.3.0 on schema-protocol 0.3.1: a proto3 file in,
;;;; schema classes with :proto annotations out, an instance from a hash
;;;; table, and the file written back with EMIT-PROTO.

(in-package #:harness-demos-proto-schema)

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args) (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun proto-path ()
  (asdf:system-relative-pathname "harness-demos-proto-schema" "protos/shop.proto"))

(defun msg (name) (proto:find-proto-class name))

(defun slot-named (class proto-name)
  (find proto-name (schema:schema-slots class)
        :key (lambda (s) (schema:slot-annotation s :proto :name)) :test #'equal))

(defun facts (class proto-name)
  (schema:slot-annotation (slot-named class proto-name) :proto))

;;; 1 ---------------------------------------------------------------------------

(defvar *order* nil)

(defun demo-parse ()
  (multiple-value-bind (main all)
      (schema:parse-schema (proto-path) :format :proto :message "Order")
    (setf *order* main)
    (out "(parse-schema #p\"protos/shop.proto\" :format :proto :message \"Order\")~%")
    (out "  => ~s~%" main)
    (out "  all types: ~s~%" all)
    (check main (msg "shop.v1.Order") "main class = (find-proto-class \"shop.v1.Order\")" :test #'eq)
    (out "~%Order's slots (Lisp name <- proto name):~%")
    (dolist (s (schema:schema-slots main))
      (out "  ~30a <- ~a~%" (c2mop:slot-definition-name s)
           (schema:slot-annotation s :proto :name)))
    (out "~%Class annotation (schema-annotation 'shop.v1.Order :proto):~%")
    (let ((*print-right-margin* 100))
      (out "  ~s~%" (schema:schema-annotation main :proto)))
    (check (schema:schema-annotation main :proto :full-name) "shop.v1.Order" ":full-name")
    (check (schema:schema-annotation main :proto :syntax) "proto3" ":syntax")))

;;; 2 ---------------------------------------------------------------------------

(defun demo-slot-facts ()
  (dolist (name '("id" "status" "lines" "deltas" "labels" "created_at"
                  "card_token" "voucher_code"))
    (let ((*print-right-margin* 200))
      (out "  ~13a ~s~%" name (facts *order* name))))
  (let ((d (facts *order* "deltas")))
    (check (list (getf d :label) (getf d :scalar) (getf d :type) (getf d :encoding) (getf d :packed))
           '(:repeated "sint32" :i32 :zigzag t) "deltas: packed sint32, zigzag, :i32"))
  (check (getf (facts *order* "status") :enum) "shop.v1.Status" "status :enum")
  (check (getf (facts *order* "lines") :message) "shop.v1.Order.Line" "lines :message (nested)")
  (check (getf (facts *order* "labels") :map) '(:key "string" :value "string") "labels :map")
  (check (getf (facts *order* "created_at") :well-known) "google.protobuf.Timestamp" "created_at :well-known")
  (check (list (getf (facts *order* "card_token") :oneof) (getf (facts *order* "voucher_code") :oneof))
         '("payment" "payment") "oneof payment")
  (let ((line (msg "shop.v1.Order.Line")))
    (out "~%Nested Order.Line:~%")
    (dolist (n '("sku" "quantity" "price_cents"))
      (let ((*print-right-margin* 200))
        (out "  ~13a ~s~%" n (facts line n))))
    (check (getf (facts line "quantity") :type) :u32 "quantity :u32")
    (check (getf (facts line "price_cents") :type) :i64 "price_cents :i64")))

;;; 3 ---------------------------------------------------------------------------

(defun demo-file-and-enum ()
  (let ((file (proto:find-proto-file "shop.proto"))
        (*print-right-margin* 100))
    (out "(find-proto-file \"shop.proto\"):~%")
    (loop for (k v) on file by #'cddr
          do (out "  ~s ~s~%" k v))
    (check (getf file :package) "shop.v1" ":package")
    (out "~%(proto-enum-info 'shop.v1.status):~%  ~s~%"
         (proto:proto-enum-info (msg "shop.v1.Status")))))

;;; 4 ---------------------------------------------------------------------------

(defun table (&rest kv)
  (let ((h (make-hash-table :test #'equal)))
    (loop for (k v) on kv by #'cddr do (setf (gethash k h) v))
    h))

(defun unhash (v)
  "V with hash tables as sorted alists and vectors as lists, for printing."
  (typecase v
    (hash-table (sort (loop for k being the hash-keys of v using (hash-value x) collect (cons k (unhash x)))
                      #'string< :key #'car))
    (string v)
    (vector (map 'list #'unhash v))
    (cons (cons (unhash (car v)) (unhash (cdr v))))
    (t v)))

(defun demo-instance ()
  (let* ((source (table "id" "ord-42"
                        "status" "STATUS_OPEN"
                        "lines" (vector (table "sku" "BOOK-1" "quantity" 2 "price_cents" 1250)
                                        (table "sku" "PEN-7" "quantity" 10 "price_cents" 99))
                        "deltas" (vector 3 -1 4)
                        "labels" (table "gift" "yes")
                        "card_token" "tok_visa"))
         (order (schema:parse *order* source)))
    (out "(parse 'shop.v1.order <hash table>) => ~s~%" order)
    (dolist (s (schema:schema-slots *order*))
      (let ((n (c2mop:slot-definition-name s)))
        (out "  ~30a ~s~%" n (if (slot-boundp order n) (slot-value order n) :unbound))))
    (check (slot-value order (c2mop:slot-definition-name (slot-named *order* "status")))
           :status-open "STATUS_OPEN -> :status-open")
    (check (length (slot-value order (c2mop:slot-definition-name (slot-named *order* "lines"))))
           2 "two Line instances")
    (let ((*print-right-margin* 200))
      (out "~%(dump order :as :alist), nested tables shown as sorted alists:~%")
      (loop for (k . v) in (sort (schema:dump order :as :alist) #'<
                                 :key (lambda (e) (getf (facts *order* (car e)) :number)))
            do (out "  ~14s ~s~%" k (unhash v)))
      (out "~%(dump order :as :plist) puts values before keys (schema-protocol#20):~%  ~s~%"
           (unhash (schema:dump order :as :plist))))
    (out "~%Both oneof members set (card_token and voucher_code):~%  ~a~%"
         (handler-case
             (let ((o (schema:parse *order* (table "card_token" "t" "voucher_code" "v"))))
               (format nil "accepted: ~s" (unhash (schema:dump o :as :alist))))
           (error (c) (format nil "~(~a~): ~a" (type-of c) c))))
    (let ((wk (proto:find-proto-type "google.protobuf.Timestamp")))
      (out "~%(find-proto-type \"google.protobuf.Timestamp\") => ~s~%  lisp type ~s, file ~s~%"
           wk (proto:proto-type-lisp-type wk) (proto:proto-type-file wk)))))

;;; 5 ---------------------------------------------------------------------------

(defun demo-emit ()
  (let ((text (proto:emit-proto "shop.proto")))
    (out "(emit-proto \"shop.proto\"):~%~%~a~%" text)
    (multiple-value-bind (again) (schema:parse-schema text :format :proto :message "Order")
      (out "emit -> parse-schema: ~s~%" again)
      (check (mapcar (lambda (s) (schema:slot-annotation s :proto))
                     (schema:schema-slots again))
             (mapcar (lambda (s) (schema:slot-annotation s :proto))
                     (schema:schema-slots *order*))
             "slot facts equal after emit -> parse"))
    (out "~%(emit-proto 'shop.v1.order) (one message with its nested types):~%~%~a~%"
         (proto:emit-proto (msg "shop.v1.Order")))))

;;; 6 ---------------------------------------------------------------------------

(defun demo-error ()
  (handler-case
      (schema:parse-schema (format nil "syntax = \"proto3\";~%message A {~%  int32 x = ;~%}")
                           :format :proto)
    (proto:proto-schema-error (c)
      (out "proto-schema-error: ~a~%  line ~s, column ~s, file ~s~%" c
           (proto:proto-error-line c) (proto:proto-error-column c) (proto:proto-error-file c))
      (check (proto:proto-error-line c) 3 "error line"))))

(defun run-demos ()
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 110))
    (format t "~&schema-protocol-proto ~a on schema-protocol ~a (~a ~a, ~a)~%"
            (asdf:component-version (asdf:find-system "schema-protocol-proto"))
            (asdf:component-version (asdf:find-system "schema-protocol"))
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (section "1. parse-schema :format :proto" (demo-parse))
    (section "2. :proto slot annotations" (demo-slot-facts))
    (section "3. find-proto-file and proto-enum-info" (demo-file-and-enum))
    (section "4. An instance from a hash table" (demo-instance))
    (section "5. emit-proto and the round trip" (demo-emit))
    (section "6. proto-schema-error with line and column" (demo-error))
    (banner "Summary")
    (format t "~d results checked: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
