(in-package #:harness-demos-serdes-events)

;;;; serdes-protocol events for :yaml (yaml-protocol 0.12.0: #47, #63, #64).

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

(defun para (&rest lines)
  (format t "~&~{~a~%~}~%" lines))

(defun code-text (object)
  (let ((*package* (find-package '#:harness-demos-serdes-events))
        (*print-case* :downcase)
        (*print-pretty* nil))
    (prin1-to-string object)))

(defun check (value expected what)
  (incf *checks*)
  (unless (equal value expected)
    (incf *mismatches*)
    (format t "~&  !! ~a: got ~a, expected ~a~%" what (code-text value) (code-text expected)))
  value)

(defmacro show (form expected)
  "Print FORM and its value; check it against EXPECTED."
  (let ((value (gensym)))
    `(let ((,value ,form))
       (format t "~&  ~a~%    => ~a~%" (code-text ',form) (code-text ,value))
       (check ,value ,expected (code-text ',form)))))

(defmacro show-signal (form type)
  `(handler-case (progn ,form
                        (format t "~&  ~a  (no condition)~%" (code-text ',form))
                        (check :returned :signalled (code-text ',form)))
     (,type (c)
       (incf *checks*)
       (format t "~&  ~a~%    -> ~(~s~): ~a~%" (code-text ',form) (type-of c) c))))

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (e)
         (push ,title *failed-sections*)
         (format t "~&!! unexpected ~s: ~a~%" (type-of e) e)))))

(defun lines (&rest lines)
  (format nil "~{~a~%~}" lines))

(defun print-text (label text)
  (format t "~&  ~a~%~{    | ~a~%~}" label
          (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline))))

;;; Events --------------------------------------------------------------------

(defun events (source format &rest keys)
  "Every (EVENT VALUE) that MAP-EVENTS gives for SOURCE read as FORMAT."
  (let ((out '()))
    (apply #'serdes:map-events
           (lambda (event value) (push (list event value) out))
           source :format format keys)
    (nreverse out)))

(defun event-text (event)
  (if (member (first event) '(:value :object-key))
      (format nil "~(~s~) ~a" (first event) (code-text (second event)))
      (format nil "~(~s~)" (first event))))

(defun print-events (events)
  (dolist (event events)
    (format t "~&      ~a~%" (event-text event))))

(defun print-side-by-side (left right)
  (format t "~&      ~30a  ~a~%" ":format :json" ":format :yaml")
  (loop for i below (max (length left) (length right))
        for l = (nth i left)
        for r = (nth i right)
        do (format t "~&      ~30a  ~a~@[   <- differs~]~%"
                   (if l (event-text l) "") (if r (event-text r) "")
                   (not (equal l r)))))

;;; 1. The same events for both formats ---------------------------------------

(defparameter *json-config*
  "{\"service\":\"billing\",\"port\":8080,\"debug\":false,\"tags\":[\"eu\",\"blue\"],\"limits\":{\"rps\":250.5,\"burst\":null}}")

(defparameter *yaml-config*
  (lines "service: billing" "port: 8080" "debug: false" "tags: [eu, blue]"
         "limits:" "  rps: 250.5" "  burst: ~"))

(defun numbers-in (source format)
  "Every number in SOURCE, in document order. Written once for any format."
  (let ((out '()))
    (serdes:map-events (lambda (event value)
                         (when (and (eq event :value) (numberp value))
                           (push value out)))
                       source :format format)
    (nreverse out)))

(defun demo-same-events ()
  (para "One service config, written as JSON and as YAML. MAP-EVENTS reads each"
        "with its :format and gives the same events: keys are strings, ~ is :null,"
        "false is NIL, 250.5 a double.")
  (print-text ":json" *json-config*)
  (print-text ":yaml" *yaml-config*)
  (let ((json-events (events *json-config* :json))
        (yaml-events (events *yaml-config* :yaml)))
    (print-side-by-side json-events yaml-events)
    (show (equal (events *json-config* :json) (events *yaml-config* :yaml)) t))
  (para "" "Code written against events works for both formats as it is:")
  (show (numbers-in *json-config* :json) '(8080 250.5d0))
  (show (numbers-in *yaml-config* :yaml) '(8080 250.5d0)))

;;; 2. Pulling one event at a time --------------------------------------------

(defun find-key (source format key)
  "The value under the top-level KEY of SOURCE, pulled one event at a time.
   Stops at that value. A collection gives its begin event. Returns the value
   and how many PARSE-NEXT-EVENT calls it made."
  (serdes:with-event-parser (parser source :format format)
    (loop with depth = 0
          for n from 1
          do (multiple-value-bind (event value) (serdes:parse-next-event parser)
               (case event
                 ((nil) (return (values nil n)))
                 ((:begin-object :begin-array) (incf depth))
                 ((:end-object :end-array) (decf depth))
                 (:object-key
                  (when (and (= depth 1) (string= value key))
                    (return (values (nth-value 1 (serdes:parse-next-event parser))
                                    (1+ n))))))))))

(defun demo-pull ()
  (para "WITH-EVENT-PARSER and PARSE-NEXT-EVENT pull one event per call. FIND-KEY"
        "stops as soon as it has the value under a top-level key; the parser is"
        "closed on the way out. The second value is the number of PARSE-NEXT-EVENT"
        "calls: 5 for \"port\", and all 20 events plus the end for a missing key.")
  (show (multiple-value-list (find-key *yaml-config* :yaml "port")) '(8080 5))
  (show (multiple-value-list (find-key *json-config* :json "port")) '(8080 5))
  (show (multiple-value-list (find-key *yaml-config* :yaml "owner")) '(nil 21))
  (para "" "After the last event every call gives NIL:")
  (show (serdes:with-event-parser (p "7" :format :yaml)
          (list (multiple-value-list (serdes:parse-next-event p))
                (multiple-value-list (serdes:parse-next-event p))
                (multiple-value-list (serdes:parse-next-event p))))
        '((:value 7) (nil nil) (nil nil))))

;;; 3. What only YAML has -------------------------------------------------------

(defparameter *yaml-anchors*
  (lines "base: &base {host: db.internal, port: 5432}"
         "dev:"
         "  <<: *base"
         "  host: localhost"
         "replica: *base"))

(defparameter *json-expanded*
  "{\"base\":{\"host\":\"db.internal\",\"port\":5432},\"dev\":{\"host\":\"localhost\",\"port\":5432},\"replica\":{\"host\":\"db.internal\",\"port\":5432}}")

(defun demo-yaml-only ()
  (para "Anchors, aliases and << merges have no event of their own. An alias replays"
        "the anchored node's events, a merge gives the merged mapping, so the"
        "events are those of the JSON with the copies written out.")
  (print-text ":yaml" *yaml-anchors*)
  (print-events (events *yaml-anchors* :yaml))
  (show (equal (events *yaml-anchors* :yaml) (events *json-expanded* :json)) t)
  (para "" "Several documents in one stream give their events back to back:")
  (show (events (lines "--- 1" "--- [a, b]" "--- {k: v}") :yaml)
        '((:value 1)
          (:begin-array nil) (:value "a") (:value "b") (:end-array nil)
          (:begin-object nil) (:object-key "k") (:value "v") (:end-object nil)))
  (para "" "Core tags resolve; other tags are dropped and the scalar stays a string."
        "Non-string keys become their text, as DECODE gives them:")
  (show (events (lines "--- !!str 7" "--- !Ref web-sg" "--- !!float 1") :yaml)
        '((:value "7") (:value "web-sg") (:value 1.0d0)))
  (show (events "{1: one, true: yes}" :yaml)
        '((:begin-object nil) (:object-key "1") (:value "one")
          (:object-key "true") (:value "yes") (:end-object nil))))

;;; 4. Errors -------------------------------------------------------------------

(defun events-with-retry (source format max-depth)
  "EVENTS under MAX-DEPTH, with a RETRY-DEEPER restart that reads SOURCE again
   under a new limit."
  (restart-case (events source format :max-depth max-depth)
    (retry-deeper (new-depth)
      :report "Read the source again with a higher :max-depth."
      (events-with-retry source format new-depth))))

(defun read-nested (source format)
  "Event count for SOURCE, starting at :max-depth 2. One handler for both
   formats doubles the limit through RETRY-DEEPER. Second value: the limit
   errors it saw, as (TYPE LIMIT VALUE)."
  (let ((seen '()))
    (handler-bind ((json:json-parse-limit-error
                     (lambda (c)
                       (push (list (type-of c) (json:json-limit-error-limit c)
                                   (json:json-limit-error-value c))
                             seen)
                       (invoke-restart 'retry-deeper
                                       (* 2 (json:json-limit-error-value c))))))
      (let ((count (length (events-with-retry source format 2))))
        (values count (reverse seen))))))

(defun demo-errors ()
  (para "Nesting past :max-depth is a YAML-PARSE-LIMIT-ERROR, which is also a"
        "JSON-PARSE-LIMIT-ERROR with LIMIT and VALUE, so one handler serves both"
        "formats. The event parser has no restart of its own: the caller's"
        "RETRY-DEEPER reads again with twice the limit.")
  (show-signal (events "[[[[1]]]]" :yaml :max-depth 2) y:yaml-parse-limit-error)
  (show (multiple-value-list (read-nested "[[[[1]]]]" :yaml))
        '(9 ((y:yaml-parse-limit-error :max-depth 2))))
  (show (multiple-value-list (read-nested "[[[[1]]]]" :json))
        '(9 ((json:json-parse-limit-error :max-depth 2))))
  (para "" "In the default :aliases :replay mode a node that contains itself has no"
        "finite event form (section 5 has the mode that does). Broken text fails"
        "when the parser is made, with its position:")
  (show-signal (events "&loop [1, *loop]" :yaml) y:yaml-parse-error)
  (show-signal (events (lines "- 1" "- [2,") :yaml) y:yaml-syntax-error))

;;; 5. Reference events -------------------------------------------------------

(defparameter *yaml-shared*
  (lines "defaults: &d {retries: 3}"
         "jobs:"
         "  - &loop {name: poll, retry: *d}"
         "  - {name: watch, next: *loop}"))

(defun rebuild (source)
  "Rebuild SOURCE from its :aliases :reference events: a name table filled at
   :ANCHOR and read at :REFERENCE, so each reference is the same object."
  (let ((names (make-hash-table :test 'equal))
        (stack '())
        (key nil)
        (anchor nil)
        (root nil))
    (labels ((place (object)
               (let ((top (first stack)))
                 (cond ((null top) (setf root object))
                       ((hash-table-p top) (setf (gethash key top) object))
                       (t (vector-push-extend object top)))))
             (start (object)
               (when anchor
                 (setf (gethash anchor names) object
                       anchor nil))
               (place object)))
      (serdes:map-events
       (lambda (event value)
         (ecase event
           (:anchor (setf anchor value))
           (:reference (place (gethash value names)))
           (:object-key (setf key value))
           (:value (start value))
           (:begin-object
            (let ((table (make-hash-table :test 'equal)))
              (start table)
              (push table stack)))
           (:begin-array
            (let ((vector (make-array 0 :adjustable t :fill-pointer 0)))
              (start vector)
              (push vector stack)))
           ((:end-object :end-array) (pop stack))))
       source :format :yaml :aliases :reference)
      root)))

(defun shape (doc)
  "Sharing and cycles in a *YAML-SHARED* graph, as booleans."
  (let* ((jobs (gethash "jobs" doc))
         (poll (aref jobs 0))
         (watch (aref jobs 1)))
    (list :retry-is-defaults (eq (gethash "retry" poll) (gethash "defaults" doc))
          :next-is-poll (eq (gethash "next" watch) poll)
          :retries (gethash "retries" (gethash "retry" poll)))))

(defun demo-references ()
  (para ":aliases :reference gives anchors and aliases as events of their own:"
        "(:anchor NAME) before each anchored node, (:reference NAME) at each alias."
        "The stream stays finite for a node that contains itself.")
  (show (events "&loop [1, *loop]" :yaml :aliases :reference)
        '((:anchor "loop") (:begin-array nil) (:value 1) (:reference "loop")
          (:end-array nil)))
  (print-text ":yaml" *yaml-shared*)
  (print-events (events *yaml-shared* :yaml :aliases :reference))
  (para "" "REBUILD binds each anchored object by name and places that object at"
        "each reference. It gives the same sharing DECODE gives:")
  (show (shape (rebuild *yaml-shared*)) '(:retry-is-defaults t :next-is-poll t :retries 3))
  (show (shape (y:decode *yaml-shared*)) '(:retry-is-defaults t :next-is-poll t :retries 3))
  (show (let ((v (rebuild "&self [1, *self]"))) (eq (aref v 1) v)) t)
  (para "" "Keys stay key strings; << merges stay expanded, as in replay mode:")
  (show (events (lines "&k name: a" "other: {<<: {x: 1}, y: 2}") :yaml :aliases :reference)
        '((:begin-object nil) (:object-key "name") (:value "a")
          (:object-key "other") (:begin-object nil) (:object-key "x") (:value 1)
          (:object-key "y") (:value 2) (:end-object nil) (:end-object nil))))

;;; 6. Partial documents -------------------------------------------------------

(defun json-text (value)
  (serdes:encode value :format :json))

(defun closed (text)
  "DECODE TEXT with :partial t: the value as JSON text and the type of the
   third value, INCOMPLETE."
  (multiple-value-bind (value raw incomplete) (y:decode text :partial t)
    (declare (ignore raw))
    (list (json-text value) (type-of incomplete))))

(defun decode-closing (text)
  "DECODE TEXT; a YAML-SYNTAX-ERROR is answered with the CLOSE-DOCUMENT restart
   when the decoder offers it. Second value: the error and whether it was closed."
  (let ((seen nil))
    (handler-case
        (handler-bind ((y:yaml-syntax-error
                         (lambda (c)
                           (let ((r (find-restart 'serdes:close-document c)))
                             (setf seen (list (type-of c) (serdes:serdes-syntax-error-eof-p c)
                                              (and r t)))
                             (when r (invoke-restart r))))))
          (values (json-text (y:decode text)) seen))
      (y:yaml-syntax-error (c)
        (values (list :unwound (princ-to-string c)) seen)))))

(defun demo-partial ()
  (para "Text the grammar rejects is a YAML-SYNTAX-ERROR: a YAML-PARSE-ERROR and a"
        "JSON-SYNTAX-ERROR, so a SERDES-SYNTAX-ERROR with the shared position readers."
        "EOF-P says the input ended there, as with a stream cut short:")
  (show (handler-case (y:decode "a: [1, 2")
          (y:yaml-syntax-error (c)
            (list (typep c 'json:json-syntax-error)
                  (typep c 'serdes:serdes-syntax-error)
                  (serdes:serdes-syntax-error-eof-p c)
                  (serdes:serdes-parse-error-position c))))
        '(t t t 8))
  (para "" ":partial t closes what is open at the cut, by YAML rules, and returns the"
        "error as a third value (NIL when the text was whole):")
  (show (closed "a: [1, 2") '("{\"a\":[1,2]}" y:yaml-syntax-error))
    (show (closed "{a: 1, b") '("{\"a\":1,\"b\":null}" y:yaml-syntax-error))
    (show (closed "[tru") '("[\"tru\"]" y:yaml-syntax-error))
    (show (closed "\"abc\\u00") '("\"abc\"" y:yaml-syntax-error))
    (show (closed "[1, 2]]") '("[1,2]" y:yaml-syntax-error))
    (show (closed "[1, 2]") '("[1,2]" null))
  (para "" "DECODE-ALL keeps the whole documents before the cut; the event parser"
        "takes :partial t too and reports the error after EOF:")
  (show (multiple-value-bind (docs raws incomplete)
            (y:decode-all (lines "--- 1" "--- {a: 1, b") :partial t)
          (declare (ignore raws))
          (list (map 'list #'json-text docs) (type-of incomplete)))
        '(("1" "{\"a\":1,\"b\":null}") y:yaml-syntax-error))
  (show (serdes:with-event-parser (p "[1, {c: 'd" :format :yaml :partial t)
          (list (loop for (e v) = (multiple-value-list (serdes:parse-next-event p))
                      while e collect (list e v))
                (type-of (serdes:event-parser-incomplete p))))
        '(((:begin-array nil) (:value 1) (:begin-object nil) (:object-key "c")
           (:value "d") (:end-object nil) (:end-array nil))
          y:yaml-syntax-error))
  (para "" "Strict DECODE offers the CLOSE-DOCUMENT restart. A handler outside DECODE"
        "takes it and gets the closed value. When nothing began (\"]\") there is no"
        "restart: the handler declines and the error unwinds as before:")
  (show (multiple-value-list (decode-closing "items: [a, b"))
        '("{\"items\":[\"a\",\"b\"]}" (y:yaml-syntax-error t t)))
  (show (multiple-value-list (decode-closing "]"))
        '((:unwound "YAML error: invalid node (line 1, column 0)")
          (y:yaml-syntax-error nil nil)))
  (para "" "What is not a syntax error is never closed: an unknown alias still fails.")
  (show-signal (y:decode "a: *nope" :partial t) y:yaml-parse-error))

;;; Running -------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '()))
    (format t "~&yaml-protocol ~a, serdes-protocol ~a, json-protocol ~a, json-backend-jzon ~a~%"
            (asdf:component-version (asdf:find-system "yaml-protocol"))
            (asdf:component-version (asdf:find-system "serdes-protocol"))
            (asdf:component-version (asdf:find-system "json-protocol"))
            (asdf:component-version (asdf:find-system "json-backend-jzon")))
    (section "1. The same events for :json and :yaml" (demo-same-events))
    (section "2. Pulling one event at a time" (demo-pull))
    (section "3. Anchors, merges, documents and tags" (demo-yaml-only))
    (section "4. Errors: one handler for both formats, the caller's restart" (demo-errors))
    (section "5. Reference events: :aliases :reference" (demo-references))
    (section "6. Partial documents: :partial t and CLOSE-DOCUMENT" (demo-partial))
    (banner "Summary")
    (format t "~d results checked: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
