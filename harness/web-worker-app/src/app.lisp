(in-package #:web-worker-app)

;;; The application: what would be in the .wasm. It names the facade and the
;;; protocols, no backend and no Lisp implementation.

(defvar *reminders* '()
  "Texts of the reminders that have fired, newest first.")

;; The page calls this: ARGS is the decoded JSON.
(bridge:define-operation "greet" (args)
  (format nil "~a, ~a!"
          (config:get-string config:*config* "greeting")
          (gethash "name" args)))

;; Lisp calls JavaScript and waits for the answer.
(bridge:define-operation "title" (args)
  (let ((old (bridge:js-call "page.title" :null)))
    (bridge:js-call "page.setTitle" args)
    (log-protocol:log-record :info "shop" "title changed" (list :from old :to args))
    old))

;; A timer: the callback runs in a later message.
(bridge:define-operation "remind" (args)
  (let ((text (gethash "text" args)))
    (event:sleep* event:*event-backend* event:*event-loop* (gethash "seconds" args)
                  :callback (lambda ()
                              (push text *reminders*)
                              (log-protocol:log-record :warn "shop" text '())))
    "set"))

;; An operation that fails: the page gets the condition's name and report.
(bridge:define-operation "order" (args)
  (error "no stock for ~a" (gethash "item" args)))

;; An operation may wait: it runs in a thread, and other messages are handled meanwhile.
;; This one waits for a function of JavaScript that answers later.
(defun ask-page (function payload)
  "Start the asynchronous JavaScript FUNCTION and wait for its result."
  (let ((arrived (threads:make-semaphore))
        (value nil)
        (failure nil))
    (bridge:js-call-async function payload
                          (lambda (result)
                            (setf value result)
                            (threads:signal-semaphore arrived))
                          :error-callback (lambda (condition)
                                            (setf failure condition)
                                            (threads:signal-semaphore arrived)))
    (threads:wait-on-semaphore arrived)
    (if failure (error failure) value)))

(bridge:define-operation "price" (args)
  (format nil "~a costs ~a" args (ask-page "shop.price" args)))

;; A long computation that gives way, and that others need not wait for.
(bridge:define-operation "stocktake" (args)
  (let ((end (+ (get-internal-real-time) (* args internal-time-units-per-second))))
    (loop while (< (get-internal-real-time) end)
          do (threads:thread-yield)))
  "all counted")
(setf (worker:operation-order "stocktake") :independent)

(defun main (config-file &key page-log)
  "Once, when the world starts. With PAGE-LOG the log goes to the page too."
  (worker:start-app config-file :page-log page-log))

(defun start (config-file)
  "MAIN for JavaScript, which calls functions of one string that return a string. Return how
octets cross the bridge: native when the worker's script called jsBridge.attach."
  (main config-file :page-log t)
  (if (bridge:bridge-octets-p bridge:*js-bridge*) "native" "base64"))

(defun entry (text)
  "What JavaScript calls for each message of the page: text in, text out."
  (worker:serve-message text))
