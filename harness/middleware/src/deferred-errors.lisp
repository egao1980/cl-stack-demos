;;;; Section 10: errors in deferred responses (middleware-protocol 0.4.0, M2).
;;;;
;;;; ERROR-HANDLER now maps a condition signalled while a deferred response is
;;;; produced, through MAP-RESPONSE-ERRORS: a Clack streaming body that fails
;;;; before its head (middleware-backend-clack 0.2.0), a rejected blackbird
;;;; promise (middleware-backend-blackbird 0.2.0). The Clack part runs on the
;;;; loopback server of the other sections, the promise part in process with a
;;;; worker thread. Uses the helpers of demo.lisp (SECTION, CHECK, MOUNT, OUT).

(in-package #:harness-demos-middleware)

(define-condition body-error (error)
  ((what :initarg :what :reader body-error-what))
  (:report (lambda (c stream) (format stream "body failed: ~a" (body-error-what c)))))

;;; A mixin with a FINISH-RESPONSE hook that counts its calls.
(defvar *finish-calls* 0)

(defclass audit-hook (mw:handler) ())

(defmethod mw:finish-response ((handler audit-hook) request response)
  (declare (ignore request))
  (incf *finish-calls*)
  (call-next-method))

(defun finish-calls-during (thunk)
  "→ (values finish-calls thunk-values-list)."
  (let ((before *finish-calls*))
    (let ((vals (multiple-value-list (funcall thunk))))
      (values (- *finish-calls* before) vals))))

(defun set-global-print-pretty (value)
  "Set the global *PRINT-PRETTY*, whatever this thread binds. → the old value.
A new thread has no binding of its own, so its SETF reaches the global one."
  (concurrency-protocol:join-thread
   (concurrency-protocol:make-thread (lambda () (shiftf *print-pretty* value))
                                     :name "set-global")))

(defmacro with-plain-server-printing (&body body)
  "BODY with the global *PRINT-PRETTY* NIL, so the server threads print their
stderr lines flat (the main thread binds it already)."
  `(let ((old (set-global-print-pretty nil)))
     (unwind-protect (progn ,@body)
       (set-global-print-pretty old))))

;;; Clack apps answering with a streaming response.

(defun thread-kind ()
  "The current thread, without the port number Hunchentoot puts in its name."
  (let ((name (bt:thread-name (bt:current-thread))))
    (if (search "hunchentoot-worker" name) "a Hunchentoot worker thread" name)))

(defun shorten (text &optional (max 60))
  (if (and (stringp text) (> (length text) max))
      (format nil "~a…" (subseq text 0 max))
      text))

(defun failing-stream-app (what)
  "A Clack app whose streaming body fails before it calls the responder."
  (lambda (env)
    (declare (ignore env))
    (lambda (responder)
      (declare (ignore responder))
      (error 'body-error :what what))))

(defun late-failing-stream-app ()
  "Sends the head and one chunk, then fails."
  (lambda (env)
    (declare (ignore env))
    (lambda (responder)
      (let ((writer (funcall responder (list 200 (list :content-type "text/plain")))))
        (funcall writer "partial ")
        (error 'body-error :what "after the head")))))

(defun restartable-stream-app ()
  "Fails before the head inside a USE-VALUE restart of its own."
  (lambda (env)
    (declare (ignore env))
    (lambda (responder)
      (let* ((rows (restart-case (error 'body-error :what "cursor lost")
                     (use-value (v) :report "Use these rows instead." v)))
             (writer (funcall responder (list 200 (list :content-type "text/plain")))))
        (funcall writer (format nil "rows: ~{~a~^, ~}" rows) :close t)))))

(defun ok-stream-app ()
  (lambda (env)
    (declare (ignore env))
    (lambda (responder)
      (let ((writer (funcall responder (list 200 (list :content-type "text/plain")))))
        (funcall writer "streamed ok" :close t)))))

(defun immediate-failing-app ()
  (lambda (env)
    (declare (ignore env))
    (error 'body-error :what "immediately")))

(defun fetch (path)
  "GET PATH on the loopback server. → (values status headers-alist body) or, when
the client signals, (values NIL NIL NIL condition)."
  (handler-case
      (let* ((r (http:request :get (format nil "http://127.0.0.1:~d~a" *port* path)
                              :timeout 10 :max-redirects 0))
             (body (hp:response-body r)))
        (values (hp:response-status r)
                (all-headers-of r)
                (if (stringp body) body (map 'string #'code-char body))))
    (error (c) (values nil nil nil c))))

(defun header-of (name headers)
  (cdr (assoc name headers :test #'string=)))

(defun demo-clack-errors ()
  (out "a) Clack streaming responses over HTTP. Each stack is~%")
  (out "     (make-handler '(response-headers-handler error-handler audit-hook clack-handler) …)~%")
  (out "   RESPONSE-HEADERS-HANDLER (outermost) adds X-Content-Type-Options: nosniff;~%")
  (out "   AUDIT-HOOK counts FINISH-RESPONSE calls. The error function answers 500.~%")
  (let ((seen '()))
    (flet ((stack (app &rest initargs)
             (apply #'mw:make-handler
                    '(mwh:response-headers-handler mw:error-handler audit-hook mwc:clack-handler)
                    :app app
                    :response-headers '(:x-content-type-options "nosniff")
                    (append initargs
                            (list :error-function
                                  (lambda (request c)
                                    (push (list (getf (mwc:clack-request-env request) :path-info)
                                                (type-of c) (princ-to-string c)
                                                (thread-kind))
                                          seen)
                                    (list 500 (list :content-type "text/plain")
                                          (list (format nil "mapped: ~a" c)))))))))
      (mount "ok-stream" (stack (ok-stream-app)))
      (mount "immediate" (stack (immediate-failing-app)))
      (mount "early" (stack (failing-stream-app "before the head")))
      (mount "late" (stack (late-failing-stream-app)))
      (mount "other-type" (stack (failing-stream-app "before the head") :error-type 'type-error))
      (mount "head-only" (stack (failing-stream-app "before the head")
                                :error-function (lambda (request c)
                                                  (declare (ignore request))
                                                  (push (type-of c) seen)
                                                  (list 503 (list :retry-after "1")))))
      (mount "restart" (stack (restartable-stream-app)
                              :error-function (lambda (request c)
                                                (declare (ignore request))
                                                (push (restart-names c) seen)
                                                (invoke-restart 'use-value '("cached-1" "cached-2")))))
      (flet ((show (path label &key stderr)
               (setf seen '())
               (out "~%  GET ~a  (~a)~%" path label)
               (when stderr (out "    server stderr: ") (finish-output))
               (multiple-value-bind (finishes vals)
                   (finish-calls-during (lambda () (fetch path)))
                 (when stderr (finish-output *error-output*) (terpri) (finish-output))
                 (destructuring-bind (status headers body &optional client-error) vals
                   (if status
                       (out "    client: ~d, body ~s, X-Content-Type-Options ~a~@[, Retry-After ~a~]~%"
                            status (shorten body)
                            (or (header-of "x-content-type-options" headers) "(none)")
                            (header-of "retry-after" headers))
                       (out "    client: the request failed: ~a~%      (~s)~%"
                            client-error (type-of client-error)))
                   (out "    error function calls ~d~:[~;: ~:*~{~s~^; ~}~], finish-response calls ~d~%"
                        (length seen) (reverse seen) finishes)
                   (values status body headers finishes)))))
        (multiple-value-bind (status body headers finishes)
            (show "/ok-stream/hello" "baseline: the body does not fail")
          (declare (ignore headers))
          (check (list status body finishes) '(200 "streamed ok" 1) "ok stream"))

        (multiple-value-bind (status body headers finishes)
            (show "/immediate/hello" "the app signals inside HANDLE: mapped before 0.4.0 too")
          (check (list status body (header-of "x-content-type-options" headers) finishes)
                 '(500 "mapped: body failed: immediately" "nosniff" 0) "immediate error"))

        (multiple-value-bind (status body headers finishes)
            (show "/early/hello" "the streaming body fails before its head: mapped since 0.4.0")
          (check (list status body (header-of "x-content-type-options" headers) finishes)
                 '(500 "mapped: body failed: before the head" "nosniff" 0) "early stream error")
          (check (second (first seen)) 'body-error "error function got the body's condition"))
        (out "    As for the immediate error: FINISH-RESPONSE does not run for the replacement,~%")
        (out "    and the outer RESPONSE-HEADERS-HANDLER still sees it (nosniff).~%")

        (multiple-value-bind (status body headers)
            (show "/head-only/hello" "the error function returns a head (status headers), no body")
          (out "    The adapter sends (503 (:retry-after \"1\") ()). Since http-server-backend-~%")
          (out "    hunchentoot 0.1.1 the empty body goes out as is (Content-Length: ~a), not~%"
               (or (header-of "content-length" headers) "(none)"))
          (out "    Hunchentoot's own error page (http-server-protocol#16, fixed).~%")
          (check (list status (header-of "retry-after" headers) body
                       (header-of "content-length" headers))
                 '(503 "1" "" "0") "head-only replacement: empty body"))

        (multiple-value-bind (status body)
            (show "/restart/hello" "the body's own USE-VALUE restart, invoked by the error function")
          (check (list status body) '(200 "rows: cached-1, cached-2") "restart before unwinding"))
        (out "    The error function runs before unwinding, inside the body: it sees the~%")
        (out "    body's USE-VALUE restart, invokes it, and the body goes on with the rows.~%")

        (out "~%  The next two are not mapped: the condition goes on to the server.~%")
        (out "  Clack's Hunchentoot handler prints it on stderr, shown inline.~%")
        (with-plain-server-printing
          (multiple-value-bind (status body)
              (show "/other-type/hello" ":error-type type-error does not match a body-error"
                    :stderr t)
            (check (list status (and body (search "mapped" body) t)) '(500 nil)
                   "other type: not mapped"))

          (multiple-value-bind (status body headers finishes)
              (show "/late/hello" "the body fails after the head and one chunk" :stderr t)
            (declare (ignore body))
            (when status
              (out "    response transfer-encoding: ~a~%"
                   (or (header-of "transfer-encoding" headers) "(none)")))
            (out "    The head (200) was on the wire: the error function is not called (as~%")
            (out "    specified). Since http-server-backend-hunchentoot 0.1.1 the server aborts~%")
            (out "    the connection: no last chunk, so the client sees a broken response, not a~%")
            (out "    clean 200 (http-server-protocol#16, fixed in PR #17).~%")
            (check (list (length seen) finishes status) '(0 1 nil)
                   "late error: not mapped, the client sees a broken response")))))))

;;; Promises.

(defun pending-promise ()
  "→ (values promise resolve reject)."
  (let (resolve reject)
    (let ((promise (bb:with-promise (res rej :resolve-fn resolve-fn :reject-fn reject-fn)
                     (setf resolve resolve-fn reject reject-fn))))
      (values promise resolve reject))))

(defun settle (promise)
  "→ (values state value): :PENDING NIL, :RESOLVED value, or :REJECTED condition."
  (let ((state :pending) (value nil))
    (bb:catcher (bb:attach promise (lambda (&rest values)
                                     (setf state :resolved value (first values))))
                (condition (c) (setf state :rejected value c)))
    (values state value)))

(defun reject-in-thread (reject condition)
  "Reject from a worker thread named \"worker\"; wait for it."
  (bt:join-thread (bt:make-thread (lambda () (funcall reject condition)) :name "worker")))

(defun demo-promise-errors ()
  (out "~%b) Blackbird promises, in process. Each handler is~%")
  (out "     (make-handler '(error-handler audit-hook function-handler) :function (constantly promise) …)~%")
  (out "   and the promise is settled later from a worker thread.~%")
  (let ((calls '()))
    (flet ((promise-handler (promise &rest initargs)
             (apply #'mw:make-handler '(mw:error-handler audit-hook mw:function-handler)
                    :function (constantly promise) initargs))
           (record (request c)
             (push (list request (type-of c) (bt:thread-name (bt:current-thread))
                         (remove-duplicates (mapcar #'restart-name (compute-restarts c))
                                            :from-end t))
                   calls)))
      ;; resolved: the baseline
      (multiple-value-bind (promise resolve) (pending-promise)
        (let* ((h (promise-handler promise :error-function (lambda (r c) (record r c) :mapped)))
               (before *finish-calls*)
               (response (mw:handle h :req-ok)))
          (bt:join-thread (bt:make-thread (lambda () (funcall resolve '(200 () ("ok")))) :name "worker"))
          (multiple-value-bind (state value) (settle response)
            (out "~%  resolved with (200 () (\"ok\"))   → ~s ~s, finish-response calls ~d~%"
                 state value (- *finish-calls* before))
            (check (list state value (- *finish-calls* before)) '(:resolved (200 () ("ok")) 1)
                   "promise baseline"))))

      ;; rejected, mapped
      (setf calls '())
      (multiple-value-bind (promise resolve reject) (pending-promise)
        (declare (ignore resolve))
        (let* ((condition (make-condition 'body-error :what "upstream timed out"))
               (h (promise-handler promise
                                   :error-function (lambda (r c)
                                                     (record r c)
                                                     (list 502 '(:content-type "text/plain")
                                                           (list (princ-to-string c))))))
               (before *finish-calls*)
               (response (mw:handle h :req-1)))
          (out "~%  rejected, error function answers 502~%")
          (out "    HANDLE returned ~a, state ~s~%" (type-of response) (settle response))
          (check (settle response) :pending "pending before the rejection")
          (reject-in-thread reject condition)
          (multiple-value-bind (state value) (settle response)
            (out "    after the worker rejected it: ~s ~s~%" state value)
            (out "    error function got: request ~s, ~s, in thread ~s, restarts ~s~%"
                 (first (first calls)) (second (first calls)) (third (first calls))
                 (fourth (first calls)))
            (out "    finish-response calls ~d~%" (- *finish-calls* before))
            (check (list state value) '(:resolved (502 (:content-type "text/plain")
                                                   ("body failed: upstream timed out")))
                   "rejected → replacement")
            (check (list (first (first calls)) (third (first calls))) '(:req-1 "worker")
                   "request and thread")
            (check (- *finish-calls* before) 0 "no finish-response for a mapped rejection"))))

      ;; decline
      (setf calls '())
      (multiple-value-bind (promise resolve reject) (pending-promise)
        (declare (ignore resolve))
        (let* ((condition (make-condition 'body-error :what "not mine"))
               (h (promise-handler promise
                                   :error-function (lambda (r c)
                                                     (record r c)
                                                     (mw:decline c))))
               (response (mw:handle h :req-2)))
          (reject-in-thread reject condition)
          (multiple-value-bind (state value) (settle response)
            (out "~%  rejected, error function calls (decline c)~%")
            (out "    → ~s ~a; the same condition object: ~:[no~;yes~]; error function calls ~d~%"
                 state value (eq value condition) (length calls))
            (check (list state (eq value condition) (length calls)) '(:rejected t 1) "decline"))))

      ;; :error-type does not match
      (setf calls '())
      (multiple-value-bind (promise resolve reject) (pending-promise)
        (declare (ignore resolve))
        (let* ((condition (make-condition 'body-error :what "wrong type"))
               (h (promise-handler promise :error-type 'type-error
                                           :error-function (lambda (r c) (record r c) :mapped)))
               (response (mw:handle h :req-3)))
          (reject-in-thread reject condition)
          (multiple-value-bind (state value) (settle response)
            (out "~%  rejected with a body-error, :error-type type-error~%")
            (out "    → ~s ~a; the same condition object: ~:[no~;yes~]; error function calls ~d~%"
                 state value (eq value condition) (length calls))
            (check (list state (eq value condition) (length calls)) '(:rejected t 0)
                   "error-type filter"))))

      ;; a promise of a Clack streaming response: the streaming error path too
      (multiple-value-bind (promise resolve) (pending-promise)
        (let* ((h (promise-handler promise
                                   :error-function (lambda (r c)
                                                     (declare (ignore r))
                                                     (list 500 '() (list (princ-to-string c))))))
               (response (mw:handle h :req-4))
               (head nil))
          (funcall resolve (lambda (responder)
                             (declare (ignore responder))
                             (error 'body-error :what "streamed, before the head")))
          (multiple-value-bind (state stream) (settle response)
            (funcall stream (lambda (h) (setf head h) nil))
            (out "~%  resolved with a Clack streaming body that fails before its head~%")
            (out "    → ~s a ~a; the server's responder gets ~s~%" state (type-of stream) head)
            (check head '(500 () ("body failed: streamed, before the head"))
                   "promise of a failing stream")))))))

(defun demo-deferred-errors ()
  (section "10. Errors in deferred responses (middleware-protocol 0.4.0, MAP-RESPONSE-ERRORS)"
    (out "ERROR-HANDLER maps errors signalled inside HANDLE. Since 0.4.0 it also maps an~%")
    (out "error raised while a deferred response is produced, through MAP-RESPONSE-ERRORS:~%")
    (out "middleware-backend-clack ~a (a streaming body, until its head is sent) and~%"
         (version-of "middleware-backend-clack"))
    (out "middleware-backend-blackbird ~a (a rejected promise).~%~%"
         (version-of "middleware-backend-blackbird"))
    (let ((*package* (find-package '#:harness-demos-middleware)))
      (demo-clack-errors)
      (demo-promise-errors))
    (out "~%c) Dispatch cost: the published middleware-protocol/bench (also~%")
    (out "   `cl-repo test middleware-protocol/bench`). ns per HANDLE call through N mixins.~%")
    (finish-output)
    (bench:run)))
