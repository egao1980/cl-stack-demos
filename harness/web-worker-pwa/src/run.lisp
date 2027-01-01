(in-package #:web-worker-board)

;;; The run of the program and its wire to the page. There is no thread: every message from
;;; JavaScript is one turn of the run.

(defvar *run* nil "The headless run of the program.")
(defvar *channel* nil "The post channel to the page.")
(defvar *connection* nil "The page's connection on *CHANNEL*.")

(defun turn ()
  "Take in what the page said, let the program work, send the page what changed."
  (wire:wire-pump *connection*)
  (when (ui:ui-run-live-p *run*) (headless:ui-step *run*))
  (wire:wire-pump *connection*))

(defun tell (message)
  "Give the program a MESSAGE that came from elsewhere than the page."
  (ui:ui-send message *run*)
  (turn))

(bridge:define-operation "wire" (text)
  (wire:post-channel-deliver *channel* text)
  (turn)
  :null)

;;; What the worker's script calls: text in, text out.

(defvar *storage-problem* nil
  "Why nothing is kept: the report of the STORAGE-ERROR at the start, or NIL.")

(defun start (config-file)
  "Return how octets cross the bridge: native when the worker's script called jsBridge.attach."
  (handler-bind ((storage:storage-error
                   (lambda (condition)
                     (setf *storage-problem* (princ-to-string condition))
                     (continue condition)))) ; with files in memory only
    (worker:start-app config-file :storage t))
  (setf *run* (headless:make-headless-ui (make-instance 'board))
        *channel* (wire:make-post-channel (lambda (text) (bridge:js-call "page.wire" text)))
        *connection* (wire:wire-accept (wire:make-wire-endpoint *run* :run-id "board") *channel*))
  (if (bridge:bridge-octets-p bridge:*js-bridge*) "native" "base64"))

(defun entry (text)
  (worker:serve-message text))
