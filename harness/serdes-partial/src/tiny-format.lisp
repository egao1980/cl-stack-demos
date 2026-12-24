(in-package #:harness-demos-serdes-partial)

;;;; :tiny, a bracket-list format written the way a serdes backend author
;;;; would add #47 / #48 support. Grammar:
;;;;   value := integer | "[" [value ("," value)*] "]" | "&" name value | "*" name
;;;; "&a" anchors the value after it, "*a" refers to it. Lists decode to vectors.
;;;; json-protocol#93 and yaml-protocol#63 / #64 carry the same rules for the
;;;; real formats.

(defparameter *default-max-depth* 16)

(defun text-of (source)
  (if (stringp source) source (map 'string #'code-char source)))

(defun line-and-column (text position)
  (let ((line 1) (start 0))
    (loop for i below (min position (length text))
          when (char= (char text i) #\Newline)
            do (incf line) (setf start (1+ i)))
    (values line (- position start))))

(defun scan (text &key (aliases :replay) (max-depth *default-max-depth*))
  "Events of TEXT as (EVENT VALUE) lists. Returns the events, the
SERDES-SYNTAX-ERROR that stopped the scan (or NIL), how many lists were open
at the cut, and whether a value began before it. Limits and alias errors are
signalled at once: they are not syntax errors."
  (let ((pos 0) (len (length text)) (events '()) (depth 0) (began nil)
        (anchors (make-hash-table :test 'equal)) (open-anchors '()))
    (labels ((skip-ws ()
               (loop while (and (< pos len) (member (char text pos) '(#\Space #\Newline)))
                     do (incf pos)))
             (peek () (skip-ws) (and (< pos len) (char text pos)))
             (emit (event &optional value)
               (setf began t)
               (push (list event value) events))
             (fail (expected)
               (multiple-value-bind (line column) (line-and-column text pos)
                 (error 'serdes:serdes-syntax-error
                        :message (format nil "expected ~a, found ~:[~s~;end of input~*~]"
                                         expected (>= pos len) (and (< pos len) (string (char text pos))))
                        :position pos :line line :column column :eof-p (>= pos len))))
             (name ()
               (let ((start pos))
                 (loop while (and (< pos len) (alpha-char-p (char text pos))) do (incf pos))
                 (if (= start pos) (fail "a name") (subseq text start pos))))
             (value ()
               (let ((c (peek)))
                 (cond ((null c) (fail "a value"))
                       ((digit-char-p c)
                        (let ((start pos))
                          (loop while (and (< pos len) (digit-char-p (char text pos))) do (incf pos))
                          (emit :value (parse-integer text :start start :end pos))))
                       ((char= c #\[)
                        (when (>= depth max-depth)
                          (error 'serdes:serdes-decode-error
                                 :message (format nil "lists nested deeper than ~d" max-depth)))
                        (incf pos)
                        (emit :begin-array)
                        (incf depth)
                        (unless (eql (peek) #\])
                          (loop (value)
                                (case (peek)
                                  (#\, (incf pos))
                                  (#\] (return))
                                  (t (fail "\",\" or \"]\"")))))
                        (incf pos)
                        (decf depth)
                        (emit :end-array))
                       ((char= c #\&)
                        (incf pos)
                        (let ((n (name)))
                          (if (eq aliases :reference)
                              (progn (emit :anchor n) (value))
                              (let ((mark events))
                                (push n open-anchors)
                                (value)
                                (pop open-anchors)
                                (setf (gethash n anchors) (ldiff events mark))))))
                       ((char= c #\*)
                        (incf pos)
                        (let ((n (name)))
                          (cond ((eq aliases :reference) (emit :reference n))
                                ((member n open-anchors :test #'string=)
                                 (error 'serdes:serdes-decode-error
                                        :message (format nil "*~a refers to the list that holds it: ask for :aliases :reference" n)))
                                (t (multiple-value-bind (copy found) (gethash n anchors)
                                     (unless found
                                       (error 'serdes:serdes-decode-error
                                              :message (format nil "no anchor &~a before *~a" n n)))
                                     (setf events (append copy events)))))))
                       (t (fail "a value"))))))
      (handler-case
          (progn (value)
                 (when (peek) (fail "end of input"))
                 (values (reverse events) nil 0 t))
        (serdes:serdes-syntax-error (c)
          (values (reverse events) c depth began))))))

(defun closing-events (depth)
  (make-list depth :initial-element (list :end-array nil)))

(defun build (events)
  "The value EVENTS describe. Anchored lists are bound before they are filled,
so a reference inside one gives a circular vector."
  (let ((stack '()) (root nil) (table (make-hash-table :test 'equal)) (pending nil))
    (flet ((put (v)
             (if stack (vector-push-extend v (first stack)) (setf root v)))
           (bind (v)
             (when pending (setf (gethash pending table) v pending nil))))
      (loop for (event value) in events
            do (ecase event
                 (:anchor (setf pending value))
                 (:value (bind value) (put value))
                 (:reference
                  (multiple-value-bind (object found) (gethash value table)
                    (unless found
                      (error 'serdes:serdes-decode-error
                             :message (format nil "no anchor &~a before *~a" value value)))
                    (put object)))
                 (:begin-array
                  (let ((v (make-array 0 :adjustable t :fill-pointer 0)))
                    (bind v) (put v) (push v stack)))
                 (:end-array (pop stack))))
      root)))

(defclass tiny-backend (serdes:serdes-backend) ())

(defmethod serdes:backend-decode ((backend tiny-backend) source &key)
  (multiple-value-bind (events error depth began) (scan (text-of source) :aliases :reference)
    (cond ((null error) (build events))
          ;; Nothing to return: the error stands, with no restart.
          ((not began) (error error))
          (t (restart-case (error error)
               (serdes:close-document ()
                 :report "Close the open lists and return what was read."
                 (build (append events (closing-events depth)))))))))

(defclass tiny-parser (serdes:serdes-event-parser)
  ((events :initarg :events :accessor parser-events)
   (stop :initarg :stop :reader parser-stop)
   (partial :initarg :partial :reader parser-partial)
   (incomplete :initform nil :accessor parser-incomplete)))

(defmethod serdes:backend-make-event-parser ((backend tiny-backend) source
                                             &key max-depth max-string-length
                                               (aliases :replay) partial)
  (declare (ignore max-string-length))
  (multiple-value-bind (events error depth began)
      (scan (text-of source) :aliases aliases :max-depth (or max-depth *default-max-depth*))
    (let ((close (and error partial began)))
      (make-instance 'tiny-parser :backend backend :source source
                                  :events (if close (append events (closing-events depth)) events)
                                  :stop error :partial close))))

(defmethod serdes:parse-next-event ((parser tiny-parser))
  (let ((next (pop (parser-events parser))))
    (cond (next (values-list next))
          ((null (parser-stop parser)) (values nil nil))
          ((parser-partial parser)
           (setf (parser-incomplete parser) (parser-stop parser))
           (values nil nil))
          ;; Strict: the events before the cut came out; now the error.
          (t (error (parser-stop parser))))))

(defmethod serdes:event-parser-incomplete ((parser tiny-parser))
  (parser-incomplete parser))

(serdes:register-format :tiny (make-instance 'tiny-backend))
