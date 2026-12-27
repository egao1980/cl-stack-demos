;;;; Shared helpers: printing, SHOW (print the call, then its real result),
;;;; scenes and sections with their bookkeeping.

(in-package #:harness-demos-repl)

;;; Bookkeeping -----------------------------------------------------------------

(defvar *pace* 0 "Seconds to sleep between steps (RUN-DEMOS :PACE).")
(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* '() "Labels of results that differed from their expected value.")
(defvar *failures* '() "(SECTION SCENE TEXT) of scenes that stopped on an error.")
(defvar *skips* '() "(SECTION SCENE REASON) of sections and scenes that did not run.")
(defvar *section* nil "Number of the running section.")
(defvar *scene* nil "Title of the running scene.")
(defvar *workdir* nil "Directory of this run's fixture copies.")
(defvar *replacements* '() "(TEXT . SHORT) pairs applied to everything printed.")

(define-condition skipped (error)
  ((reason :initarg :reason :reader skipped-reason))
  (:report (lambda (c stream) (format stream "skipped: ~a" (skipped-reason c))))
  (:documentation "A section or scene cannot run here (a runtime is missing)."))

(defun skip (control &rest args)
  (error 'skipped :reason (apply #'format nil control args)))

;;; Printing --------------------------------------------------------------------

(defun replace-all (text old new)
  (with-output-to-string (s)
    (loop with start = 0
          for at = (search old text :start2 start)
          do (write-string text s :start start :end (or at (length text)))
          while at
          do (write-string new s)
             (setf start (+ at (length old))))))

(defun scrub (text)
  "TEXT with this run's directories, the temp directory and the home directory shortened."
  (loop for (old . new) in *replacements*
        do (setf text (replace-all text old new)))
  text)

(defun out (control &rest args)
  "FORMAT to standard output, with paths shortened and no blanks at line ends."
  (let ((text (scrub (apply #'format nil control args))))
    (loop with start = 0
          for end = (position #\Newline text :start start)
          do (write-string (string-right-trim " " (subseq text start (or end (length text)))))
          while end
          do (terpri)
             (setf start (1+ end))))
  (finish-output))

(defun pause (&optional (factor 1))
  (finish-output)
  (when (plusp *pace*) (sleep (* *pace* factor))))

(defun text-lines (text)
  (with-input-from-string (s text)
    (loop for line = (read-line s nil) while line collect line)))

(defun indent (text &key (prefix "    ") (max 14) (width 150))
  "Print TEXT with PREFIX before each line: at most MAX lines of at most WIDTH characters."
  (let ((lines (text-lines text)))
    (loop for line in lines
          repeat max
          do (out "~a~a~%" prefix
                  (if (> (length line) width)
                      (concatenate 'string (subseq line 0 width) " …")
                      line)))
    (when (> (length lines) max)
      (out "~a… (~d more line~:p)~%" prefix (- (length lines) max)))))

(defun banner (title)
  (out "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title "")
  (pause 1.5))

(defun note (control &rest args)
  "A line of commentary."
  (out "~&  ; ~?~%" control args))

(defun listing (title text)
  "Print source TEXT that a later step refers to by a variable."
  (out "~&  ~a~%" title)
  (indent text :prefix "    | " :max 40)
  (pause 1))

(defun form-text (form)
  (let ((*print-case* :downcase)
        (*print-pretty* t)
        (*print-right-margin* 110)
        (*print-miser-width* nil)
        (*package* (find-package '#:harness-demos-repl)))
    (prin1-to-string form)))

;;; Rendering results -----------------------------------------------------------

(defun result-line (control &rest args)
  (out "  → ~?~%" control args))

(defun location-text (location)
  (cond ((null location) "no location")
        ((source-location-error location)
         (format nil "no location: ~a" (source-location-error location)))
        ((source-location-file location)
         (format nil "~a~@[:~d~]~@[ @~d~]" (source-location-file location)
                 (source-location-line location)
                 (and (null (source-location-line location))
                      (source-location-position location))))
        ((source-location-line location)
         (format nil "line ~d" (source-location-line location)))
        (t "a location without file or line")))

(defgeneric item-text (item)
  (:documentation "One line for ITEM, an element of a list result.")
  (:method ((item t)) (format nil "~s" item))
  (:method ((item string)) item)
  (:method ((item frame-info))
    (format nil "~d  ~a~:[~;  (restartable)~]" (frame-info-index item)
            (frame-info-description item) (frame-info-restartable-p item)))
  (:method ((item frame-local))
    (format nil "~a = ~a" (frame-local-name item) (frame-local-value item)))
  (:method ((item restart-info))
    (format nil "~d ~a~@[  ~a~]" (restart-info-index item) (restart-info-name item)
            (restart-info-description item)))
  (:method ((item xref-entry))
    (format nil "~a  ~a" (xref-entry-name item) (location-text (xref-entry-location item))))
  (:method ((item thread-info))
    (format nil "~d  ~a~@[  ~a~]" (thread-info-index item) (thread-info-name item)
            (thread-info-status item)))
  (:method ((item compiler-note))
    (format nil "~(~a~): ~a~@[  (~a)~]" (compiler-note-severity item)
            (compiler-note-message item)
            (and (compiler-note-location item) (location-text (compiler-note-location item)))))
  (:method ((item repl-event))
    (format nil "~s ~a" (repl-event-kind item) (repl-event-data item))))

(defun first-line (text)
  (or (first (text-lines text)) ""))

(defgeneric render (value max)
  (:documentation "Print VALUE, the result of a step, in at most MAX lines per part."))

(defmethod render ((value t) max)
  (declare (ignore max))
  (if (symbolp value)
      (result-line "~(~s~)" value)
      (result-line "~s" value)))

(defmethod render ((value string) max)
  (if (and (not (find #\Newline value)) (< (length value) 100))
      (result-line "~s" value)
      (progn (result-line "text, ~d line~:p" (length (text-lines value)))
        (indent value :prefix "    | " :max max))))

(defmethod render ((value list) max)
  (cond ((null value) (result-line "nil"))
        ((and (every #'stringp value)
              (< (reduce #'+ value :key #'length) 70)
              (notany (lambda (s) (find #\Newline s)) value))
         (result-line "~s" value))
        (t (result-line "~d item~:p" (length value))
           (loop for item in value
                 repeat max
                 do (indent (item-text item) :prefix "    " :max 4))
           (when (> (length value) max)
             (out "    … (~d more)~%" (- (length value) max))))))

(defmethod render ((value eval-result) max)
  (cond ((eval-result-aborted-p value)
         (result-line "aborted: ~a" (first-line (or (eval-result-reason value) "no reason given"))))
        ((null (eval-result-values value))
         (result-line "no values"))
        ((some (lambda (v) (find #\Newline v)) (eval-result-values value))
         (result-line "~a" (first-line (first (eval-result-values value))))
         (indent (format nil "~{~a~^~%~}"
                         (rest (text-lines (format nil "~{~a~^~%~}" (eval-result-values value)))))
                 :prefix "    " :max max))
        (t (result-line "~{~a~^, ~}" (eval-result-values value))))
  (when (plusp (length (eval-result-output value)))
    (indent (eval-result-output value) :prefix "    | " :max max)))

(defmethod render ((value debugger-state) max)
  (result-line "stopped in the debugger, level ~d: ~a" (debugger-state-level value)
               (first-line (debugger-state-condition value)))
  (when (plusp (length (debugger-state-output value)))
    (out "    output before it:~%")
    (indent (debugger-state-output value) :prefix "      " :max max))
  (out "    restarts: ~{~a~^, ~}~%"
       (mapcar (lambda (r) (format nil "~d ~a" (restart-info-index r) (restart-info-name r)))
               (debugger-state-restarts value))))

(defmethod render ((value compile-result) max)
  (result-line "~:[failed~;ok~], ~d note~:p" (compile-result-success-p value)
               (length (compile-result-notes value)))
  (loop for item in (compile-result-notes value)
        repeat max
        do (indent (item-text item) :prefix "    " :max 3)))

(defmethod render ((value inspector-view) max)
  (result-line "inspector: ~a" (first-line (inspector-view-title value)))
  (indent (with-output-to-string (s)
            (dolist (part (inspector-view-parts value))
              (write-string (inspector-part-text part) s)
              (when (and (eq (inspector-part-kind part) :value) (inspector-part-index part))
                (format s " [~d]" (inspector-part-index part)))))
          :prefix "    " :max max))

(defmethod render ((value source-location) max)
  (declare (ignore max))
  (result-line "~a" (location-text value))
  (when (source-location-snippet value)
    (indent (source-location-snippet value) :prefix "    | " :max 3)))

(defmethod render ((value connection-info) max)
  (declare (ignore max))
  (result-line "~(~a~), ~a~@[ ~a~]~@[, pid ~a~]~@[, context ~a~]"
               (connection-info-language value) (connection-info-implementation value)
               (connection-info-version value) (connection-info-pid value)
               (let ((context (connection-info-context value)))
                 (and context (string/= (princ-to-string context) "") context))))

;;; Steps -----------------------------------------------------------------------

(defun print-call (form)
  (let ((lines (text-lines (form-text form))))
    (out "~&> ~a~%" (first lines))
    (dolist (line (rest lines)) (out "  ~a~%" line))))

(defun show-step (form thunk &key (max 12))
  "Print FORM as typed, run THUNK, print the result. Returns the result."
  (print-call form)
  (pause 0.5)
  (let ((value (funcall thunk)))
    (render value max)
    (pause 1)
    value))

(defmacro show (form &rest keys &key max)
  "Print FORM, evaluate it, print its result (at most MAX lines) and return it."
  (declare (ignore max))
  `(show-step ',form (lambda () ,form) ,@keys))

(defun show-refusal-step (form thunk type)
  (print-call form)
  (pause 0.5)
  (handler-case (funcall thunk)
    (error (c)
      (cond ((typep c type)
             (incf *checks*)
             (result-line "signals ~(~a~): ~a" (type-of c) (first-line (princ-to-string c))))
            (t (error c)))
      (pause 1)
      c)
    (:no-error (&rest values)
      (incf *checks*)
      (push (format nil "~a did not signal ~(~a~)" (first-line (form-text form)) type) *mismatches*)
      (out "  !! MISMATCH: no ~(~a~), it returned ~s~%" type (first values))
      nil)))

(defmacro show-refusal (form &optional (type 'repl-not-supported))
  "Print FORM and the condition of TYPE it signals. Any other outcome is a finding."
  `(show-refusal-step ',form (lambda () ,form) ',type))

(defun check (ok label)
  "Count one self-check; print it only when it fails. Returns OK."
  (incf *checks*)
  (unless ok
    (push (format nil "~@[~d. ~]~a" *section* label) *mismatches*)
    (out "  !! MISMATCH: ~a~%" label))
  ok)

(defun values-of (result)
  "The printed values of an EVAL-RESULT; NIL for a stop or an aborted result."
  (and (typep result 'eval-result)
       (not (eval-result-aborted-p result))
       (eval-result-values result)))

(defun stopped-p (result)
  (typep result 'debugger-state))

(defun settle (conn count-function)
  "Wait (at most 2 s) until COUNT-FUNCTION of CONN stops growing."
  (loop with last = -1
        repeat 20
        for n = (funcall count-function conn)
        until (and (= n last) (plusp n))
        do (setf last n)
           (sleep 0.1)))

(defun trace-events (conn)
  "The :TRACE entries of (repl-events conn :clear t), once they have arrived."
  (settle conn (lambda (c) (count :trace (repl-events c) :key #'repl-event-kind)))
  (loop for event in (repl-events conn :clear t)
        when (eq (repl-event-kind event) :trace)
          collect (princ-to-string (repl-event-data event))))

(defun later-output (conn)
  "(repl-output conn :clear t), once output written between evaluations has arrived."
  (settle conn (lambda (c) (length (repl-output c))))
  (repl-output conn :clear t))

;;; Scenes and sections ---------------------------------------------------------

(defvar *sections* '() "(NUMBER TITLE FUNCTION), in order.")
(defvar *section-results* '() "(NUMBER TITLE STATUS SECONDS), newest first.")
(defvar *scene-cleanup* nil "Function called after every scene: closes open debugger stops.")

(defun call-scene (title function)
  "Run a scene. A debugger stop it leaves open stays for the next scene; after
an error or a skip the open stops are closed."
  (out "~&~%-- ~a~%" title)
  (pause 1)
  (let ((*scene* title))
    (handler-case (funcall function)
      (skipped (c)
        (push (list *section* title (skipped-reason c)) *skips*)
        (out "  (skipped: ~a)~%" (skipped-reason c))
        (when *scene-cleanup* (funcall *scene-cleanup*)))
      (error (c)
        (push (list *section* title (format nil "~(~a~): ~a" (type-of c) (first-line (princ-to-string c))))
              *failures*)
        (out "~&  !! scene stopped on an error: ~a~%     (~(~s~))~%" c (type-of c))
        (when *scene-cleanup* (funcall *scene-cleanup*))))
    (finish-output)))

(defmacro scene (title &body body)
  "Run BODY under a small heading. An error ends this scene only and is counted."
  `(call-scene ,title (lambda () ,@body)))

(defun register-section (number title function)
  (setf *sections* (sort (cons (list number title function)
                               (remove number *sections* :key #'first))
                         #'< :key #'first))
  number)

(defmacro defsection (number title &body body)
  `(register-section ,number ,title (lambda () ,@body)))

(defun seconds-since (start)
  (/ (- (get-internal-real-time) start) (float internal-time-units-per-second)))

(defun run-section (number title function)
  (banner (format nil "~d. ~a" number title))
  (let* ((*section* number)
         (start (get-internal-real-time))
         (failures-before (length *failures*))
         (status
           (handler-case (progn (funcall function) :ran)
             (skipped (c)
               (push (list number nil (skipped-reason c)) *skips*)
               (out "  (section skipped: ~a)~%" (skipped-reason c))
               :skipped)
             (error (c)
               (push (list number nil (format nil "~(~a~): ~a" (type-of c) (first-line (princ-to-string c))))
                     *failures*)
               (out "~&!! section stopped on an error: ~a~%   (~(~s~))~%" c (type-of c))
               :failed))))
    (when (and (eq status :ran) (> (length *failures*) failures-before))
      (setf status :failed))
    (when *scene-cleanup* (funcall *scene-cleanup*))
    (push (list number title status (seconds-since start)) *section-results*)
    (finish-output)))

(defun print-table (header rows &key (stream-prefix "  "))
  "Print ROWS (lists of strings) under HEADER, columns padded; the first column is left-aligned,
the others centred."
  (let ((widths (loop for i from 0 below (length header)
                      collect (reduce #'max (cons header rows)
                                      :key (lambda (row) (length (or (nth i row) "")))))))
    (flet ((line (row)
             (out "~a~{~a~^  ~}~%" stream-prefix
                  (loop for cell in row
                        for width in widths
                        for first = t then nil
                        collect (if first
                                    (format nil "~va" width cell)
                                    (format nil "~v:@<~a~>" width cell))))))
      (line header)
      (line (mapcar (lambda (w) (make-string w :initial-element #\-)) widths))
      (dolist (row rows)
        (if (and (rest row) (every (lambda (cell) (string= cell "")) (rest row)))
            (out "~a~a~%" stream-prefix (first row))
            (line row))))))
