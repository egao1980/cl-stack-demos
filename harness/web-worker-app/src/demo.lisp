(in-package #:harness-demos-web-worker-app)

(defvar *ok* t
  "NIL once any check fails.")

(defun check (got want label)
  "Print LABEL and GOT; note a failure when GOT is not EQUALP to WANT."
  (let ((ok (equalp got want)))
    (unless ok (setf *ok* nil))
    (format t "  ~:[FAIL~;ok  ~] ~a: ~s~%" ok label got)
    (unless ok (format t "       wanted: ~s~%" want))))

(defun obj (&rest plist)
  "A JSON object: an EQUAL hash table from PLIST."
  (let ((table (make-hash-table :test 'equal)))
    (loop for (key value) on plist by #'cddr
          do (setf (gethash key table) value))
    table))

;;; The page ---------------------------------------------------------------
;;; In a browser this is worker.js and the page behind it. Here the loopback
;;; bridge of js-bridge-protocol plays it, on any Lisp.

(defvar *title* "Shop"
  "The page's title.")

(defun make-page ()
  "A loopback bridge with the JavaScript functions the facade and the
application call."
  (let ((page (bridge:make-loopback-bridge)))
    ;; What the facade calls.
    (bridge:loopback-register page "timer.set"
                              (lambda (args emit) (declare (ignore args)) (funcall emit :null))
                              :async t)
    (bridge:loopback-register page "console.log"
                              (lambda (record)
                                (format t "    [console.~a] ~a: ~a ~a~%"
                                        (gethash "level" record)
                                        (gethash "logger" record)
                                        (gethash "msg" record)
                                        (json:encode (or (gethash "fields" record) (obj))))
                                :null))
    (bridge:loopback-register page "config.get"
                              (lambda (args)
                                (declare (ignore args))
                                (obj "greeting" "Bonjour"
                                     "api" (obj "url" "https://page.example/api")
                                     "tags" (vector "a" "b"))))
    ;; What the application calls.
    (bridge:loopback-register page "page.title"
                              (lambda (args) (declare (ignore args)) *title*))
    (bridge:loopback-register page "page.setTitle"
                              (lambda (title) (setf *title* title) :null))
    page))

(defun send (text)
  "The page posts TEXT to the worker; print both and return the decoded reply."
  (format t "    page -> ~a~%" text)
  (let ((reply (entry text)))
    (format t "    lisp -> ~a~%" reply)
    (json:decode reply)))

(defun config-file ()
  (asdf:system-relative-pathname "harness-demos-web-worker-app" "app.toml"))

;;; 1. Start ----------------------------------------------------------------

(defun show-start (page)
  (format t "1. Start: the facade fills the backends, the page configures~%")
  (let* ((ignored '())
         (cfg (handler-bind ((worker:page-value-ignored
                               (lambda (c)
                                 (push (worker:page-value-ignored-key c) ignored)
                                 (muffle-warning c))))
                (main (config-file)))))
    (check (list (eq page bridge:*js-bridge*)
                 (event:backend-name event:*event-backend*)
                 (type-of log-protocol:*log-backend*))
           (list t "web-worker" 'worker:console-log-backend)
           "bridge, event backend, log backend")
    (check (config:get-string cfg "greeting") "Bonjour" "greeting: the page wins over app.toml")
    (check (config:get-string cfg "api.url") "https://page.example/api" "api.url: the page adds a key")
    (check (config:get-integer cfg "api.timeout") 5 "api.timeout: app.toml's value stays")
    (check ignored '("tags") "an array is not carried: page-value-ignored")
    (check (handler-bind ((warning #'muffle-warning))
             (worker:page-environ :bridge page))
           '(("APP_API__URL" . "https://page.example/api") ("APP_GREETING" . "Bonjour"))
           "the page's values as an environment")
    (let ((settings (worker:storage-settings cfg)))
      (check (list (pathname-directory (getf settings :mount)) (getf settings :kind))
             '((:absolute "data") "opfs")
             "where storage is mounted (the default)"))))

;;; 2. The page calls Lisp --------------------------------------------------

(defun show-page-calls-lisp ()
  (format t "2. The page calls Lisp~%")
  (let ((reply (send "{\"kind\":\"call\",\"id\":1,\"op\":\"greet\",\"args\":{\"name\":\"Ada\"}}")))
    (check (list (gethash "id" reply) (gethash "ok" reply) (gethash "value" reply))
           '(1 t "Bonjour, Ada!")
           "id, ok, value"))
  (check (bridge:operation-names) '("greet" "order" "remind" "title") "the operations"))

;;; 3. Lisp calls JavaScript ------------------------------------------------

(defun show-lisp-calls-js (page)
  (format t "3. Lisp calls JavaScript, and logs to the console~%")
  (let ((reply (send "{\"kind\":\"call\",\"id\":2,\"op\":\"title\",\"args\":\"Shop (1)\"}")))
    (check (gethash "value" reply) "Shop" "the operation returned the old title")
    (check *title* "Shop (1)" "the page's title now"))
  (check (mapcar #'car (bridge:loopback-calls page))
         '("config.get" "config.get" "page.title" "page.setTitle" "console.log")
         "every call that reached the page so far"))

;;; 4. A timer is a later message -------------------------------------------

(defun show-timer (page)
  (format t "4. A timer is a later message~%")
  (let ((reply (send "{\"kind\":\"call\",\"id\":3,\"op\":\"remind\",\"args\":{\"text\":\"tea is ready\",\"seconds\":0.5}}")))
    (check (gethash "value" reply) "set" "answered at once"))
  (check *reminders* '() "nothing fired yet")
  (let ((pending (first (bridge:pending-calls))))
    (check (list (bridge:pending-call-function pending)) '("timer.set") "one call waits on the page")
    (let ((reply (send (format nil "{\"kind\":\"result\",\"id\":~d,\"ok\":true,\"value\":null}"
                               (bridge:pending-call-id pending)))))
      (check (gethash "ok" reply) t "the timer's message is answered")))
  (check *reminders* '("tea is ready") "the callback ran in that message")
  (check (bridge:pending-calls) '() "nothing waits now")
  (check (gethash "ms" (cdr (find "timer.set" (bridge:loopback-calls page)
                                  :key #'car :test #'equal)))
         500 "timer.set got milliseconds"))

;;; 5. Failures are conditions ----------------------------------------------

(defun show-failures ()
  (format t "5. Failures: an answer for the page, a condition with restarts for Lisp~%")
  (let* ((reply (send "{\"kind\":\"call\",\"id\":4,\"op\":\"order\",\"args\":{\"item\":\"tea\"}}"))
         (failure (gethash "error" reply)))
    (check (list (gethash "ok" reply) (gethash "name" failure) (gethash "message" failure))
           '(nil "SIMPLE-ERROR" "no stock for tea")
           "a failing operation"))
  (let ((failure (gethash "error" (send "{\"kind\":\"call\",\"id\":5,\"op\":\"refund\"}"))))
    (check (gethash "name" failure) "UNKNOWN-OPERATION" "an operation nobody defined"))
  (check (gethash "name" (gethash "error" (send "not json"))) "BAD-MESSAGE" "text that is no message")
  (check (block seen
           (handler-bind ((bridge:js-function-missing
                            (lambda (c)
                              (return-from seen
                                (list (bridge:js-call-error-function c)
                                      (and (find-restart 'use-value c) t)
                                      (and (find-restart 'bridge:retry c) t))))))
             (bridge:js-call "page.print" :null)))
         '("page.print" t t)
         "a JavaScript function the page lacks: function, use-value, retry")
  (check (handler-bind ((bridge:js-function-missing (lambda (c) (use-value "not printed" c))))
           (bridge:js-call "page.print" :null))
         "not printed"
         "use-value answers in its place")
  (check (let ((bridge:*js-bridge* nil))
           (handler-case (bridge:js-call "page.title" :null)
             (bridge:no-js-bridge () :no-js-bridge)))
         :no-js-bridge
         "no bridge at all"))

;;; 6. One thread -----------------------------------------------------------

(defun show-one-thread ()
  (format t "6. One thread: what would wait or need a thread signals~%")
  (let ((eb event:*event-backend*)
        (el event:*event-loop*)
        (ran '()))
    (event:defer eb el (lambda () (push :deferred ran)))
    (let ((timer (event:sleep* eb el 60 :callback (lambda () (push :timer ran)))))
      (check (block seen
               (handler-bind ((worker:event-would-block
                                (lambda (c)
                                  (return-from seen
                                    (list :event-would-block (and (find-restart 'continue c) t))))))
                 (event:run eb el)
                 :returned))
             '(:event-would-block t)
             "run with a timer outstanding, and its continue restart")
      (check ran '(:deferred) "what was ready ran first")
      (event:cancel eb timer)
      (check (bridge:pending-calls) '() "the timer is canceled on the page too"))
    (check (handler-case (event:register-io eb el 0 :read (lambda (&rest status)
                                                            (declare (ignore status))))
             (event:unsupported-operation () :unsupported-operation))
           :unsupported-operation
           "register-io: no descriptors")
    (check (handler-case (event:submit eb el (lambda () 42) :executor #'funcall)
             (event:unsupported-operation () :unsupported-operation))
           :unsupported-operation
           "submit: no thread to hop to")
    (let ((values '()))
      (handler-bind ((event:unsupported-operation (lambda (c) (continue c))))
        (event:submit eb el (lambda () 42) :callback (lambda (&rest got) (setf values got))))
      (event:run eb el)
      (check values '(42) "continue runs the thunk on the loop"))))

;;; 7. What may load --------------------------------------------------------

(asdf:defsystem "harness-demos-web-worker-shop"
  :depends-on ("cl-stack-web-worker" "process-backend-uiop")
  :components ())

(defun show-load-rules ()
  (format t "7. What may load in a worker: policy-protocol rules, checked at build time~%")
  (check (rules:check-closure "cl-stack-web-worker") '() "the facade's own closure: nothing refused")
  (check (list (rules:system-needs "process-backend-uiop")
               (rules:system-needs "json-protocol"))
         '((:processes) ())
         "needs of process-backend-uiop and json-protocol")
  (let ((decision (rules:check-system "process-backend-uiop")))
    (check (policy:decision-effect decision) :forbid "process-backend-uiop")
    (format t "    feedback: ~a~%" (policy:decision-feedback decision)))
  (check (policy:decision-effect (rules:check-system "process-backend-uiop" :provides '(:processes)))
         :permit
         "the same on a target that provides processes")
  (check (mapcar #'car (rules:check-closure "harness-demos-web-worker-shop"))
         '("process-backend-uiop")
         "an application that names it: refused systems")
  (check (block seen
           (handler-bind ((rules:system-not-loadable
                            (lambda (c)
                              (format t "    ~a~%" c)
                              (return-from seen
                                (list (rules:system-not-loadable-system c)
                                      (and (find-restart 'continue c) t))))))
             (rules:assert-loadable "harness-demos-web-worker-shop")))
         '("harness-demos-web-worker-shop" t)
         "assert-loadable signals system-not-loadable, with continue"))

(defun run-demos ()
  "Run every section; T when every check passed."
  (setf *ok* t
        *title* "Shop"
        *reminders* '())
  (let* ((page (make-page))
         (bridge:*js-bridge* page)
         (event:*event-backend* nil)
         (event:*event-loop* nil)
         (config:*config* nil)
         (log-protocol:*log-backend* nil)
         (log-protocol:*log-level* :info)
         (log-protocol:*log-async* nil))
    (format t "cl-stack-web-worker ~a, js-bridge-protocol ~a, ~a ~a~%"
            (asdf:component-version (asdf:find-system "cl-stack-web-worker"))
            (asdf:component-version (asdf:find-system "js-bridge-protocol"))
            (lisp-implementation-type) (lisp-implementation-version))
    (format t "The page is the loopback bridge; the application is src/app.lisp.~%")
    (show-start page)
    (show-page-calls-lisp)
    (show-lisp-calls-js page)
    (show-timer page)
    (show-failures)
    (show-one-thread)
    (show-load-rules))
  (format t "~:[SOME CHECKS FAILED~;All checks passed.~]~%" *ok*)
  *ok*)
