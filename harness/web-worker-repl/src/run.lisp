(in-package #:web-worker-repl)

;;; The run of the program, its wire to the page, and the evaluator beside it.

(defvar *run*)                          ; the headless run of the program
(defvar *channel*)                      ; the post channel to the page
(defvar *connection*)                   ; the page's connection on it
(defvar *evaluator*)
(defvar *turn-lock* (conc:make-lock :name "repl turn"))

;; In a saved world: the model of the program and the session of the evaluator when it was
;; saved. START goes on with them.
(defvar *saved-model* nil)
(defvar *saved-session* nil)

(defun turn ()
  "Take in what the page said, let the program work, send the page what changed."
  (conc:with-lock (*turn-lock*)
    (wire:wire-pump *connection*)
    (when (ui:ui-run-live-p *run*) (headless:ui-step *run*))
    (wire:wire-pump *connection*)))

;;; The evaluator's thread may be deep in a program that failed, so it only leaves the message;
;;; the event loop gives the program its turn.
(defun take-event (event)
  (ui:ui-send (list* :report event) *run*)
  ;; A page cannot ask a worker that computes: it is told what begins and when it is over.
  (case (first event)
    (:begin (tell-page "evaluating" (third event)))
    (:resumed (tell-page "resumed" t))
    ((:done :aborted :unfinished :stopped) (tell-page "idle" t)))
  (event:defer event:*event-backend* event:*event-loop* #'turn))

(defun tell-page (key value)
  (let ((object (make-hash-table :test 'equal)))
    (setf (gethash key object) value)
    (bridge:js-call "page.post" object)))

(bridge:define-operation "wire" (text)
  (wire:post-channel-deliver *channel* text)
  (turn)
  :null)

(defun image-of (object)
  "The :IMAGE of a model that OBJECT, from the page, describes, or NIL when it is none."
  (when (hash-table-p object)
    (flet ((text (key)
             (let ((value (gethash key object)))
               (and (stringp value) value))))
      (list :state (or (find (text "state")
                             '(:none :saved :started :kept :other-build :broken :in-use :unavailable)
                             :test #'string-equal)
                       :unavailable)
            :saved-at (text "savedAt")
            :bytes (let ((bytes (gethash "bytes" object)))
                     (and (integerp bytes) bytes))
            :problem (text "problem")))))

;; The page saved or forgot the image, or could not: then "refusal" says why.
(bridge:define-operation "image" (arguments)
  (let ((refusal (gethash "refusal" arguments)))
    (ui:ui-send (list :image (image-of (gethash "image" arguments))
                      (and (stringp refusal) refusal))
                *run*))
  (turn)
  :null)

(bridge:define-operation "earlier-world" (arguments)
  (let ((stopped (gethash "stopped" arguments)))
    (ui:ui-send (list :earlier-world (coerce (gethash "history" arguments) 'list)
                      (and (stringp stopped) stopped)
                      (image-of (gethash "image" arguments)))
                *run*))
  (turn)
  :null)

;;; What the worker's script calls: text in, text out.

(defun start (config-file)
  "CONFIG-FILE is the empty string: the application has none. The worker calls this once, in
a world of SAVE too."
  (declare (ignore config-file))
  (worker:ensure-backends)
  (worker:setup-logging)
  (setf *evaluator* (if *saved-session*
                        (start-evaluator #'take-event *saved-session*)
                        (start-evaluator #'take-event))
        *run* (headless:make-headless-ui
               (make-instance 'repl-program
                              :ask (lambda (&rest request) (apply #'ask *evaluator* request))
                              :keep (lambda (history)
                                      (tell-page "history" (coerce history 'vector)))
                              :image (lambda (request)
                                       (tell-page "image" (string-downcase request)))
                              :model *saved-model*))
        *channel* (wire:make-post-channel (lambda (text) (bridge:js-call "page.post" text)))
        *connection* (wire:wire-accept (wire:make-wire-endpoint *run* :run-id "repl") *channel*)
        *saved-model* nil
        *saved-session* nil)
  (format nil "~a ~a" (lisp-implementation-type) (lisp-implementation-version)))

(defun entry (text)
  (worker:serve-message text))

;;; A saved world has the heap and no thread, timer or call to JavaScript that goes on. So it
;;; is saved between two messages, without what waits for those: START makes that anew.

(defun call-without-run (function)
  "Call FUNCTION while the global values are those of a world that has not been started. Not
bindings: a world is saved with the global values."
  (let* ((variables '(bridge:*js-bridge* event:*event-backend* event:*event-loop*
                      *run* *channel* *connection* *evaluator*))
         (values (mapcar #'symbol-value variables)))
    (setf *saved-model* (ui:ui-model *run*)
          *saved-session* (evaluator-session *evaluator*))
    (unwind-protect
         (progn (dolist (variable variables)
                  (setf (symbol-value variable) nil))
           (funcall function))
      (mapc (lambda (variable value) (setf (symbol-value variable) value)) variables values)
      (setf *saved-model* nil
            *saved-session* nil))))

(defun save (path)
  "Write this world to the file PATH and return the empty string, or why it cannot be. The
worker calls this between two messages."
  (if (evaluator-idle-p *evaluator*)
      (handler-case
          (call-without-run
           (lambda ()
             #+miser (miser-exe:save-the-world path)
             #-miser (error "~a cannot save ~a." (lisp-implementation-type) path)
             ""))
        (error (condition) (princ-to-string condition)))
      "a form is being evaluated or waits in the debugger."))
