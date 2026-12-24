(in-package #:harness-demos-json-partial)

;;;; json-protocol 0.16.0: partial JSON documents (json-protocol#93).

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

(defun para (&rest lines)
  (format t "~&~{~a~%~}~%" lines))

(defun code-text (object)
  (let ((*package* (find-package '#:harness-demos-json-partial))
        (*print-case* :downcase)
        (*print-circle* nil)
        (*print-pretty* nil))
    (prin1-to-string object)))

(defun check (value expected what)
  (incf *checks*)
  (unless (equalp value expected)
    (incf *mismatches*)
    (format t "~&  !! ~a: got ~a, expected ~a~%" what (code-text value) (code-text expected)))
  value)

(defmacro show (form expected)
  "Print FORM and its value; check it against EXPECTED (EQUALP)."
  (let ((value (gensym)))
    `(let ((,value ,form))
       (format t "~&  ~a~%    => ~a~%" (code-text ',form) (code-text ,value))
       (check ,value ,expected (code-text ',form)))))

(defmacro show-signal (form type)
  "Print FORM and the condition of TYPE it signals; return the condition."
  `(handler-case (progn ,form
                   (format t "~&  ~a  (no condition)~%" (code-text ',form))
                   (check :returned :signalled (code-text ',form)))
     (,type (c)
       (incf *checks*)
       (format t "~&  ~a~%    -> ~(~s~): ~a~%" (code-text ',form) (type-of c)
               (let ((*print-pretty* nil)) (princ-to-string c)))
       c)))

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (e)
         (push ,title *failed-sections*)
         (format t "~&!! unexpected ~s: ~a~%" (type-of e) e)))))

(defun backends ()
  "Both backends, by name."
  (list (cons :jzon (json-backend-jzon:make-jzon-backend))
        (cons :yason (json-backend-yason:make-yason-backend))))

(defun describe-error (c)
  "The parts of a JSON-SYNTAX-ERROR a caller reads."
  (list (type-of c)
        :position (serdes:serdes-parse-error-position c)
        :line (serdes:serdes-parse-error-line c)
        :column (serdes:serdes-parse-error-column c)
        :eof-p (serdes:serdes-syntax-error-eof-p c)))

(defun octets (&rest bytes)
  (coerce bytes '(vector (unsigned-byte 8))))

;;; 1. A reply streamed in chunks ---------------------------------------------

(defparameter *reply*
  "{\"tool\": \"search\", \"args\": {\"query\": \"lisp \\u00e9\", \"limit\": 25}, \"done\": true}"
  "A tool call as a model streams it.")

(defparameter *cuts*
  '((1 "{}")
    (9 "{}")
    (17 "{\"tool\":\"search\"}")
    (18 "{\"tool\":\"search\"}")
    (27 "{\"tool\":\"search\"}")
    (38 "{\"args\":{\"query\":\"\"},\"tool\":\"search\"}")
    (44 "{\"args\":{\"query\":\"lisp \"},\"tool\":\"search\"}")
    (50 "{\"args\":{\"query\":\"lisp é\"},\"tool\":\"search\"}")
    (56 "{\"args\":{\"query\":\"lisp é\"},\"tool\":\"search\"}")
    (62 "{\"args\":{\"limit\":2,\"query\":\"lisp é\"},\"tool\":\"search\"}")
    (70 "{\"args\":{\"limit\":25,\"query\":\"lisp é\"},\"tool\":\"search\"}")
    (75 "{\"args\":{\"limit\":25,\"query\":\"lisp é\"},\"tool\":\"search\"}")
    (79 "{\"args\":{\"limit\":25,\"query\":\"lisp é\"},\"done\":true,\"tool\":\"search\"}"))
  "Each prefix length of *REPLY* and the value DECODE :PARTIAL T gives, written back as JSON.")

(defun demo-stream ()
  (para "A model streams a tool call. After each chunk the client decodes what it has"
        "with :PARTIAL T and gets (VALUES VALUE INCOMPLETE): the open object and string"
        "are closed, a key with no value, a cut escape, a half literal (t) are dropped."
        "A number complete in the grammar is kept (2 before 25 arrives). INCOMPLETE is"
        "the JSON-SYNTAX-ERROR that was closed, NIL once the document is whole."
        "The value is shown written back with JSON:ENCODE (keys sorted).")
  (dolist (backend (backends))
    (let ((json:*json-backend* (cdr backend)))
      (format t "~&  ~(~a~):~%" (car backend))
      (loop for (n expected) in *cuts*
            for prefix = (subseq *reply* 0 n)
            do (multiple-value-bind (value incomplete) (json:decode prefix :partial t)
                 (let ((text (json:encode value)))
                   (format t "~&    ~3d ~a~%        => ~a~:[~;   (incomplete)~]~%"
                           n prefix text incomplete)
                   (check text expected (format nil "~a prefix ~d" (car backend) n))
                   (check (null incomplete) (= n (length *reply*))
                          (format nil "~a prefix ~d incomplete" (car backend) n)))))))
  (para "" "Both backends give the same values: the closing-off is one first-party pass"
        "in json-protocol in front of either backend."))

;;; 2. Syntax errors and the CLOSE-DOCUMENT restart ---------------------------

(defun demo-errors ()
  (para "Malformed text is a JSON-SYNTAX-ERROR on every backend: a JSON-PARSE-ERROR and"
        "a SERDES-PROTOCOL:SERDES-SYNTAX-ERROR, with position, line, column and EOF-P."
        "JSON-ERROR-CAUSE is the backend's own condition.")
  (let ((c (show-signal (json:decode "{\"a\": [1, @, 2]}") json:json-syntax-error)))
    (show (describe-error c)
          '(json:json-syntax-error :position 10 :line 1 :column 10 :eof-p nil))
    (show (list (typep c 'json:json-parse-error) (typep c 'serdes:serdes-syntax-error))
          '(t t))
    (show (type-of (json:json-error-cause c)) 'com.inuoe.jzon:json-parse-error))
  (para "" "yason used to return a value for some malformed text; now it is the same"
        "error there:")
  (let ((json:*json-backend* (json-backend-yason:make-yason-backend)))
    (dolist (text '("[1,]" "[01]" "2."))
      (let ((c (handler-case (progn (json:decode text) nil)
                 (json:json-syntax-error (c) c))))
        (format t "~&  yason (json:decode ~s) -> ~(~a~)~%" text (and c (type-of c)))
        (check (and c t) t (format nil "yason ~s" text)))))
  (para "" "Strict DECODE offers the SERDES-PROTOCOL:CLOSE-DOCUMENT restart with the error,"
        "so the caller decides per error. Here only truncation is closed:")
  (flet ((accept-truncation (source)
           (handler-bind ((json:json-syntax-error
                            (lambda (c)
                              (when (serdes:serdes-syntax-error-eof-p c)
                                (serdes:close-document c)))))
             (json:decode source))))
    (show (accept-truncation "[1, [2, 3") #(1 #(2 3)))
    (show-signal (accept-truncation "[1, @, 2]") json:json-syntax-error))
  (para "" "With :PARTIAL T a malformed character is a cut too; text after it is ignored:")
  (multiple-value-bind (value incomplete) (json:decode (format nil "[1,~% 2, @, 3]") :partial t)
    (show value #(1 2))
    (show (describe-error incomplete)
          '(json:json-syntax-error :position 8 :line 2 :column 4 :eof-p nil))))

;;; 3. Octets, the serdes facade, the event parser ----------------------------

(defun demo-facade ()
  (para "DECODE-OCTETS takes :PARTIAL too. Octets that end inside a UTF-8 sequence are a"
        "truncation: the cut character is dropped.")
  (show (json:decode-octets (octets 91 34 104 105 195) :partial t) #("hi"))
  (para "" "SERDES-PROTOCOL:DECODE with :FORMAT :JSON passes :PARTIAL through:")
  (show (multiple-value-bind (value incomplete)
            (serdes:decode "[1, \"ab" :format :json :partial t)
          (list value (type-of incomplete)))
        '(#(1 "ab") json:json-syntax-error))
  (para "" "The jzon event parser takes :PARTIAL T. It reads the whole source, closes it"
        "as DECODE does and emits that value's events; the half literal tr is dropped:")
  (let ((events '()))
    (serdes:map-events (lambda (event value) (push (list event value) events))
                       "{\"a\": [1, tr" :format :json :partial t)
    (show (reverse events)
          '((:begin-object nil) (:object-key "a") (:begin-array nil) (:value 1)
            (:end-array nil) (:end-object nil)))))

;;; 4. What is never closed ---------------------------------------------------

(defun demo-never-closed ()
  (para "Nothing began: the error stands, with no CLOSE-DOCUMENT restart, :PARTIAL or not.")
  (dolist (text '("" "tru" "-" "]"))
    (let ((c (handler-case (progn (json:decode text :partial t) nil)
               (json:json-syntax-error (c) c))))
      (format t "~&  (json:decode ~s :partial t) -> ~(~a~), restart ~a~%" text
              (and c (type-of c)) (and c (find-restart 'serdes:close-document c)))
      (check (and c (null (find-restart 'serdes:close-document c))) t
             (format nil "nothing began ~s" text))))
  (para "" "Invalid UTF-8 inside the octets is a JSON-PARSE-ERROR, never closed:")
  (let ((c (show-signal (json:decode-octets (octets 91 49 44 32 34 255 34 93) :partial t)
                        json:json-parse-error)))
    (show (typep c 'serdes:serdes-syntax-error) nil))
  (para "" "Limits still signal under :PARTIAL T:")
  (show-signal (let ((json:*json-max-depth* 3)) (json:decode "[[[[[1" :partial t))
               json:json-parse-limit-error))

;;; Running -------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '()))
    (format t "~&json-protocol ~a, json-backend-jzon ~a, json-backend-yason ~a, serdes-protocol ~a~%"
            (asdf:component-version (asdf:find-system "json-protocol"))
            (asdf:component-version (asdf:find-system "json-backend-jzon"))
            (asdf:component-version (asdf:find-system "json-backend-yason"))
            (asdf:component-version (asdf:find-system "serdes-protocol")))
    (section "1. A streamed reply, decoded chunk by chunk" (demo-stream))
    (section "2. JSON-SYNTAX-ERROR and the CLOSE-DOCUMENT restart" (demo-errors))
    (section "3. Octets, the serdes facade, the jzon event parser" (demo-facade))
    (section "4. What is never closed" (demo-never-closed))
    (banner "Summary")
    (format t "~d results checked: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
