;;;; app.lisp -- page two: a to-do list as a ui-protocol program whose run end is
;;;; in the web worker.
;;;;
;;;; The program is plain ui-protocol (a model, UI-UPDATE, UI-VIEW). It runs on a
;;;; headless run behind a ui-wire endpoint. The page is the view end: it gets
;;;; the tree and its changes as wire messages and sends events back. The channel
;;;; is ui-wire's post channel: no socket, no thread.
;;;;
;;;; How a message crosses (the study's shim, vm/worker_main.c): JavaScript writes
;;;; the texts the page posted to /req, one per line, calls the toplevel and reads
;;;; /resp, the texts the run end posted meanwhile, one per line. A wire message
;;;; is one JSON document without a raw newline, as on ui-wire's stream channel.

(defpackage #:wasm-todo
  (:use #:cl)
  (:local-nicknames (#:ui #:ui-protocol) (#:headless #:stack-ui-headless)
                    (#:wire #:ui-wire))
  (:export #:serve-one #:start #:todo #:exchange))

(in-package #:wasm-todo)

;;; ---- The program ----

(defclass todo () ()
  (:documentation "A to-do list. Model: (:next id :draft string :items ((id title done) ...))."))

(defmethod ui:ui-init ((program todo))
  (values (list :next 3 :draft ""
                :items (list (list 1 "Load a Lisp image in a web worker" t)
                             (list 2 "Add an item of your own" nil)))
          nil))

(defun changed (model &rest changes)
  "A copy of MODEL with CHANGES, a plist."
  (let ((new (copy-list model)))
    (loop for (key value) on changes by #'cddr
          do (setf (getf new key) value))
    new))

(defun added (model title)
  (let ((title (string-trim " " (or title "")))
        (next (getf model :next)))
    (if (plusp (length title))
        (changed model :items (append (getf model :items) (list (list next title nil)))
                       :next (1+ next) :draft "")
        model)))

(defmethod ui:ui-update ((program todo) model message)
  (destructuring-bind (kind &optional first second) (if (consp message) message (list message))
    (values
     (case kind
       (:draft (changed model :draft first))
       ;; The button says :ADD, the Enter key of the field (:ADD text).
       (:add (added model (or first (getf model :draft))))
       (:done (changed model :items (mapcar (lambda (item)
                                              (if (eql (first item) first)
                                                  (list (first item) (second item) (and second t))
                                                  item))
                                            (getf model :items))))
       (:remove (changed model :items (remove first (getf model :items) :key #'first)))
       (:clear (changed model :items (remove-if #'third (getf model :items))))
       (t model))
     nil)))

(defmethod ui:ui-view ((program todo) model)
  (let* ((items (getf model :items))
         (done (count-if #'third items)))
    (ui:window
     (list (ui:heading "To do" :level 1 :key "title")
           (ui:stack (list (ui:text-input "new" :key "new" :label "New item"
                                                :placeholder "What is to do?"
                                                :value (getf model :draft)
                                                :on-change :draft :on-submit :add)
                           (ui:button "Add" :key "add" :on-click :add
                                            :enabled (plusp (length (getf model :draft)))))
                     :key "entry" :direction :horizontal)
           (ui:stack (mapcar (lambda (item)
                               (destructuring-bind (id title done) item
                                 (ui:stack (list (ui:checkbox "done" :key "done" :label title
                                                                     :checked done
                                                                     :on-change (list :done id))
                                                 (ui:button "Remove" :key "remove"
                                                                     :on-click (list :remove id)
                                                                     :a11y (list :label (format nil "Remove ~A" title))))
                                           :key id :direction :horizontal)))
                             items)
                     :key "items")
           (ui:progress :key "progress" :value done :max (max 1 (length items)) :label "Done")
           (ui:stack (list (ui:text (format nil "~D of ~D done" done (length items)) :key "summary")
                           (ui:button "Clear done" :key "clear" :on-click :clear
                                                   :enabled (plusp done)))
                     :key "foot" :direction :horizontal)
           (ui:text (format nil "Rendered from a tree computed by ~A ~A on ~A."
                            (lisp-implementation-type) (lisp-implementation-version)
                            (machine-type))
                    :key "where"))
     :key "main" :title "To do")))

;;; ---- The run end ----

(defvar *run* nil "The headless run of the program.")
(defvar *connection* nil "The wire connection of the page.")
(defvar *channel* nil "The post channel under *CONNECTION*.")
(defvar *posted* '() "What the run end sent since the last exchange, newest first.")

(defun start ()
  "Make the run, its endpoint and the connection the page talks to. No thread is started."
  (setf *run* (headless:make-headless-ui (make-instance 'todo))
        *posted* '()
        *channel* (wire:make-post-channel (lambda (text) (push text *posted*)))
        *connection* (wire:wire-accept (wire:make-wire-endpoint *run* :run-id "todo") *channel*))
  *run*)

(defun exchange (texts)
  "The page posted TEXTS, a list of wire messages. Deliver them, let the run end work
(pump, one step of the run, pump) and return what it posted, in order."
  (unless *run* (start))
  (dolist (text texts) (wire:post-channel-deliver *channel* text))
  (wire:wire-pump *connection*)
  (when (ui:ui-run-live-p *run*) (headless:ui-step *run*))
  (wire:wire-pump *connection*)
  (nreverse (shiftf *posted* '())))

;;; ---- The toplevel of the world ----

(defun read-lines (path)
  (with-open-file (in path :external-format :utf-8)
    (loop for line = (read-line in nil)
          while line
          when (plusp (length line)) collect line)))

(defun serve-one ()
  "Toplevel: the messages in /req, one per line, in; what the run end says into /resp.
An error of the Lisp side is answered as one line that is no wire message: the page shows it."
  (let ((answers (handler-case (exchange (read-lines "/req"))
                   (error (condition)
                     (list (format nil "lisp-error ~A: ~A" (type-of condition)
                                   (substitute #\Space #\Newline (princ-to-string condition))))))))
    (with-open-file (out "/resp" :direction :output :if-exists :supersede
                                 :external-format :utf-8)
      (dolist (text answers)
        (write-line text out)))))
