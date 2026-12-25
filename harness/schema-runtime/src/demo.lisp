(in-package #:harness-demos-schema-runtime)

;;;; schema-protocol 0.7.0: schemas made at run time from data.
;;;; A plugin host reads record declarations (plain lists) and makes one
;;;; schema per record, drops them again, and hears about unknown types.

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "  [~:[FAIL~;ok~]] ~A~%" ok label))

(defun section (n title)
  (format t "~%~D. ~A~%" n title))

(defun show (label value)
  (format t "  ~A~%    => ~S~%" label value))

(defun plist-of (object)
  (sch:dump object :as :plist))

;;; Record declarations as a plugin manifest would carry them: data, not code.
(defparameter *manifest*
  '((stock-line ((count (integer 0)) (type (member :box :crate))
                 (position string :optional t)))
    (price-tag ((amount real :minimum 0) (currency string :default "EUR")))))

(defun demo-make-schema ()
  (section 1 "make-schema from data: named classes, no functions defined")
  (let ((before (length (sch:list-schemas))))
    (dolist (record *manifest*)
      (destructuring-bind (name slots) record
        (show (format nil "(make-schema '~(~A~) '~S)" name slots)
              (class-name (sch:make-schema name slots)))))
    (check "two schemas registered" (= (+ before 2) (length (sch:list-schemas))))
    (let ((line (sch:parse 'stock-line '(:count 3 :type "crate") :coerce t)))
      (show "(dump (parse 'stock-line '(:count 3 :type \"crate\") :coerce t))" (plist-of line))
      (check "slots named cl:count, cl:type, cl:position: no package lock"
             (equal (plist-of line) '(:count 3 :type :crate))))
    (check "no accessor defined for a manifest slot"
           (not (fboundp 'amount)))
    (let ((tag (sch:parse 'price-tag '(:amount 9.5))))
      (check ":default fills currency" (equal (getf (plist-of tag) :currency) "EUR")))
    (handler-case (progn (sch:parse 'price-tag '(:amount -1)) (check "negative amount refused" nil))
      (sch:schema-validation-error (e)
        (show "(parse 'price-tag '(:amount -1))" (princ-to-string e))
        (check "negative amount refused" t)))))

(defun demo-anonymous ()
  (section 2 "Anonymous schema: NAME NIL, not registered")
  (let* ((before (sch:list-schemas))
         (class (sch:make-schema nil '((query string :min-length 1) (limit (integer 1 100) :default 10)))))
    (show "(class-name (make-schema nil ...))" (class-name class))
    (check "list-schemas unchanged" (equal before (sch:list-schemas)))
    (show "(dump (parse class '(:query \"lisp\")))" (plist-of (sch:parse class '(:query "lisp"))))
    (check "parse / dump take the class object"
           (equal (plist-of (sch:parse class '(:query "lisp"))) '(:query "lisp" :limit 10)))))

(sch:defschema settings ()
  (count integer)
  (label string :accessor settings-label)
  (:accessors nil))

(defun demo-accessors ()
  (section 3 "defschema (:accessors nil)")
  (let ((s (sch:parse 'settings '(:count 2 :label "main"))))
    (check "slot COUNT gets no accessor (no (setf count) lock)" (not (fboundp 'settings-count)))
    (show "(settings-label s)  ; an explicit :accessor still counts" (settings-label s))
    (check "explicit :accessor defined" (equal (settings-label s) "main"))))

(defun demo-remove ()
  (section 4 "remove-schema: the registry does not grow")
  (let ((old (sch:parse 'price-tag '(:amount 2))))
    (show "(remove-schema 'price-tag)" (sch:remove-schema 'price-tag))
    (check "gone from list-schemas" (not (member 'price-tag (sch:list-schemas))))
    (check "gone from find-class" (null (find-class 'price-tag nil)))
    (show "(remove-schema 'price-tag) again" (sch:remove-schema 'price-tag))
    (show "(dump old-instance)" (plist-of old))
    (check "an instance made before still dumps" (equal (plist-of old) '(:amount 2 :currency "EUR")))
    (sch:remove-schema 'stock-line)))

(defun demo-type-warning ()
  (section 5 "Failure paths: unknown slot type, :accessor in make-schema")
  (let ((seen '()))
    (handler-bind ((sch:schema-type-warning
                     (lambda (w)
                       (push (list (sch:schema-type-warning-schema w)
                                   (sch:schema-type-warning-slot w)
                                   (sch:schema-type-warning-type w))
                             seen)
                       (format t "  warning: ~A~%  -> muffle-warning, keep the class~%" w)
                       (muffle-warning w))))
      (sch:make-schema 'shipment '((weight kilograms) (note (or :null string)))))
    (check "one schema-type-warning, for WEIGHT only"
           (equal seen '((shipment weight kilograms))))
    (check "the class exists anyway (forward reference)" (sch:find-schema 'shipment nil))
    (deftype kilograms () '(real 0))
    (show "after (deftype kilograms ...): (dump (parse 'shipment '(:weight 12.5 :note :null)))"
          (plist-of (sch:parse 'shipment '(:weight 12.5 :note :null))))
    (check "parses once the type exists"
           (eql 12.5 (getf (plist-of (sch:parse 'shipment '(:weight 12.5 :note :null))) :weight)))
    (sch:remove-schema 'shipment))
  (handler-case (progn (sch:make-schema 'bad '((x integer :accessor bad-x)))
                       (check ":accessor refused" nil))
    (sch:schema-error (e)
      (show "(make-schema 'bad '((x integer :accessor bad-x)))" (princ-to-string e))
      (check ":accessor refused with schema-error, nothing defined"
             (and (not (fboundp 'bad-x)) (null (find-class 'bad nil)))))))

(defun run-demos ()
  (setf *checks* 0 *failures* 0)
  (let ((*package* (find-package '#:harness-demos-schema-runtime)))
    (format t "schema-protocol ~A: make-schema / remove-schema / (:accessors nil) / schema-type-warning~%"
            (asdf:component-version (asdf:find-system "schema-protocol")))
    (demo-make-schema)
    (demo-anonymous)
    (demo-accessors)
    (demo-remove)
    (demo-type-warning))
  (format t "~%~D checks, ~D mismatches~%" *checks* *failures*)
  (zerop *failures*))
