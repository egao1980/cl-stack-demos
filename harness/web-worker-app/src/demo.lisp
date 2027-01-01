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

(defvar *late-answers* '()
  "The texts that answer.post got, newest first.")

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
    (bridge:loopback-register page "answer.post"
                              (lambda (text) (push text *late-answers*) :null))
    (bridge:loopback-register page "shop.price" ; the demo sends the result by hand
                              (lambda (args emit) (declare (ignore args emit)) :null)
                              :async t)
    ;; What the application calls.
    (bridge:loopback-register page "page.title"
                              (lambda (args) (declare (ignore args)) *title*))
    (bridge:loopback-register page "page.setTitle"
                              (lambda (title) (setf *title* title) :null))
    page))

(defun send (text)
  "The page posts TEXT to the worker; print both and return the decoded answer, NIL when it
comes later."
  (format t "    page -> ~a~%" text)
  (let ((reply (entry text)))
    (cond ((string= reply "")
           (format t "    lisp -> (later)~%")
           nil)
          (t
           (format t "    lisp -> ~a~%" reply)
           (json:decode reply)))))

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
  (check (bridge:operation-names) '("greet" "order" "price" "remind" "stocktake" "title") "the operations"))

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

(defun call-text (id op args)
  (json:encode (obj "kind" "call" "id" id "op" op "args" args)))

(defun send-price (ok &rest fields)
  "The page's function shop.price answers the call that waits for it."
  (let ((waiting (find "shop.price" (bridge:pending-calls)
                       :key #'bridge:pending-call-function :test #'string=)))
    (send (json:encode (apply #'obj "kind" "result" "id" (bridge:pending-call-id waiting)
                              "ok" ok fields)))))

(defun take-late-answers (count)
  "Wait for COUNT late answers, print them and return them decoded, in the order of arrival."
  (loop repeat 1000
        until (>= (length *late-answers*) count)
        do (threads:thread-sleep 1/100))
  (loop for text in (reverse (shiftf *late-answers* '()))
        do (format t "    lisp => ~a~%" text)
        collect (json:decode text)))

(defun field-of (name answers)
  (mapcar (lambda (answer) (gethash name answer)) answers))

(defun show-waiting ()
  (format t "6. An operation that waits is answered later~%")
  (check (send (call-text 10 "price" "tea")) nil "price waits for the page's function")
  (check (send (call-text 11 "greet" (obj "name" "Ada"))) nil "greet was called after it and waits its turn")
  (send-price t "value" "3.50")
  (let ((answers (take-late-answers 2)))
    (check (field-of "id" answers) '(10 11) "both answers, in the order of the calls")
    (check (field-of "value" answers) '("tea costs 3.50" "Bonjour, Ada!") "and their values"))
  (check (send (call-text 12 "stocktake" 1)) nil "stocktake computes, and is :independent")
  (let ((reply (send (call-text 13 "greet" (obj "name" "Bo")))))
    (check (and reply (gethash "value" reply)) "Bonjour, Bo!" "greet passes it"))
  (check (field-of "id" (take-late-answers 1)) '(12) "stocktake is answered when it is done")
  (send (call-text 14 "price" "saffron"))
  (send-price nil "error" (obj "name" "RangeError" "message" "no price for saffron"))
  (let ((answer (first (take-late-answers 1))))
    (check (list (gethash "ok" answer) (gethash "name" (gethash "error" answer)))
           '(nil "JS-CALL-ERROR")
           "a failure can be late too: the condition of JavaScript's error")))

(defun show-event-loop ()
  (format t "7. The event loop outside an operation, on the host's own stack~%")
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
    (let ((values '()))
      (event:submit eb el (lambda () 42) :callback (lambda (&rest got) (setf values got)))
      (event:run eb el)
      (check values '(42) "submit: the thunk ran in a thread, its callback on the loop"))))

;;; 7. What may load --------------------------------------------------------

(asdf:defsystem "harness-demos-web-worker-shop"
  :depends-on ("cl-stack-web-worker" "process-backend-uiop")
  :components ())

(defun show-load-rules ()
  (format t "8. What may load in a worker: policy-protocol rules, checked at build time~%")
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
  (let ((page (make-page)))
    ;; Operations run in threads, which see global values only.
    (setf *ok* t
          *title* "Shop"
          *reminders* '()
          *late-answers* '()
          bridge:*js-bridge* page
          event:*event-backend* nil
          event:*event-loop* nil
          config:*config* nil
          log-protocol:*log-backend* nil
          log-protocol:*log-level* :info
          log-protocol:*log-async* nil)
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
    (show-waiting)
    (show-event-loop)
    (show-load-rules))
  (format t "~:[SOME CHECKS FAILED~;All checks passed.~]~%" *ok*)
  *ok*)
