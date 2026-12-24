(in-package #:harness-demos-serdes-partial)

;;;; serdes-protocol 0.6.0: reference events (#47) and partial documents (#48).

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

(defun para (&rest lines)
  (format t "~&~{~a~%~}~%" lines))

(defun code-text (object &key (circle t))
  (let ((*package* (find-package '#:harness-demos-serdes-partial))
        (*print-case* :downcase)
        (*print-circle* circle)
        (*print-pretty* nil))
    (prin1-to-string object)))

(defun form-text (form)
  "FORM as source text. No #n= labels: compile-file may share equal constant subforms."
  (code-text form :circle nil))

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
       (format t "~&  ~a~%    => ~a~%" (form-text ',form) (code-text ,value))
       (check ,value ,expected (form-text ',form)))))

(defmacro show-signal (form type)
  "Print FORM and the condition of TYPE it signals."
  `(handler-case (progn ,form
                   (format t "~&  ~a  (no condition)~%" (form-text ',form))
                   (check :returned :signalled (form-text ',form)))
     (,type (c)
       (incf *checks*)
       (format t "~&  ~a~%    -> ~(~s~): ~a~%" (form-text ',form) (type-of c)
               (let ((*print-pretty* nil)) (princ-to-string c)))
       c)))

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (e)
         (push ,title *failed-sections*)
         (format t "~&!! unexpected ~s: ~a~%" (type-of e) e)))))

(defun events (source &rest keys)
  "Every (EVENT VALUE) MAP-EVENTS gives for SOURCE read as :TINY."
  (let ((out '()))
    (apply #'serdes:map-events (lambda (event value) (push (list event value) out))
           source :format :tiny keys)
    (nreverse out)))

(defun event-line (events)
  (format nil "~{~a~^ ~}"
          (mapcar (lambda (e)
                    (if (second e)
                        (format nil "~(~s~) ~a" (first e) (code-text (second e)))
                        (format nil "~(~s~)" (first e))))
                  events)))

(defun print-events (label events)
  (format t "~&  ~a~%    ~a~%" label (event-line events)))

(defun describe-error (c)
  "The parts of a SERDES-SYNTAX-ERROR a caller reads."
  (list (type-of c)
        :position (serdes:serdes-parse-error-position c)
        :line (serdes:serdes-parse-error-line c)
        :column (serdes:serdes-parse-error-column c)
        :eof-p (serdes:serdes-syntax-error-eof-p c)))

;;; 1. The format ---------------------------------------------------------------

(defun demo-format ()
  (para "The demo registers :TINY (src/tiny-format.lisp), a bracket-list format"
        "written the way a backend adds #47 and #48: lists of integers, \"&a\" anchors"
        "the value after it, \"*a\" refers to it. Lists decode to vectors. The real"
        "formats follow: json-protocol#93, yaml-protocol#63 and #64.")
  (show (serdes:decode "[1, [2, 3], 4]" :format :tiny) #(1 #(2 3) 4))
  (print-events "(events \"[1, [2, 3], 4]\")" (events "[1, [2, 3], 4]")))

;;; 2. Reference events -------------------------------------------------------

(defun demo-references ()
  (para "By default (:aliases :replay) an alias replays the anchored list, as in"
        "serdes-protocol 0.5.0. The copy is a new list, and a list that holds itself"
        "has no finite replay:")
  (print-events "(events \"[&x [1, 2], *x]\")" (events "[&x [1, 2], *x]"))
  (show-signal (events "&loop [1, *loop]") serdes:serdes-decode-error)
  (para "" ":aliases :reference asks for two more event kinds. :ANCHOR comes right"
        "before the node it names, :REFERENCE stands where a whole node would. The"
        "façade passes them through as they are:")
  (print-events "(events \"[&x [1, 2], *x]\" :aliases :reference)"
                (events "[&x [1, 2], *x]" :aliases :reference))
  (show (events "&loop [1, *loop]" :aliases :reference)
        '((:anchor "loop") (:begin-array nil) (:value 1) (:reference "loop") (:end-array nil)))
  (para "" "A consumer keeps a name -> object table, binds the object at :ANCHOR before"
        "filling it, and puts that object at each :REFERENCE. BUILD in tiny-format.lisp"
        "does that, and DECODE uses it, so sharing and cycles survive:")
  (let ((shared (serdes:decode "[&x [1, 2], *x]" :format :tiny))
        (loop-value (serdes:decode "&loop [1, *loop]" :format :tiny)))
    (show (code-text shared) "#(#1=#(1 2) #1#)")
    (show (eq (aref shared 0) (aref shared 1)) t)
    (show (code-text loop-value) "#1=#(1 #1#)")
    (show (eq loop-value (aref loop-value 1)) t))
  (para "" "Anything other than :replay or :reference is a TYPE-ERROR, before any"
        "backend is asked:")
  (show-signal (events "[1]" :aliases :copy) type-error))

;;; 3. Partial documents: DECODE ----------------------------------------------

(defun demo-partial-decode ()
  (para "A document cut short, as a streamed LLM reply or a truncated log line is."
        "Strict DECODE signals SERDES-SYNTAX-ERROR, a SERDES-PARSE-ERROR with POSITION,"
        "LINE and COLUMN. EOF-P is true: the input ended inside the document.")
  (let ((c (show-signal (serdes:decode "[1, [2, 3" :format :tiny) serdes:serdes-syntax-error)))
    (show (describe-error c)
          '(serdes:serdes-syntax-error :position 9 :line 1 :column 9 :eof-p t)))
  (para "" "The backend offers the CLOSE-DOCUMENT restart with the error. :PARTIAL T is"
        "a handler that invokes it: the open lists are closed at the cut and DECODE"
        "returns the value and INCOMPLETE, the condition it closed (NIL when the"
        "document was whole).")
  (show (multiple-value-list (serdes:decode "[1, [2, 3]]" :format :tiny :partial t))
        '(#(1 #(2 3)) nil))
  (multiple-value-bind (value incomplete)
      (serdes:decode "[1, [2, 3" :format :tiny :partial t)
    (show value #(1 #(2 3)))
    (show (describe-error incomplete)
          '(serdes:serdes-syntax-error :position 9 :line 1 :column 9 :eof-p t)))
  (para "" "One knob covers malformed text too: the cut is the first bad character, and"
        "text after it is ignored. EOF-P is NIL there.")
  (multiple-value-bind (value incomplete)
      (serdes:decode (format nil "[1, 2,~%  3; 4]") :format :tiny :partial t)
    (show value #(1 2 3))
    (show (describe-error incomplete)
          '(serdes:serdes-syntax-error :position 10 :line 2 :column 3 :eof-p nil)))
  (show (serdes:decode-octets (map '(vector (unsigned-byte 8)) #'char-code "[7, [8")
                              :format :tiny :partial t)
        #(7 #(8)))
  (para "" "The restart is there for strict DECODE as well, so a caller can decide per"
        "error. CLOSE-DOCUMENT is also a function, like CL:CONTINUE; here only"
        "truncation is accepted:")
  (flet ((accept-truncation (source)
           (handler-bind ((serdes:serdes-syntax-error
                            (lambda (c)
                              (when (serdes:serdes-syntax-error-eof-p c)
                                (serdes:close-document c)))))
             (serdes:decode source :format :tiny))))
    (show (accept-truncation "[1, [2") #(1 #(2)))
    (show-signal (accept-truncation "[1, 2; 3]") serdes:serdes-syntax-error))
  (show (serdes:close-document) nil))

;;; 4. Partial documents: event parsers ---------------------------------------

(defun demo-partial-events ()
  (para "Events already handed out cannot be taken back, so a strict event parser"
        "gives the events up to the cut and then signals:")
  (let ((seen '()))
    (show-signal (serdes:map-events (lambda (e v) (push (list e v) seen))
                                    "[1, [2, 3" :format :tiny)
                 serdes:serdes-syntax-error)
    (print-events "events before the error" (reverse seen)))
  (para "" "With :PARTIAL T the parser emits the end events of the open lists, then"
        "EOF; EVENT-PARSER-INCOMPLETE gives the condition it closed. The events are"
        "those of the value partial DECODE returns.")
  (serdes:with-event-parser (p "[1, [2, 3" :format :tiny :partial t)
    (show (serdes:event-parser-incomplete p) nil)
    (let ((out (loop for (event value) = (multiple-value-list (serdes:parse-next-event p))
                     while event collect (list event value))))
      (print-events "(with-event-parser (p \"[1, [2, 3\" :format :tiny :partial t) ...)" out)
      (show (build out) (serdes:decode "[1, [2, 3" :format :tiny :partial t)))
    (show (describe-error (serdes:event-parser-incomplete p))
          '(serdes:serdes-syntax-error :position 9 :line 1 :column 9 :eof-p t)))
  (para "" ":partial and :aliases combine:")
  (print-events "(events \"&x [1, [2, *x\" :aliases :reference :partial t)"
                (events "&x [1, [2, *x" :aliases :reference :partial t)))

;;; 5. What is never closed ---------------------------------------------------

(defun demo-never-closed ()
  (para "Limits stay in force in partial mode. Past one the backend signals a plain"
        "SERDES-DECODE-ERROR, and no CLOSE-DOCUMENT is offered:")
  (show-signal (serdes:decode (make-string 20 :initial-element #\[) :format :tiny :partial t)
               serdes:serdes-decode-error)
  (para "" "Nor is an alias error, or a cut before any value began: there is nothing"
        "to return, so the syntax error stands.")
  (show-signal (serdes:decode "[*nowhere]" :format :tiny :partial t) serdes:serdes-decode-error)
  (show-signal (serdes:decode "]" :format :tiny :partial t) serdes:serdes-syntax-error)
  (show (handler-case (serdes:decode "]" :format :tiny :partial t)
          (serdes:serdes-syntax-error (c) (find-restart 'serdes:close-document c)))
        nil))

;;; Running -------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '()))
    (format t "~&serdes-protocol ~a~%"
            (asdf:component-version (asdf:find-system "serdes-protocol")))
    (section "1. The :tiny format" (demo-format))
    (section "2. Reference events: :aliases :reference" (demo-references))
    (section "3. Partial documents: DECODE :partial t and CLOSE-DOCUMENT" (demo-partial-decode))
    (section "4. Partial documents: event parsers" (demo-partial-events))
    (section "5. What is never closed" (demo-never-closed))
    (banner "Summary")
    (format t "~d results checked: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
