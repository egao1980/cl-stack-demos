;;;; harness-demos-a2a-wire: the A2A wire types of a2a-protocol 0.8.0
;;;; (a2a-protocol#24). No network: messages go to JSON text and back.

(in-package #:harness-demos-a2a-wire)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun wire (message)
  "MESSAGE as JSON text."
  (a2a:encode-json (a2a:encode-message message)))

(defun unwire (text)
  "JSON TEXT as an A2A message."
  (a2a:decode-message (a2a:decode-json text)))

(defun part-kinds (message)
  (mapcar (lambda (p) (class-name (class-of p))) (a2a:a2a-message-parts message)))

;;; Sections --------------------------------------------------------------------

(defun section-three-classes ()
  (let* ((message (a2a:make-a2a-message
                   :message-id "msg-1" :context-id "ctx-1"
                   :parts (list (a2a:make-text-part "Summarise the attached report.")
                                (a2a:make-file-part :url "https://example.org/report.pdf"
                                                    :filename "report.pdf"
                                                    :media-type "application/pdf")
                                (a2a:make-data-part (a2a:json-object "pages" 12 "draft" t)))))
         (text (wire message))
         (back (unwire text)))
    (out "constructors (same keywords as 0.7.0) give: ~(~{~a~^, ~}~)~%" (part-kinds message))
    (out "on the wire:~%  ~a~%" text)
    (out "decoded again: ~(~{~a~^, ~}~)~%" (part-kinds back))
    (check (part-kinds back) '(a2a:a2a-text-part a2a:a2a-file-part a2a:a2a-data-part)
           "part classes survive the round trip")
    (check (every (lambda (p) (typep p 'a2a:a2a-part)) (a2a:a2a-message-parts back)) t
           "all three are a2a-part")
    (check (wire back) text "the wire is the same after a round trip")
    (out "message-text: ~s; a2a-part-text of the file part: ~s~%"
         (a2a:message-text back) (a2a:a2a-part-text (second (a2a:a2a-message-parts back))))
    (check (a2a:a2a-part-text (second (a2a:a2a-message-parts back))) nil
           "readers answer NIL on another part kind")))

(defun section-falsy-data ()
  (dolist (case '(("false" nil) ("null" :null) ("0" 0) ("\"\"" "")))
    (destructuring-bind (json lisp) case
      (let* ((text (format nil "{\"messageId\":\"m\",\"role\":\"ROLE_USER\",\"parts\":[{\"data\":~a}]}" json))
             (part (first (a2a:a2a-message-parts (unwire text))))
             (again (wire (unwire text))))
        (out "data ~6a -> ~(~a~) holding ~s -> ~a~%" json (class-name (class-of part))
             (a2a:a2a-part-data part) again)
        (check (typep part 'a2a:a2a-data-part) t (format nil "~a is a data part" json))
        (check (a2a:a2a-part-data part) lisp (format nil "~a value" json))
        (check (search (format nil "\"data\":~a" json) again) t
               (format nil "~a written back" json)
               :test (lambda (a e) (declare (ignore e)) (and a t)))))))

(defun section-legacy-names ()
  (let* ((text "{\"message_id\":\"old-1\",\"context_id\":\"c\",\"task_id\":\"t\",\"role\":\"user\",\"parts\":[{\"kind\":\"text\",\"text\":\"hi\",\"mimeType\":\"text/plain\"}]}")
         (m (unwire text))
         (p (first (a2a:a2a-message-parts m))))
    (out "pre-1.0 input:~%  ~a~%" text)
    (out "read as id ~s, context ~s, task ~s, role ~s, part ~(~a~) ~s (~a)~%"
         (a2a:a2a-message-id m) (a2a:a2a-message-context-id m) (a2a:a2a-message-task-id m)
         (a2a:a2a-message-role m) (class-name (class-of p)) (a2a:a2a-part-text p)
         (a2a:a2a-part-media-type p))
    (out "written as A2A 1.0:~%  ~a~%" (wire m))
    (check (list (a2a:a2a-message-id m) (a2a:a2a-message-context-id m)
                 (a2a:a2a-message-task-id m) (a2a:a2a-message-role m)
                 (a2a:a2a-part-media-type p))
           '("old-1" "c" "t" :user "text/plain") "legacy names decode")))

(stack-schema:defschema signed-text-part (a2a:a2a-text-part)
  ;; The parts are schema classes, so a subclass is a DEFSCHEMA too.
  ;; The signer slot stays off the wire (:wire nil); ENCODE-PART puts it in metadata.
  (signer string :wire nil :initarg :signer :reader part-signer))

(defmethod a2a:encode-part ((part signed-text-part))
  (let ((obj (call-next-method)))
    (setf (gethash "metadata" obj) (a2a:json-object "signer" (part-signer part)))
    obj))

(defun section-generic-encode ()
  (let* ((part (make-instance 'signed-text-part :text "Approved." :signer "alice"))
         (m (a2a:make-a2a-message :message-id "m-sig" :parts (list part)))
         (text (wire m))
         (back (first (a2a:a2a-message-parts (unwire text)))))
    (out "a method on encode-part for a subclass:~%  ~a~%" text)
    (out "read back as ~(~a~) with metadata signer ~s~%" (class-name (class-of back))
         (gethash "signer" (a2a:a2a-part-metadata back)))
    (check (gethash "signer" (a2a:a2a-part-metadata back)) "alice" "signer on the wire")))

(defun section-one-kind ()
  (let ((bad "{\"messageId\":\"m\",\"role\":\"ROLE_USER\",\"parts\":[{\"text\":\"hi\",\"data\":1}]}")
        (empty "{\"messageId\":\"m\",\"role\":\"ROLE_USER\",\"parts\":[{\"mediaType\":\"text/plain\"}]}"))
    (dolist (text (list bad empty))
      (handler-case (progn (unwire text) (check :decoded :a2a-error "rejected"))
        (a2a:a2a-error (c)
          (out "~a~%  -> ~(~a~) code ~a: ~a~%" text (type-of c) (a2a:a2a-error-code c)
               (a2a:a2a-error-message c))
          (check (a2a:a2a-error-code c) -32602 "invalid params"))))
    ;; Recovery: the caller supplies a part in place of the bad one.
    (let ((parts (handler-bind ((a2a:a2a-error
                                  (lambda (c)
                                    (out "handler-bind sees ~(~a~) ~a, invokes use-value~%"
                                         (type-of c) (a2a:a2a-error-code c))
                                    (use-value (a2a:make-text-part "(unreadable part dropped)") c))))
                   (mapcar (lambda (obj) (a2a:with-a2a-restarts (a2a:decode-part obj)))
                           (list (a2a:json-object "text" "first")
                                 (a2a:json-object "text" "x" "url" "https://example.org")
                                 (a2a:json-object "data" nil))))))
      (out "parts after recovery: ~s~%"
           (mapcar (lambda (p) (if (typep p 'a2a:a2a-data-part) (list :data (a2a:a2a-part-data p))
                                   (a2a:a2a-part-text p)))
                   parts))
      (check (mapcar #'type-of parts)
             '(a2a:a2a-text-part a2a:a2a-text-part a2a:a2a-data-part) "use-value part in place"))
    ;; Over JSON-RPC dispatch the same check answers -32602.
    (let ((agent (a2a:make-a2a-agent :handler (lambda (m) (declare (ignore m)) "ok"))))
      (handler-case
          (progn (a2a:dispatch-a2a-method agent "SendMessage"
                                          (a2a:json-object "message" (a2a:decode-json bad)))
                 (check :answered :error "dispatch rejects"))
        (error (c)
          (out "SendMessage with that part: ~(~a~) ~a~%" (type-of c) c)
          (check (typep c 'error) t "dispatch signals"))))))

;;; Entry -------------------------------------------------------------------------

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (out "a2a-protocol ~a (~a ~a)~%" (version-of "a2a-protocol")
       (lisp-implementation-type) (lisp-implementation-version))
  (section "1. Three part classes, one wire"
    (section-three-classes))
  (section "2. A data part holding false, null, 0 or \"\" round-trips"
    (section-falsy-data))
  (section "3. Pre-1.0 field names still decode"
    (section-legacy-names))
  (section "4. encode-part is a generic function"
    (section-generic-encode))
  (section "5. One kind per part: -32602, and use-value to recover"
    (section-one-kind))
  (banner "Summary")
  (out "~a checks, ~a mismatches~@[, sections stopped: ~{~a~^; ~}~]~%"
       *checks* *mismatches* (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
