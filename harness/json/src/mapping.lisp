(in-package #:harness-demos-json)

;;;; json-protocol 0.14.0 (#83): values outside the base mapping go through
;;;; the generic JSON-VALUE. Its defaults are what jzon writes, and every
;;;; backend and style uses it; callers add methods for their own classes.

(defstruct point x y)

(defclass order ()
  ((id :initarg :id)
   (status :initarg :status)
   (grade :initarg :grade)
   (where :initarg :where)
   (total :initarg :total)
   (tags :initarg :tags :type list)
   (paid :initarg :paid :type boolean)
   (note :initarg :note)))

(defclass money ()
  ((cents :initarg :cents :reader money-cents)
   (currency :initarg :currency :reader money-currency)))

(defmethod json:json-value ((m money))
  "A caller's mapping: money as an amount string and a currency code."
  (multiple-value-bind (units cents) (floor (money-cents m) 100)
    `(("amount" . ,(format nil "~D.~2,'0D" units cents))
      ("currency" . ,(string-upcase (symbol-name (money-currency m)))))))

(defun sample-order ()
  (make-instance 'order :id 42 :status :shipped :grade #\A
                        :where (make-point :x 3 :y nil)
                        :total (make-instance 'money :cents 1999 :currency :eur)
                        :tags nil :paid nil))

(defun show-mapping ()
  "One CLOS object with a keyword, a character, a structure and a caller's
class in its slots: the same bytes from jzon, yason and Python style."
  (let* ((order (sample-order))
         (jzon (let ((json:*json-backend* (json-backend-jzon:make-jzon-backend)))
                 (json:encode order)))
         (yason (let ((json:*json-backend* (json-backend-yason:make-yason-backend)))
                  (json:encode order)))
         (python (json:encode order :style :python)))
    (assert (string= jzon yason))
    (format t "~&Values outside the mapping (json-value, #83):~%  jzon:   ~A~%  yason:  ~A~%  python: ~A~%"
            jzon yason python)
    (format t "  unbound slot note left out; tags (type list) -> [], paid (type boolean) -> false, point.y -> null~%")))

(defun show-no-mapping ()
  "A complex number has no mapping: JSON-UNSUPPORTED-VALUE-ERROR on every
writer, and the caller's USE-VALUE restart writes something else."
  (dolist (backend (list (cons "Jzon" (json-backend-jzon:make-jzon-backend))
                         (cons "Yason" (json-backend-yason:make-yason-backend))))
    (let* ((json:*json-backend* (cdr backend))
           (seen nil)
           (text (handler-bind ((json:json-unsupported-value-error
                                  (lambda (c)
                                    (setf seen (json:json-error-datum c))
                                    (use-value (list (realpart seen) (imagpart seen))))))
                   (json:encode `(("z" . #c(1 2)))))))
      (assert (equal #c(1 2) seen))
      (assert (string= "{\"z\":[1,2]}" text))
      (format t "~&~A: ~S has no mapping; json-unsupported-value-error, USE-VALUE wrote ~A~%"
              (car backend) seen text))))
