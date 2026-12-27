;;;; Two terminals on one run (ui-backend-tui 0.8.0). The first terminal is the
;;;; display of the run; the second is a view of it over ui-wire: a WebSocket on
;;;; loopback, and a pairing code that Bo is told and types. Both terminals run a
;;;; tui-protocol loop of their own. The demo and the recorder play the same script.

(in-package #:harness-demos-ui-tui)

(defclass trip () ()
  (:documentation "The model is a plist: the fields of a trip and how often it was saved."))

(defmethod ui:ui-init ((program trip))
  (list :place "" :who "" :code "" :saved 0))

(defmethod ui:ui-update ((program trip) model message)
  (let ((model (copy-list model)))
    (case message
      (:quit)
      (:save (incf (getf model :saved)))
      (t (setf (getf model (first message)) (second message))))
    (if (eq message :quit)
        (values model :quit)
        model)))

(defmethod ui:ui-subscriptions ((program trip) model)
  (list (ui:shortcut "Ctrl+q" :quit)))

(defun trip-window (model title)
  (flet ((field (name label &rest options)
           (apply #'ui:text-input (string-downcase name) :key (string-downcase name)
                  :label label :value (getf model name) :on-change (list name) options)))
    (ui:window (list (field :place "Place")
                     (field :who "Who")
                     (field :code "Safe code" :a11y '(:secret t))
                     (ui:button "Save" :key "save" :on-click :save)
                     (ui:text (format nil "~a, with ~a. Saved: ~d"
                                      (or (nonempty (getf model :place)) "Nowhere yet")
                                      (or (nonempty (getf model :who)) "nobody")
                                      (getf model :saved))
                              :key "summary"))
               :key "main" :title title)))

(defun nonempty (string)
  (and (plusp (length string)) string))

(defmethod ui:ui-view ((program trip) model)
  (trip-window model "A trip"))

;; a view of the class :TEXT has a tree of its own; here only the title differs
(defmethod ui:ui-view-classes ((program trip)) '(:text))

(defmethod ui:ui-view-as ((program trip) model (class (eql :text)))
  (trip-window model "A trip, on a terminal"))

(defstruct pair ada bo ada-run listener endpoint store view)

(defun terminal (program &rest options)
  (apply #'tt:make-headless-tui program
         :terminal-backend (make-instance 'terminal-backend-lisp:lisp-backend) options))

(defun both-show-p (pair text)
  (wait-until (lambda ()
                (and (tt:tui-wait-for (pair-ada pair) text :timeout 0.1)
                     (tt:tui-wait-for (pair-bo pair) text :timeout 0.1)))))

(defun start-pair (&key (cols 42) (rows 9))
  "Ada's terminal shows the run. Bo's dials the listener and says the pairing code."
  (let* ((host (uit:make-ui-tui-program
                (make-instance 'trip)
                :audience-rules (ui:ui-audience-rules :echo :per-view)))
         (ada (terminal host :cols cols :rows rows)))
    (wait-until (lambda () (uit:ui-tui-program-run host)))
    (let* ((run (uit:ui-tui-program-run host))
           (store (wire:make-credential-store))
           (endpoint (wire:make-wire-endpoint run :credentials store))
           (listener (ws:start-wire-listener (ws:make-wire-listener endpoint)))
           (code (wire:issue-pairing-code store "bo"))
           (view (wire:make-wire-view :class :text :reports t :pairing code))
           (bo (terminal (uitw:make-ui-tui-view view (ws:wire-dial (ws:wire-listener-url listener)))
                         :cols cols :rows rows)))
      (let ((pair (make-pair :ada ada :bo bo :ada-run run :listener listener :endpoint endpoint
                             :store store :view view)))
        (both-show-p pair "Nowhere yet")
        pair))))

(defun stop-pair (pair)
  (when (ui:ui-run-live-p (pair-ada-run pair))
    (ui:ui-stop (pair-ada-run pair)))
  (tt:tui-stop (pair-bo pair))
  (tt:tui-stop (pair-ada pair))
  (ws:stop-wire-listener (pair-listener pair)))

(defun play-pair (pair stage)
  "Play the script; call STAGE with a line that says what was done, after it."
  (let ((ada (pair-ada pair)) (bo (pair-bo pair)))
    (labels ((shown (text)
               (check (and (both-show-p pair text) t) t (format nil "both terminals show ~s" text)))
             (types (tui text shown label)
               (tt:tui-type tui text)
               (shown shown)
               (funcall stage label)))
      (funcall stage "One run, two terminals. Bo's came over a WebSocket, with a pairing code")
      (types ada "Lis" "Lis, with" "Ada types a place")
      (types ada "bon" "Lisbon, with" "Bo sees each letter")
      (tt:tui-press bo :tab)
      (types bo "Zoe" "with Zoe" "Bo is in another field: each terminal has its own focus")
      (types bo " 🍣" "Zoe 🍣" "An emoji takes two cells in both")
      (tt:tui-press ada :tab)
      (tt:tui-press ada :home)
      (types ada "Max, " "with Max, Zoe"
             "Ada writes in the same field, before Bo's caret. His caret stays at his place")
      (types bo " and Ann" "🍣 and Ann" "Bo goes on typing where he was")
      (tt:tui-press ada :tab)
      (tt:tui-type ada "4711")
      (check (and (wait-until (lambda () (find "Safe code: ••••" (tt:tui-screen ada) :test #'search)))
                  t)
             t "Ada's terminal shows marks")
      (funcall stage "Ada types a secret. Bo's terminal is not told, not even its length")
      (check (some (lambda (row) (or (search "4711" row) (search "•" row))) (tt:tui-screen bo))
             nil "nothing of the secret on Bo's terminal")
      (tt:tui-press bo :tab)
      (tt:tui-press bo :tab)
      (tt:tui-press bo :enter)
      (shown "Saved: 1")
      (funcall stage "Bo presses Save")
      (tt:tui-press bo :q :modifiers '(:ctrl))
      (check (and (wait-until (lambda () (not (tt:tui-running-p bo)))) t) t "Bo's loop has ended")
      (check (wire:wire-view-link (pair-view pair)) :detached "the link of Bo's view")
      (tt:tui-press ada :tab)
      (tt:tui-press ada :enter)
      (check (and (tt:tui-wait-for ada "Saved: 2") t) t "the run goes on")
      (funcall stage "Bo leaves with Ctrl+q. The run goes on, and Ada saves again"))))

(defun side-by-side (left right width)
  (loop for i below (max (length left) (length right))
        for row = (if (< i (length left)) (nth i left) "")
        collect (format nil "~a~a | ~a" row
                        (make-string (max 0 (- width (tui:text-width row))) :initial-element #\Space)
                        (if (< i (length right)) (nth i right) ""))))

(defun demo-two-terminals ()
  (with-quiet-log ()
    (let ((pair (start-pair)))
      (unwind-protect
           (progn
             (play-pair pair
                        (lambda (label)
                          (out "~%  ~a~%" label)
                          (dolist (row (side-by-side
                                        (cons "ADA" (trim-screen (tt:tui-screen (pair-ada pair))))
                                        (cons "BO" (trim-screen (tt:tui-screen (pair-bo pair))))
                                        42))
                            (out "    ~a~%" (string-right-trim " " row)))))
             (out "~%  A failure path: a view with a wrong pairing code.~%")
             (let ((view (wire:make-wire-view :class :text :reports t :pairing "AAAA-AAAA"))
                   (channel (ws:wire-dial (ws:wire-listener-url (pair-listener pair)))))
               (check (show "(run-ui-tui-view stranger) signals WIRE-REFUSED, reason"
                            (handler-case
                                (tt:tui-result (terminal (uitw:make-ui-tui-view view channel))
                                               :timeout 5)
                              (wire:wire-refused (c) (wire:wire-error-reason c))))
                      :pairing "the refusal")))
        (stop-pair pair)))))

(defun try ()
  "The trip on the terminal this image was started in, for a person. Ctrl+q ends it."
  (ui:run-ui (make-instance 'trip)
             :backend (uit:make-ui-tui-backend :terminal (tui-backend-tty:make-tty-backend))))
