(in-package #:harness-demos-json)

;;; decode-all (json-protocol 0.18.0, json-protocol#88): every JSON text of a
;;; concatenated source, as the yaml-test-suite in.json files hold them.

(defparameter *documents*
  (format nil "{~%  \"name\": \"Mark McGwire\",~%  \"hr\": 65~%}~%{~%  \"name\": \"Sammy Sosa\",~%  \"hr\": 63~%}~%[~%  \"Chicago Cubs\",~%  \"St Louis Cardinals\"~%]~%\"a scalar\"~%null~%")
  "Five JSON texts, pretty-printed over several lines, one after another.")

(defparameter *broken*
  (format nil "{~%  \"a\": 1~%}~%{~%  \"b\" 2~%}~%")
  "Two texts; the second lacks its colon on line 5.")

(defun backends ()
  (list (cons "built-in" nil)
        (cons "Jzon" (json-backend-jzon:make-jzon-backend))
        (cons "Yason" (json-backend-yason:make-yason-backend))))

(defun summarize (value)
  "VALUE in a short printable form: a hash table as (:OBJECT (name . value) ...)."
  (typecase value
    (hash-table (cons :object
                      (sort (loop for k being the hash-keys of value using (hash-value v)
                                  collect (cons k (summarize v)))
                            #'string< :key #'car)))
    (string value)
    (vector (map 'list #'summarize value))
    (t value)))

(defun read-texts (source)
  "Every JSON text of SOURCE. Offers USE-VALUE so a caller can put another
result in place of a source that does not parse."
  (restart-case (json:decode-all source)
    (use-value (value)
      :report "Use another value for this source."
      value)))

(defun show-decode-all ()
  (format t "~&decode-all (json-protocol 0.18.0, #88):~%")
  (dolist (entry (backends))
    (let* ((json:*json-backend* (cdr entry))
           (*print-pretty* nil)
           (texts (with-input-from-string (in *documents*) (json:decode-all in))))
      (assert (= 5 (length texts)))
      (assert (equal "Sammy Sosa" (gethash "name" (aref texts 1))))
      (format t "  ~A: ~D texts from a stream: ~S~%" (car entry) (length texts)
              (summarize texts))))
  (let ((octets (json:encode-to-octets "x")))
    (format t "  octets ~S, no separator needed between {}[1]\"a\": ~S, blank source: ~S~%"
            (summarize (json:decode-all octets))
            (summarize (json:decode-all "{}[1]\"a\""))
            (json:decode-all (format nil "  ~%"))))
  (handler-case (json:decode-all "[[1]] [[[2]]]" :max-depth 2)
    (json:json-parse-limit-error (c)
      (format t "  limits apply per text: [[1]] passes, [[[2]]] is ~(~A~) ~S~%"
              (type-of c) (json:json-limit-error-limit c))))
  (handler-case (json:decode-all "1 2,3")
    (json:json-syntax-error (c)
      (format t "  a comma between texts is not a separator: column ~D~%"
              (serdes-protocol:serdes-parse-error-column c)))))

(defun show-decode-all-error ()
  (dolist (entry (backends))
    (let* ((json:*json-backend* (cdr entry))
           (seen nil)
           (result
             (handler-bind ((json:json-syntax-error
                              (lambda (c)
                                (setf seen (list (serdes-protocol:serdes-parse-error-line c)
                                                 (serdes-protocol:serdes-parse-error-column c)
                                                 (serdes-protocol:serdes-parse-error-position c)
                                                 (and (find-restart 'serdes-protocol:close-document c) t)))
                                (use-value #()))))
               (read-texts *broken*))))
      (assert (equalp result #()))
      (assert (eql 5 (first seen)))
      (format t "  ~A: json-syntax-error at line ~D, column ~D (position ~D in the whole file), close-document offered: ~A; USE-VALUE gave ~S~%"
              (car entry) (first seen) (second seen) (third seen) (fourth seen) result))))
