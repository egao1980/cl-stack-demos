(in-package #:harness-demos-json-builtin)

(defvar *ok* t "NIL once any check fails.")

(defun check (got want label)
  "Print LABEL and GOT; note a failure when GOT is not EQUALP to WANT."
  (let ((pass (equalp got want)))
    (unless pass (setf *ok* nil))
    (format t "~&  ~:[FAIL~;ok  ~] ~a: ~s~%" pass label got)
    pass))

(defun signalled (thunk)
  "The JSON-ERROR THUNK signals, or NIL."
  (handler-case (progn (funcall thunk) nil)
    (json:json-error (c) c)))

;;; 1. No backend system ------------------------------------------------------

(defun show-no-backend ()
  (format t "~&1. No backend system loaded~%")
  (check (list (asdf:component-loaded-p "json-backend-jzon")
               (asdf:component-loaded-p "json-backend-yason")
               json:*json-backend*)
         '(nil nil nil)
         "jzon, yason, *json-backend*")
  (let ((value (json:decode "{\"name\":\"Ada\",\"langs\":[\"lisp\",\"ml\"],\"born\":1815,\"pi\":3.14159,\"alive\":false,\"x\":null}")))
    (check (list (gethash "name" value) (gethash "langs" value)
                 (gethash "born" value) (gethash "pi" value)
                 (gethash "alive" value) (gethash "x" value))
           (list "Ada" #("lisp" "ml") 1815 3.14159d0 nil :null)
           "decode name langs born pi alive x"))
  (check (json:encode '(("z" . 1) ("a" . #(1.5d0 "é" :null)) ("t" . t)))
         "{\"z\":1,\"a\":[1.5,\"é\",null],\"t\":true}"
         "encode keeps alist order")
  (check (json:decode-octets (json:encode-to-octets #("😀" 1)))
         #("😀" 1)
         "octets round trip")
  (check json:*json-backend* nil "*json-backend* after all that"))

;;; 2. Numbers as jzon reads and writes them ---------------------------------

(defun show-numbers ()
  (format t "~&2. Numbers~%")
  (let ((v (json:decode "[12345678901234567890123, -0, 0.1, 1e300, 5e-324]")))
    (check (map 'list #'type-of v)
           (list (type-of 12345678901234567890123) 'double-float 'double-float
                 'double-float 'double-float)
           "types")
    (check (aref v 0) 12345678901234567890123 "big integer"))
  (check (json:encode (vector 1.0d300 least-positive-double-float 1/2 -0.0d0))
         "[1.0e300,4.9e-324,0.5,-0.0]"
         "floats written as jzon writes them")
  (let ((c (signalled (lambda () (json:decode "1e400")))))
    (check (and c (typep c 'json:json-parse-error)) t
           "1e400 is outside the double range: json-parse-error")))

;;; 3. Limits and duplicate names --------------------------------------------

(defun show-limits ()
  (format t "~&3. Limits and duplicate names~%")
  (let ((c (signalled (lambda () (json:decode "[[[[1]]]]" :max-depth 3)))))
    (check (and c (list (type-of c) (json:json-limit-error-limit c)
                        (json:json-limit-error-value c)))
           '(json:json-parse-limit-error :max-depth 3)
           "depth 4 with :max-depth 3"))
  (let ((c (signalled (lambda () (json:decode "{\"a-long-name\":1}" :max-string-length 5)))))
    (check (and c (json:json-limit-error-limit c)) :max-string-length
           "member names count for :max-string-length"))
  (let ((c (signalled (lambda () (json:decode (make-string 5000 :initial-element #\7))))))
    (check (and c (json:json-limit-error-limit c)) :max-number-length
           "5000 digits against the 4300 default"))
  (let ((text "{\"color\":\"blue\",\"color\":\"gold\"}"))
    (check (list (gethash "color" (json:decode text :duplicate-keys :first))
                 (gethash "color" (json:decode text :duplicate-keys :last))
                 (gethash "color" (json:decode text)))
           '("blue" "gold" "gold")
           ":first, :last, the backend's own (:last)")
    (let ((c (signalled (lambda () (json:decode text :duplicate-keys :error)))))
      (check (and c (type-of c)) 'json:json-duplicate-name-error ":error"))))

;;; 4. A cut reply: the condition and the restart ----------------------------

(defun show-truncation ()
  (format t "~&4. A cut reply~%")
  (let* ((text "{\"tool\":\"search\",\"args\":{\"q\":\"lisp")
         (c (signalled (lambda () (json:decode text)))))
    (check (and c (list (type-of c)
                        (serdes:serdes-parse-error-position c)
                        (serdes:serdes-syntax-error-eof-p c)
                        (json:json-error-cause c)))
           (list 'json:json-syntax-error (length text) t nil)
           "strict decode: json-syntax-error at the end, no foreign cause")
    (let ((v (handler-bind ((json:json-syntax-error
                              (lambda (c)
                                (when (serdes:serdes-syntax-error-eof-p c)
                                  (serdes:close-document c)))))
               (json:decode text))))
      (check (gethash "q" (gethash "args" v)) "lisp"
             "CLOSE-DOCUMENT restart closed the string and both objects"))
    (multiple-value-bind (v incomplete) (json:decode text :partial t)
      (check (list (gethash "tool" v) (type-of incomplete)) '("search" json:json-syntax-error)
             ":partial t gives the value, and the cut as a condition")))
  (let ((c (signalled (lambda () (json:decode "[1, @]")))))
    (check (and c (null (find-restart 'serdes:close-document c))) t
           "[1, @] is not a cut: no CLOSE-DOCUMENT")))

;;; 5. Choosing it explicitly ------------------------------------------------

(defun show-explicit ()
  (format t "~&5. Choosing the built-in backend~%")
  (let ((json:*json-backend* nil))
    (let ((backend (json:use-builtin-backend)))
      (check (list (typep backend 'json:builtin-backend)
                   (eq backend json:*json-backend*)
                   (typep (json:make-builtin-backend) 'json:json-backend))
             '(t t t)
             "use-builtin-backend sets *json-backend*")
      (check (json:backend-decode backend "[1,{\"a\":2}]" :max-depth nil)
             (let ((h (make-hash-table :test #'equal)))
               (setf (gethash "a" h) 2)
               (vector 1 h))
             "backend-decode on it directly"))))

(defun run-demos ()
  "Run every section; T when every check passed."
  (setf *ok* t)
  (handler-case
      (progn (show-no-backend)
             (show-numbers)
             (show-limits)
             (show-truncation)
             (show-explicit))
    (error (e)
      (setf *ok* nil)
      (format t "~&!! unexpected ~s: ~a~%" (type-of e) e)))
  (format t "~&~:[Some checks failed.~;All checks passed.~]~%" *ok*)
  *ok*)
