;;;; Checks that belong to a tagged union: keywords beside oneOf + discriminator
;;;; (schema-protocol-json#58) and VALIDATE-OBJECT-AS (schema-protocol#58).

(in-package #:harness-demos-schema-union)

(defvar *checks*)
(defvar *mismatches*)

(defun out (control &rest args) (format t "~?~%" control args))

(defun banner (title) (out "~%== ~A" title))

(defun check (label actual expected)
  "Print ACTUAL and compare it with the known answer EXPECTED."
  (incf *checks*)
  (let ((same (equal actual expected)))
    (unless same (incf *mismatches*))
    (out "  ~46A ~(~S~)~:[  MISMATCH, expected ~(~S~)~;~]" label actual same expected)))

(defun json (text) (json-protocol:decode text))

(defun verdict (schema document)
  "The class DOCUMENT is parsed to, or :REJECTED."
  (handler-case (type-of (parse schema document))
    (schema-validation-error () :rejected)))

;;; 1 The union of a JSON Schema document -----------------------------------------

(defparameter *order-schema*
  "{ \"title\": \"order\", \"type\": \"object\",
  \"properties\": {\"payment\": {\"$ref\": \"#/$defs/payment\"},
                 \"log\": {\"type\": \"array\", \"items\": {\"$ref\": \"#/$defs/payment\"}}},
  \"$defs\": {
    \"payment\": {
      \"oneOf\": [{\"$ref\": \"#/$defs/card\"}, {\"$ref\": \"#/$defs/transfer\"}],
      \"discriminator\": {\"propertyName\": \"method\"},
      \"dependentRequired\": {\"refund\": [\"reason\"]}},
    \"card\": {\"type\": \"object\", \"required\": [\"method\", \"last4\"],
      \"properties\": {\"method\": {\"const\": \"card\"}, \"last4\": {\"type\": \"string\"},
                     \"refund\": {\"type\": \"boolean\"}, \"reason\": {\"type\": \"string\"}}},
    \"transfer\": {\"type\": \"object\", \"required\": [\"method\", \"iban\"],
      \"properties\": {\"method\": {\"const\": \"transfer\"}, \"iban\": {\"type\": \"string\"},
                     \"refund\": {\"type\": \"boolean\"}, \"reason\": {\"type\": \"string\"}}}}}")

(defparameter *plain* "{\"method\":\"card\",\"last4\":\"4242\"}")
(defparameter *refund* "{\"method\":\"card\",\"last4\":\"4242\",\"refund\":true}")
(defparameter *explained*
  "{\"method\":\"card\",\"last4\":\"4242\",\"refund\":true,\"reason\":\"broken\"}")

(defun demo-json-schema ()
  (banner "1. A keyword beside oneOf: dependentRequired, a refund needs a reason")
  (compile-schema (json *order-schema*) :package '#:harness-demos-schema-union/order)
  (check "card, as a payment" (verdict 'payment (json *plain*)) 'card)
  (check "refund with a reason, as a payment" (verdict 'payment (json *explained*)) 'card)
  (check "refund without a reason, as a payment" (verdict 'payment (json *refund*)) :rejected)
  (check "the same document as a card" (verdict 'card (json *refund*)) 'card)
  (flet ((order (control payment) (json (format nil control payment))))
    (check "in the property of an order"
           (verdict 'order (order "{\"payment\":~A}" *refund*)) :rejected)
    (check "in an array of an order"
           (verdict 'order (order "{\"log\":[~A]}" *refund*)) :rejected))
  (let ((card (parse 'card (json *refund*))))
    (check "validp 'card of the card made above" (validp 'card card) t)
    (check "validp 'payment of it" (validp 'payment card) nil)))

;;; 2 A check in Lisp ---------------------------------------------------------------

(defschema pet ()
  (kind keyword)
  (name string)
  (:tag kind))

(defschema cat (pet)
  (kind (eql :cat) :default :cat))

(defschema dog (pet)
  (kind (eql :dog) :default :dog))

(defschema home ()
  (pet pet :optional t))

(defmethod validate-object-as :after ((schema (eql (find-class 'pet))) object)
  "The register of pets takes no nameless one; a cat elsewhere may have no name."
  (when (and (slot-boundp object 'name) (equal "" (slot-value object 'name)))
    (schema-issue "name" "a registered pet has a name")))

(defun issues (schema document)
  "(path message) of each issue of parsing DOCUMENT."
  (handler-case (progn (parse schema document) '())
    (schema-validation-error (c)
      (loop for issue in (schema-validation-error-issues c)
            collect (list (mapcar #'princ-to-string (schema-issue-path issue))
                          (schema-issue-message issue))))))

(defun demo-method ()
  (banner "2. The same with DEFSCHEMA: a VALIDATE-OBJECT-AS method on the union")
  (let ((nameless '(:kind :cat :name "")))
    (check "a named cat, as a pet" (verdict 'pet '(:kind :cat :name "Tom")) 'cat)
    (check "a nameless cat, as a pet" (verdict 'pet nameless) :rejected)
    (check "a nameless cat, as a cat" (verdict 'cat nameless) 'cat)
    (check "issues in the slot of a home" (issues 'home `(:pet ,nameless))
           '((("pet" "name") "a registered pet has a name"))))
  (values))

;;; 3 The failure path --------------------------------------------------------------

(defun demo-restart ()
  (banner "3. Failure path: the condition, and USE-VALUE for the property")
  (let* ((seen nil)
         (order (handler-bind
                    ((schema-validation-error
                       (lambda (c)
                         (setf seen (type-of c))
                         (out "  signalled: ~A" c)
                         (use-value (parse 'payment (json *plain*)) c))))
                  (parse 'order (json (format nil "{\"payment\":~A}" *refund*))))))
    (check "condition" seen 'schema-protocol-json:json-schema-validation-error)
    (check "the order's payment: last4, any refund?"
           (let ((payment (gethash "payment" (schema-protocol:dump order))))
             (list (gethash "last4" payment) (nth-value 1 (gethash "refund" payment))))
           '("4242" nil))))

(defun run-demos ()
  "Run all sections. True when every checked result is the known answer."
  (let ((*checks* 0) (*mismatches* 0) (*package* (find-package '#:harness-demos-schema-union)) (*print-pretty* nil))
    (out "schema-protocol ~A, schema-protocol-json ~A (~A ~A, ~A)"
         (asdf:component-version (asdf:find-system "schema-protocol"))
         (asdf:component-version (asdf:find-system "schema-protocol-json"))
         (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (demo-json-schema)
    (demo-method)
    (demo-restart)
    (out "~%~D checks, ~D mismatches" *checks* *mismatches*)
    (zerop *mismatches*)))
