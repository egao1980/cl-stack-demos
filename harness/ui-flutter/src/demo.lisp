;;;; ui-wire 0.2.0, system ui-wire/ws: the UI wire over a WebSocket, which is what
;;;; the Flutter shells (egao1980/ui-flutter) dial. RUN-DEMOS puts ui-wire's own view
;;;; in the shell's place: one process, real sockets on 127.0.0.1, no display.
;;;; SERVE-GALLERY is the run end for a real shell.
;;;;
;;;; Every value printed comes from the run, the view or the server; CHECK compares it
;;;; with what the brief (cl-stack docs/capabilities/ui.md, "ui-wire/ws contract")
;;;; says. Ports are free ones and printed as PORT. Only exports are used.

(in-package #:harness-demos-ui-flutter)

;;; Bookkeeping ---------------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (format t "~?~%" control args)
  (finish-output))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  MISMATCH ~A:~%    got      ~S~%    expected ~S" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends the section and is counted."
  `(progn
     (out "~%== ~A ==" ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "  SECTION STOPPED: ~A: ~A" (type-of c) c)))))

(defun show (form-text value)
  "Print a call and its value. Returns VALUE."
  (let ((*print-pretty* nil))
    (out "~A~%  => ~S" form-text value))
  value)

(defun show-tree (tree)
  "Print TREE, ((class key props children) ...), one node per line."
  (labels ((walk (node depth)
             (destructuring-bind (type key props children) node
               (flet ((prop (name) (cdr (assoc name props))))
                 (out "    ~V@T~(~A~) ~S~@[ ~S~]~:[ disabled~;~]" (* 2 depth)
                      (symbol-name type) key
                      (or (prop :string) (prop :label) (prop :title) (prop :value))
                      (prop :enabled)))
               (dolist (child children) (walk child (1+ depth))))))
    (dolist (root tree) (walk root 0))))

(defun system-version (name)
  (asdf:component-version (asdf:find-system name)))

(defun shape (listener text)
  "TEXT with the port of LISTENER, another one in every run, written PORT."
  (let* ((port (format nil ":~D" (wws:wire-listener-port listener)))
         (at (search port text)))
    (if at
        (concatenate 'string (subseq text 0 at) ":PORT" (subseq text (+ at (length port))))
        text)))

;;; A gallery program behind an endpoint ---------------------------------------

(defmacro with-counter ((run endpoint) &body body)
  "The gallery's counter on a headless run behind an endpoint, stopped at the end."
  `(let* ((,run (headless:make-headless-ui (gallery:gallery-program :counter)))
          (,endpoint (wire:make-wire-endpoint ,run :run-id "counter-1")))
     (unwind-protect (progn ,@body)
       (ui:ui-stop ,run))))

