(in-package #:web-worker-repl)

;;; The run of the program, its wire to the page, and the evaluator beside it.

(defvar *run*)                          ; the headless run of the program
(defvar *channel*)                      ; the post channel to the page
(defvar *connection*)                   ; the page's connection on it
(defvar *evaluator*)
(defvar *turn-lock* (conc:make-lock :name "repl turn"))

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

(bridge:define-operation "earlier-world" (arguments)
  (let ((stopped (gethash "stopped" arguments)))
    (ui:ui-send (list :earlier-world (coerce (gethash "history" arguments) 'list)
                      (and (stringp stopped) stopped))
                *run*))
  (turn)
  :null)

;;; What the worker's script calls: text in, text out.

(defun start (config-file)
  "CONFIG-FILE is the empty string: the application has none."
  (declare (ignore config-file))
  (worker:ensure-backends)
  (worker:setup-logging)
  (setf *evaluator* (start-evaluator #'take-event)
        *run* (headless:make-headless-ui
               (make-instance 'repl-program
                              :ask (lambda (&rest request) (apply #'ask *evaluator* request))
                              :keep (lambda (history)
                                      (tell-page "history" (coerce history 'vector)))))
        *channel* (wire:make-post-channel (lambda (text) (bridge:js-call "page.post" text)))
        *connection* (wire:wire-accept (wire:make-wire-endpoint *run* :run-id "repl") *channel*))
  (format nil "~a ~a" (lisp-implementation-type) (lisp-implementation-version)))

(defun entry (text)
  (worker:serve-message text))