(defun run-until (what run views predicate &key (timeout 20))
  "Step RUN and pump VIEWS until PREDICATE is true. The listener's reader threads hand
what arrives to the run; the run belongs to this thread."
  (loop with deadline = (+ (get-internal-real-time)
                           (* timeout internal-time-units-per-second))
        do (headless:ui-step run)
           (mapc #'wire:wire-view-pump views)
           (when (funcall predicate) (return t))
           (when (> (get-internal-real-time) deadline)
             (error "Not within ~D seconds: ~A" timeout what))
           (sleep 0.005)))

(defun count-text (view)
  "What VIEW shows as the count, or NIL before it has a tree."
  (let* ((window (first (wire:wire-view-tree view)))
         (node (find "count" (fourth window) :key #'second :test #'equal)))
    (cdr (assoc :string (third node)))))

(defun shows (text &rest views)
  "A predicate: every one of VIEWS is connected and shows TEXT."
  (lambda ()
    (every (lambda (view)
             (and (eq (wire:wire-view-link view) :connected)
                  (equal (count-text view) text)))
           views)))

(defun dial-in (view listener)
  "VIEW says hello on a new socket to LISTENER."
  (wire:wire-view-connect view (wws:wire-dial (wws:wire-listener-url listener))))

;;; 1. A view dials a run ------------------------------------------------------

(defun demo-dial ()
  (with-counter (run endpoint)
    (wws:with-wire-listener (listener endpoint)
      (out "The gallery's counter runs headless behind a listener on a free port.")
      (check (show "(wire-listener-url listener)"
                   (shape listener (wws:wire-listener-url listener)))
             "ws://127.0.0.1:PORT/ws" "the URL")
      (check (plusp (wws:wire-listener-port listener)) t "a real port")
      (let* ((view (wire:make-wire-view :principal "Ada"))
             (channel (wws:wire-dial (wws:wire-listener-url listener))))
        (check (show "(ws-protocol:connection-protocol (ws-channel-connection channel))"
                     (ws-protocol:connection-protocol (wws:ws-channel-connection channel)))
               wws:+wire-subprotocol+ "the subprotocol")
        (wire:wire-view-connect view channel)
        (run-until "the view attaches" run (list view) (shows "Count: 0" view))
        (out "~%(wire-view-connect view channel), and the view built this:")
        (show-tree (wire:wire-view-tree view))
        (check (wire:wire-view-tree view) (headless:ui-snapshot run) "the tree at attach")
        (out "~%A click on +, over the socket and back:")
        (check (show "(wire-view-fire view '(\"main\" \"inc\") :click)"
                     (wire:wire-view-fire view '("main" "inc") :click))
               '(:id 1 :status :sent) "the click is sent")
        (run-until "the count" run (list view) (shows "Count: 1" view))
        (check (show "(wire-view-results view)" (wire:wire-view-results view))
               '((:id 1 :status :applied)) "the click is applied")
        (show-tree (wire:wire-view-tree view))
        (check (show "(ui-model run)" (ui:ui-model run)) 1 "the model")
        (check (wire:wire-view-tree view) (headless:ui-snapshot run) "the tree at the end")))))

;;; 2. Two views ---------------------------------------------------------------

(defun demo-two-views ()
  (with-counter (run endpoint)
    (wws:with-wire-listener (listener endpoint)
      (let* ((ada (wire:make-wire-view :id "ada" :principal "Ada"))
             (grace (wire:make-wire-view :id "grace" :principal "Grace"))
             (views (list ada grace)))
        (dial-in ada listener)
        (dial-in grace listener)
        (run-until "both attach" run views (shows "Count: 0" ada grace))
        (check (show "(length (wire-endpoint-connections endpoint))"
                     (length (wire:wire-endpoint-connections endpoint)))
               2 "two connections")
        (out "~%Ada clicks +, and both see it:")
        (wire:wire-view-fire ada '("main" "inc") :click)
        (run-until "Ada's click" run views (shows "Count: 1" ada grace))
        (check (show "(list (count-text ada) (count-text grace))"
                     (mapcar #'count-text views))
               '("Count: 1" "Count: 1") "both after Ada")
        (out "~%Grace clicks +:")
        (wire:wire-view-fire grace '("main" "inc") :click)
        (run-until "Grace's click" run views (shows "Count: 2" ada grace))
        (check (show "(list (count-text ada) (count-text grace))"
                     (mapcar #'count-text views))
               '("Count: 2" "Count: 2") "both after Grace")
        (check (show "(list (wire-view-results ada) (wire-view-results grace))"
                     (mapcar #'wire:wire-view-results views))
               '(((:id 1 :status :applied)) ((:id 1 :status :applied)))
               "each has its own result")))))

;;; 3. Away and back -----------------------------------------------------------

(defun demo-away-and-back ()
  (with-counter (run endpoint)
    (let ((view (wire:make-wire-view :id "ada" :principal "Ada")))
      (flet ((links ()
               (list (wire:wire-view-link view) (ui:ui-view-link run "ada"))))
        (wws:with-wire-listener (listener endpoint)
          (dial-in view listener)
          (run-until "the view attaches" run (list view) (shows "Count: 0" view))
          (check (show "(list (wire-view-link view) (ui-view-link run \"ada\"))" (links))
                 '(:connected :connected) "connected")
          (out "~%(stop-wire-listener listener)")
          (wws:stop-wire-listener listener)
          (run-until "the view is away" run (list view)
                     (lambda () (equal (links) '(:away :away))))
          (check (show "(list (wire-view-link view) (ui-view-link run \"ada\"))" (links))
                 '(:away :away) "away"))
        (out "~%The user clicks + with no link; the view keeps the click and its tree:")
        (check (show "(wire-view-fire view '(\"main\" \"inc\") :click)"
                     (wire:wire-view-fire view '("main" "inc") :click))
               '(:id 1 :status :queued) "the click is queued")
        (check (show "(list (count-text view) (ui-model run))"
                     (list (count-text view) (ui:ui-model run)))
               '("Count: 0" 0) "nothing has moved")
        (out "~%A new listener for the same endpoint, a new dial:")
        (wws:with-wire-listener (listener endpoint)
          (dial-in view listener)
          (run-until "the view is back" run (list view) (shows "Count: 1" view))
          (check (show "(list (wire-view-link view) (ui-view-link run \"ada\"))" (links))
                 '(:connected :connected) "back")
          (check (show "(wire-view-results view)" (wire:wire-view-results view))
                 '((:id 1 :status :applied)) "the queued click")
          (check (show "(list (count-text view) (ui-model run))"
                       (list (count-text view) (ui:ui-model run)))
                 '("Count: 1" 1) "the count"))))))

;;; 4. Who may dial ------------------------------------------------------------

(defun try-dial (listener &optional origin)
  "Dial LISTENER as a page of ORIGIN does. -> :ADMITTED, or the reason of the error."
  (handler-case (wws:wire-dial (wws:wire-listener-url listener)
                               :headers (when origin (list (cons "origin" origin))))
    (wws:wire-dial-error (c) (wire:wire-error-reason c))
    (:no-error (channel) (wire:channel-close channel) :admitted)))

(defparameter *handshake*
  '(("upgrade" . "websocket") ("connection" . "Upgrade")
    ("sec-websocket-key" . "dGhlIHNhbXBsZSBub25jZQ==") ("sec-websocket-version" . "13"))
  "What a browser asks with. Sent as a GET, so that the text of a refusal can be read.")

(defmacro with-http-client (() &body body)
  `(let ((http-backend-async:*event-backend-maker*
           (lambda () (event-backend-libuv:make-libuv-backend)))
         (hp:*http-backend* (http-backend-async:make-async-backend)))
     ,@body))

(defun ask (listener path &optional headers)
  "GET PATH from LISTENER's server. -> (status text)."
  (let ((response (http:get (format nil "http://127.0.0.1:~D~A"
                                    (wws:wire-listener-port listener) path)
                            :headers headers)))
    (list (hp:response-status response)
          (encoding-protocol:decode (hp:response-body response) :encoding :utf-8))))

(defun show-answer (request answer)
  (out "~A~%  => ~D ~A" request (first answer) (second answer))
  answer)

(defun names-rule-p (answer rule)
  "True when ANSWER is a 403 whose text begins with the name of RULE."
  (and (eql (first answer) 403)
       (eql (search rule (second answer)) 0)))

(defun demo-who-may-dial ()
  (with-counter (run endpoint)
    (with-http-client ()
      (wws:with-wire-listener (listener endpoint :origins '("https://shell.example"))
        (out "(make-wire-listener endpoint :origins '(\"https://shell.example\"))~%")
        (out "A dial with an Origin header, as the browser sends it for a page:")
        (loop for (origin expected)
                in `((nil :admitted)
                     (,(format nil "http://127.0.0.1:~D" (wws:wire-listener-port listener))
                      :admitted)
                     ("https://shell.example" :admitted)
                     ("http://evil.example" :unreachable)
                     ("null" :unreachable))
              for answer = (try-dial listener origin)
              do (out "  ~28A ~S" (if origin (shape listener origin) "(none, not a browser)")
                      answer)
                 (check answer expected (list "origin" origin)))
        (out "~%What the refused ones are told, the rule by its name:")
        (check (show-answer "GET /ws, a handshake, Origin: http://evil.example"
                            (ask listener "/ws"
                                 (acons "origin" "http://evil.example" *handshake*)))
               "origin-not-allowed" "the origin rule" :test #'names-rule-p)
        (out "~%A page whose name was rebound to 127.0.0.1 sends that name as Host. A listed~%~
              origin does not help it:")
        (check (show-answer "GET /ws, a handshake, Host: evil.example"
                            (ask listener "/ws" (acons "host" "evil.example" *handshake*)))
               "host-not-known" "the host rule" :test #'names-rule-p)
        (check (show-answer
                "GET /ws, a handshake, Host: evil.example, Origin: https://shell.example"
                (ask listener "/ws" (list* '("host" . "evil.example")
                                           '("origin" . "https://shell.example")
                                           *handshake*)))
               "host-not-known" "the host rule before the origin" :test #'names-rule-p)
        (out "~%Not a handshake, and not the wire's path:")
        (check (first (show-answer "GET /ws" (ask listener "/ws"))) 426 "a plain GET")
        (check (first (show-answer "GET /" (ask listener "/"))) 404 "another path"))
      (out "~%With an :app, a Clack app for every other path:")
      (wws:with-wire-listener (listener endpoint
                               :app (lambda (env)
                                      (list 200 '(:content-type "text/plain")
                                            (list (format nil "the app, asked for ~A"
                                                          (getf env :path-info))))))
        (check (show-answer "GET /index.html" (ask listener "/index.html"))
               '(200 "the app, asked for /index.html") "the app")
        (check (first (show-answer "GET /ws" (ask listener "/ws"))) 426
               "the wire path stays the listener's")))
    (check (show "(ui-model run)   ; nobody clicked" (ui:ui-model run)) 0 "the model")))

;;; 5. Conditions and restarts -------------------------------------------------

(defun report (condition)
  "Print CONDITION and the restart ui-wire offers for it, the innermost."
  (out "  ~A: ~A" (type-of condition) condition)
  (out "  restart: ~(~A~)" (restart-name (first (compute-restarts condition)))))

(defun demo-conditions ()
  (with-counter (run endpoint)
    (out "A listener other machines can reach, and an endpoint that believes every hello:")
    (out "(make-wire-listener endpoint :host \"0.0.0.0\")")
    (let* ((hosts '())
           (listener (handler-bind ((wws:wire-listener-open
                                      (lambda (c)
                                        (report c)
                                        (setf hosts (wws:wire-listener-open-hosts c))
                                        (continue c))))
                       (wws:make-wire-listener endpoint :host "0.0.0.0"))))
      (check hosts '("0.0.0.0") "the open host")
      (out "  taken: continue")
      (check (show "(wire-listener-running-p listener)   ; made, not started"
                   (wws:wire-listener-running-p listener))
             nil "not started"))
    (out "~%With :authenticate on the endpoint nothing is signalled:")
    (let ((guarded (wire:make-wire-endpoint
                    run :authenticate (lambda (hello) (declare (ignore hello)) nil))))
      (check (show "(wire-listener-hosts (make-wire-listener guarded :host \"0.0.0.0\" :hosts '(\"shell.example\")))"
                   (wws:wire-listener-hosts
                    (wws:make-wire-listener guarded :host "0.0.0.0"
                                                    :hosts '("shell.example"))))
             '("shell.example") "a guarded listener"))
    (out "~%A path that no request could match:")
    (out "(make-wire-listener endpoint :path \"wire\")")
    (let ((listener (handler-bind ((type-error (lambda (c)
                                                 (report c)
                                                 (out "  taken: store-value \"/wire\"")
                                                 (store-value "/wire" c))))
                      (wws:make-wire-listener endpoint :path "wire"))))
      (wws:start-wire-listener listener)
      (unwind-protect
           (progn
             (check (show "(wire-listener-url (start-wire-listener listener))"
                          (shape listener (wws:wire-listener-url listener)))
                    "ws://127.0.0.1:PORT/wire" "the corrected path")
             (check (try-dial listener) :admitted "a dial to the corrected path"))
        (wws:stop-wire-listener listener))
      (out "~%The listener has stopped, so nobody listens there:")
      (handler-case (wws:wire-dial (wws:wire-listener-url listener))
        (wws:wire-dial-error (c)
          (out "  ~A at ~A" (type-of c) (shape listener (wws:wire-dial-error-url c)))
          (check (show "(wire-error-reason c)" (wire:wire-error-reason c))
                 :unreachable "the reason")
          (check (show "(typep (wire-dial-error-cause c) 'ws-protocol:ws-connection-error)"
                       (typep (wws:wire-dial-error-cause c) 'ws-protocol:ws-connection-error))
                 t "the cause"))
        (:no-error (channel)
          (wire:channel-close channel)
          (check :admitted :unreachable "a dial to a dead port"))))))

;;; Entry points ---------------------------------------------------------------

(defun run-demos ()
  "Run every section. -> true when no section stopped and no check failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (fresh-line)   ; loading may have left a line open
  (out "ui-wire ~A (ui-wire/ws, wire ~{~{~D.~D~}~^, ~}), ui-protocol ~A, ws-protocol ~A, http-server-protocol ~A"
       (system-version "ui-wire") (wire:wire-versions) (system-version "ui-protocol")
       (system-version "ws-protocol") (system-version "http-server-protocol"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  (section "1. A view dials a run" (demo-dial))
  (section "2. Two views on one listener" (demo-two-views))
  (section "3. The listener stops, the view comes back" (demo-away-and-back))
  (section "4. Who may dial" (demo-who-may-dial))
  (section "5. Conditions and restarts" (demo-conditions))
  (out "~%== Summary ==")
  (out "~D self-check~:P, ~D mismatch~:*~[es~;~:;es~]; ~D section~:P stopped~@[: ~{~A~^, ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))

(defun serve-gallery (&optional (name :counter) &key (port 7000))
  "Run the gallery program NAME behind a listener on PORT until interrupted (Ctrl-C) or
until the program quits. A run belongs to the thread that made it, so the run, the
endpoint, the listener and the loop are all this thread's."
  (let* ((run (headless:make-headless-ui (gallery:gallery-program name)))
         (listener (wws:make-wire-listener (wire:make-wire-endpoint run) :port port)))
    (unwind-protect
         (handler-case
             (progn
               (wws:start-wire-listener listener)
               (fresh-line)
               (out "The gallery's ~(~A~) at ~A, until Ctrl-C. The shell:" name
                    (wws:wire-listener-url listener))
               (out "  ui_flutter_shell.exe --url=~A --connect" (wws:wire-listener-url listener))
               (loop until (headless:ui-quit-p run)
                     do (headless:ui-step run)
                        (sleep 0.01))
               (out "The program quit."))
           #+sbcl (sb-sys:interactive-interrupt () (out "Interrupted.")))
      (wws:stop-wire-listener listener)
      (ui:ui-stop run))))
