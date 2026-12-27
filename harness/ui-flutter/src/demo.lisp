;;;; ui-wire 0.2.0, system ui-wire/ws: the UI wire over a WebSocket, which is what
;;;; the Flutter shells (egao1980/ui-flutter) dial. RUN-DEMOS puts ui-wire's own view
;;;; in the shell's place: one process, real sockets on 127.0.0.1, no display.
;;;; Sections 6 to 9 are ui-flutter 0.2.0, the Lisp side of those shells: the golden
;;;; sessions, the Dart view end under ui-wire's player, LAUNCH-SHELL on a stand-in, and
;;;; SERVE-SHELL, whose page runs in a headless browser. SERVE-GALLERY is the run end for
;;;; a real shell.
;;;;
;;;; Every value printed comes from the run, the view, the server, the page or a process;
;;;; CHECK compares it with what the brief (cl-stack docs/capabilities/ui.md, "ui-wire/ws
;;;; contract", "UFL Lisp side contract" and "UFL web shell contract") says. Ports are
;;;; free ones and printed as PORT. Only exports are used.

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

(defmacro with-counter ((run endpoint &rest options) &body body)
  "The gallery's counter on a headless run behind an endpoint made with OPTIONS, stopped at
the end."
  `(let* ((,run (headless:make-headless-ui (gallery:gallery-program :counter)))
          (,endpoint (wire:make-wire-endpoint ,run :run-id "counter-1" ,@options)))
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
  "Print CONDITION and the restart the library offers for it, the innermost."
  (out "  ~A: ~A" (type-of condition) condition)
  (out "  restart: ~(~A~)" (restart-name (first (compute-restarts condition)))))

(defun demo-cleartext (run)
  "A listener with a credential store that is known off loopback. It is bound to 127.0.0.1."
  (out "~%A credential store, and a listener without TLS that has a name off loopback:")
  (out "(start-wire-listener (make-wire-listener paired :hosts '(\"shell.example\")))")
  (let* ((paired (wire:make-wire-endpoint run :credentials (wire:make-credential-store)))
         (listener (wws:make-wire-listener paired :hosts '("shell.example")))
         (hosts '()))
    (unwind-protect
         (progn
           (handler-bind ((wws:wire-listener-cleartext
                            (lambda (c)
                              (report c)
                              (setf hosts (wws:wire-listener-cleartext-hosts c))
                              (check (wire:wire-error-reason c) :cleartext "the reason")
                              (check (wws:wire-listener-running-p listener) nil "nothing is bound")
                              (continue c))))
             (wws:start-wire-listener listener))
           (check hosts '("shell.example") "the host in clear")
           (out "  taken: continue, as behind a proxy that ends TLS")
           (check (show "(wire-listener-running-p listener)"
                        (wws:wire-listener-running-p listener))
                  t "started"))
      (wws:stop-wire-listener listener)))
  (out "~%The same store on loopback alone: nothing is signalled:")
  (wws:with-wire-listener (listener (wire:make-wire-endpoint
                                     run :credentials (wire:make-credential-store)))
    (check (show "(wire-listener-running-p listener)" (wws:wire-listener-running-p listener))
           t "a store on loopback")))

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
    (demo-cleartext run)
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

;;; 6. Golden sessions -----------------------------------------------------------

(defun show-lines (text count &optional (width 78))
  "Print the first COUNT lines of TEXT, each cut at WIDTH, and how many are left."
  (let ((lines (uiop:split-string (string-right-trim '(#\Newline) text)
                                  :separator '(#\Newline))))
    (dolist (line (subseq lines 0 count))
      (out "  ~A~:[~;...~]" (subseq line 0 (min width (length line))) (> (length line) width)))
    (out "  (~D more lines)" (- (length lines) count))))

(defun demo-gallery-sessions ()
  (check (show "(gallery-session-names)" (sessions:gallery-session-names))
         '(:counter :form :todo :browser :windows :clock :unlabelled :catalog :vocabulary :selection
           :workbench :dialog)
         "the sessions")
  (out "~%The counter, run with its script; what the run and a view say is written down:")
  (out "(gallery-session-text (record-gallery-session :counter))")
  (let* ((session (sessions:record-gallery-session :counter))
         (text (sessions:gallery-session-text session))
         (copy "packages/ui_wire/test/conformance/gallery/counter.json"))
    (show-lines text 12)
    (out "~%Recorded again, and the copy the Dart tests of the installed ui-flutter read:")
    (check (show "(string= text (gallery-session-text (record-gallery-session :counter)))"
                 (string= text (sessions:gallery-session-text
                                (sessions:record-gallery-session :counter))))
           t "the second recording")
    (check (show (format nil "(string= text ~S's text)" copy)
                 (string= text (uiop:read-file-string
                                (asdf:system-relative-pathname "ui-flutter" copy)
                                :external-format :utf-8)))
           t "the copy")
    (out "~%A session is a script of ui-wire's suite. Its own view, in Lisp, plays it:")
    (check (show "(conformance-report-passed-p (run-conformance-script session))"
                 (conf:conformance-report-passed-p (conf:run-conformance-script session)))
           t "the session under ui-wire's player")))

;;; 7. The Lisp player against the Dart end --------------------------------------

(defun view-script (name)
  "The script NAME for a view end, of any minor of wire 1, as ui-wire publishes it, decoded."
  (json:decode (uiop:read-file-string
                (find name (append (conf:conformance-scripts :end :view)
                                   (conf:conformance-scripts :end :view :minor 2)
                                   (conf:conformance-scripts :end :view :minor 3))
                      :key #'pathname-name :test #'string=)
                :external-format :utf-8)))

(defun play-in-dart (process script)
  "Play SCRIPT against the Dart view of PROCESS. -> the report."
  (conf:run-conformance-script
   script :harness (ufl:make-dart-harness process :setup (gethash "setup" script))))

(defun demo-dart-end ()
  (let ((dart (ufl:find-dart)))
    (if dart
        (demo-dart-end-with dart)
        (out "Not run: no dart under FLUTTER_ROOT or on PATH."))))

(defun demo-dart-end-with (dart)
  (out "One process, dart run ui_wire:conformance_harness, plays ui-wire's view scripts:")
  (ufl:with-harness-process (process :dart dart)
    (dolist (name '("hello" "fire-ack" "gap-resync" "classes" "assets" "drop-source" "layout"))
      (let* ((script (view-script name))
             (report (play-in-dart process script)))
        (out "  ~12A ~2D steps  ~:[failed ~S~;passed~]" (conf:conformance-report-script report)
             (length (gethash "steps" script)) (conf:conformance-report-passed-p report)
             (conf:conformance-report-failures report))
        (check (conf:conformance-report-failures report) '() name)))
    (out "~%hello again, with an ack expected after the hello, which no view owes:")
    (let* ((script (view-script "hello"))
           (steps (coerce (gethash "steps" script) 'list)))
      (setf (gethash "steps" script)
            (coerce (list* (first steps) (json:decode "{\"expect\":{\"type\":\"ack\"}}")
                           (rest steps))
                    'vector))
      (let ((failure (first (conf:conformance-report-failures (play-in-dart process script)))))
        (check (show "(list (getf failure :step) (getf failure :got))"
                     (list (getf failure :step) (getf failure :got)))
               '(1 nil) "the step the wrong script fails at")))
    (check (show "(harness-process-alive-p process)" (ufl:harness-process-alive-p process))
           t "the process serves on")
    (check (show "(stop-harness-process process)   ; its input ends, and so does it"
                 (ufl:stop-harness-process process))
           0 "the exit code"))
  (out "~%A dart that is not there:")
  (out "(start-harness-process :dart \"/no/such/dart\")")
  (let* ((name nil)
         (process (handler-bind ((ufl:dart-not-found
                                   (lambda (c)
                                     (report c)
                                     (setf name (ufl:tool-not-found-name c))
                                     (out "  taken: use-value (find-dart)")
                                     (use-value dart c))))
                    (ufl:start-harness-process :dart "/no/such/dart"))))
    (unwind-protect
         (progn
           (check name "/no/such/dart" "the name of what was looked for")
           (check (show "(harness-process-alive-p process)"
                        (ufl:harness-process-alive-p process))
                  t "the process of the other dart"))
      (ufl:stop-harness-process process))))

;;; 8. Launching the shell -------------------------------------------------------

(defparameter *shell-url* "ws://127.0.0.1:7000/ws"
  "What the stand-in is given. It does not dial, so nobody need listen.")

(defun stand-in (record &rest options)
  "The command of the program that stands for the shell: stand-in/shell.lisp in a fresh
image of this Lisp. It writes what it was given to the file RECORD."
  (append (process-protocol:fresh-image-command)
          (list "--load" (uiop:native-namestring
                          (asdf:system-relative-pathname "harness-demos-ui-flutter"
                                                         "stand-in/shell.lisp"))
                "--end-toplevel-options" (uiop:native-namestring record))
          options))

(defun launched-with (shell program)
  "The arguments LAUNCH-SHELL put after PROGRAM, the stand-in's command."
  (nthcdr (length program) (ufl:shell-command shell)))

(defun await-record (shell record)
  "Wait for SHELL, a stand-in, to end by itself. -> its exit code and the lines of RECORD."
  (let ((code (ufl:shell-wait shell :timeout 60)))
    (ufl:stop-shell shell)   ; nothing to stop, unless the wait ran out
    (values code (uiop:read-file-lines record :external-format :utf-8))))

(defun demo-built-shell ()
  (out "Where `flutter build` puts the shell of this machine, in ui-flutter's directory:")
  (let ((built (ufl:built-shell-pathname)))
    (check (show "(built-shell-pathname)   ; relative"
                 (and built
                      (uiop:unix-namestring
                       (uiop:enough-pathname built (asdf:system-source-directory "ui-flutter")))))
           (cond ((uiop:os-windows-p) "app/build/windows/x64/runner/Release/ui_flutter_shell.exe")
                 ((uiop:os-macosx-p)
                  "app/build/macos/Build/Products/Release/ui_flutter_shell.app/Contents/MacOS/ui_flutter_shell")
                 ((uiop:os-unix-p) "app/build/linux/x64/release/bundle/ui_flutter_shell"))
           "the place of the built shell"))
  (out ""))

(defun demo-launch-shell ()
  (demo-built-shell)
  (out "The program is a stand-in that writes down its standard input and its arguments.")
  (uiop:with-temporary-file (:pathname record)
    (let ((program (stand-in record))
          (token "correct-horse"))
      (out "(launch-shell url :executable program :principal \"ada\" :token \"~A\")" token)
      (let ((shell (ufl:launch-shell *shell-url* :executable program :principal "ada"
                                                 :token token)))
        (check (show "(shell-command shell)   ; after the program"
                     (launched-with shell program))
               (list "--url=ws://127.0.0.1:7000/ws" "--connect" "--principal=ada"
                     "--token-stdin")
               "the command line")
        (check (find-if (lambda (argument) (search token argument)) (ufl:shell-command shell))
               nil "no argument holds the token")
        (multiple-value-bind (code lines) (await-record shell record)
          (check (show "(shell-wait shell)" code) 0 "the stand-in's exit code")
          (out "What the program was given:")
          (out "~{  ~A~%~}" lines)
          (check lines '("argument --url=ws://127.0.0.1:7000/ws" "argument --connect"
                         "argument --principal=ada" "argument --token-stdin"
                         "input correct-horse" "end of input")
                 "the arguments and the standard input")))
      (out "A function keeps the token out of a backtrace too:")
      (out "(launch-shell url :executable program :token (lambda () (incf calls) (read-token)))")
      (let* ((calls 0)
             (shell (ufl:launch-shell *shell-url* :executable program
                                                  :token (lambda () (incf calls) token)))
             (lines (nth-value 1 (await-record shell record))))
        (check (show "calls" calls) 1 "the calls of the token function")
        (check (find "input" lines :test #'uiop:string-prefix-p)
               "input correct-horse" "the function's token on standard input"))
      (out "~%A token with a line end:")
      (out "(launch-shell url :executable program :token (format nil \"correct~~%horse\"))")
      (handler-case (ufl:launch-shell *shell-url* :executable program
                                                  :token (format nil "correct~%horse"))
        (ufl:ui-flutter-error (c)
          (let ((text (format nil "~A ~:*~S" c)))
            (out "  UI-FLUTTER-ERROR: ~A" c)
            (check (or (search "correct" text) (search "horse" text)) nil
                   "the report does not show the token")))
        (:no-error (shell)
          (ufl:stop-shell shell)
          (check :started :refused "a token with a line end")))
      (out "~%A shell that is not there:")
      (out "(launch-shell url :executable \"/no/such/ui_flutter_shell.exe\")")
      (let* ((name nil)
             (shell (handler-bind ((ufl:shell-not-found
                                     (lambda (c)
                                       (report c)
                                       (setf name (ufl:tool-not-found-name c))
                                       (out "  taken: use-value program")
                                       (use-value program c))))
                      (ufl:launch-shell *shell-url*
                                        :executable "/no/such/ui_flutter_shell.exe"))))
        (check name "/no/such/ui_flutter_shell.exe" "the name of what was looked for")
        (multiple-value-bind (code lines) (await-record shell record)
          (check code 0 "the exit code of the other program")
          (check (show "(shell-command shell)   ; without a token" (launched-with shell program))
                 '("--url=ws://127.0.0.1:7000/ws" "--connect") "a command without a token")
          (check (find "input" lines :test #'uiop:string-prefix-p) nil
                 "nothing on standard input"))))
    (out "~%A program that stays, as the shell does until its window is closed:")
    (let ((shell (ufl:launch-shell *shell-url* :executable (stand-in record "stay"))))
      (unwind-protect
           (progn
             (check (show "(list (shell-alive-p shell) (shell-exit-code shell))"
                          (list (ufl:shell-alive-p shell) (ufl:shell-exit-code shell)))
                    '(t nil) "a running shell")
             (check (show "(shell-wait shell :timeout 1)   ; it runs on"
                          (ufl:shell-wait shell :timeout 1))
                    nil "a wait that runs out")
             (let ((code (ufl:stop-shell shell)))
               (check (show "(integerp (stop-shell shell))" (integerp code)) t "an exit code")
               (check (show "(shell-alive-p shell)" (ufl:shell-alive-p shell)) nil "stopped")
               (check (ufl:stop-shell shell) code "stopping twice")))
        (ufl:stop-shell shell)))))

;;; 9. The web shell ------------------------------------------------------------

(defun fetch (page-url path)
  "GET PATH from the server of PAGE-URL. -> the response."
  (http:get (concatenate 'string (string-right-trim "/" page-url) path)))

(defun security-headers (response)
  "The three headers SERVE-SHELL puts on every answer."
  (loop for name in '("content-security-policy" "x-content-type-options" "referrer-policy")
        collect (hp:response-header response name)))

(defun demo-files (served)
  "What the server of SERVED answers for files of the build and for what is none."
  (let ((url (ufl:served-shell-url served)))
    (out "~%The files, asked for with the stack's HTTP client: type and Cache-Control.")
    (loop for (path type cache) in '(("/" "text/html" "no-cache")
                                     ("/index.html" "text/html" "no-cache")
                                     ("/main.dart.js" "text/javascript" "no-cache")
                                     ("/icons/Icon-192.png" "image/png" "max-age=86400"))
          for response = (fetch url path)
          for answer = (list (hp:response-status response)
                             (hp:response-header response "content-type")
                             (hp:response-header response "cache-control"))
          do (out "  GET ~20A => ~{~A  ~A  ~A~}" path answer)
             (check (list (first answer)
                          (string-right-trim " " (first (uiop:split-string (second answer)
                                                                           :separator ";")))
                          (third answer))
                    (list 200 type cache) path)
             (check (security-headers response)
                    (list ufl:*shell-content-security-policy* "nosniff" "no-referrer")
                    (list "the security headers of" path)))
    (out "~%A file that is not there, and one two directories above the build:")
    (dolist (path '("/no-such-file.js" "/..%2F..%2Fpubspec.yaml"))
      (let ((response (fetch url path)))
        (out "  GET ~26A => ~D" path (hp:response-status response))
        (check (hp:response-status response) 404 path)
        (check (security-headers response)
               (list ufl:*shell-content-security-policy* "nosniff" "no-referrer")
               (list "the security headers of" path))
        (when (string= path "/no-such-file.js")
          (out "  the 404 has the policy too:")
          (out "    ~{~A~^~%    ~}"
               (mapcar (lambda (value) (first (uiop:split-string value :separator ";")))
                       (security-headers response))))))))

(defun attached-p (run endpoint)
  "True when RUN has a view and its connection to ENDPOINT is attached."
  (and (ui:ui-views run)
       (find :attached (wire:wire-endpoint-connections endpoint)
             :key #'wire:wire-connection-state)))

(defun enable-semantics (run page)
  "Have Flutter write what it draws into the document of PAGE, a browser on the web shell, as
it does for a screen reader. The page is drawn on a canvas; this is how it can be read."
  (run-until "the page has started" run '()
             (lambda ()
               (browser:eval-js page "!!document.querySelector('flt-semantics-placeholder')"))
             :timeout 60)
  (browser:eval-js page "document.querySelector('flt-semantics-placeholder').click(); true"))

(defun page-text (page)
  "The text PAGE shows, in tree order."
  (browser:eval-js
   page "(document.querySelector('flt-semantics-host') || {textContent: ''}).textContent"))

(defun page-count (page)
  "The count PAGE shows, as in \"Count: 1\", or NIL before it shows one."
  (let* ((text (page-text page))
         (start (search "Count: " text)))
    (when start
      (subseq text start (position-if-not #'digit-char-p text :start (+ start 7))))))

(defun node-centre (page selector label)
  "The centre (x y) of what is LABEL on PAGE, a node under the CSS SELECTOR, or NIL."
  (let ((centre (browser:eval-js page (format nil "(() => {
  const e = [...document.querySelectorAll('flt-semantics-host ' + ~S)]
    .find(e => e.textContent.trim() === ~S || e.getAttribute('aria-label') === ~S);
  if (!e) return null;
  const r = e.getBoundingClientRect();
  return [r.left + r.width / 2, r.top + r.height / 2]; })()" selector label label))))
    (when (vectorp centre) (coerce centre 'list))))

(defun tap (run page selector label)
  "A mouse click on what is LABEL on PAGE, once it is there."
  (let ((centre nil))
    (run-until label run '() (lambda () (setf centre (node-centre page selector label))))
    (loop with (x y) = centre
          for (type button count) in '(("mouseMoved" "none" 0) ("mousePressed" "left" 1)
                                       ("mouseReleased" "left" 1))
          do (browser:cdp-call page "Input.dispatchMouseEvent"
                               (list :type type :x x :y y :button button
                                     :click-count count)))))

(defun demo-page-in-browser (served run endpoint program)
  (out "~%The page in a headless ~A, driven over its DevTools protocol:"
       (pathname-name program))
  (browser:with-browser (page :executable program)
    (check (ui:ui-views run) '() "no view before the page")
    (browser:navigate page (ufl:served-shell-url served))
    (run-until "the page attaches" run '() (lambda () (attached-p run endpoint)) :timeout 60)
    (out "Nothing was typed: the page takes the wire from its own origin.")
    (check (show "(mapcar #'wire-connection-state (wire-endpoint-connections endpoint))"
                 (mapcar #'wire:wire-connection-state
                         (wire:wire-endpoint-connections endpoint)))
           '(:attached) "the page's connection")
    (check (show "(length (ui-views run))" (length (ui:ui-views run))) 1 "the page's view")
    (enable-semantics run page)
    (flet ((await-count (text)
             (run-until text run '() (lambda () (equal (page-count page) text)))))
      (await-count "Count: 0")
      (check (show "(page-count page)" (page-count page)) "Count: 0" "the page at first")
      (out "~%A mouse click on its +:")
      (tap run page "[role=button]" "+")
      (await-count "Count: 1")
      (check (show "(ui-model run)" (ui:ui-model run)) 1 "the model after the click")
      (check (show "(page-count page)" (page-count page)) "Count: 1"
             "the page after the click"))))

(defun demo-served-page (build)
  (with-counter (run endpoint)
    (check (show "(web-build-problems build)   ; does it ask another server for anything?"
                 (ufl:web-build-problems build))
           '() "the build's problems")
    (out "~%A build that is not there:")
    (out "(serve-shell endpoint :build \"/no/such/web/\")")
    (let* ((refused nil)
           (served (handler-bind ((ufl:web-build-not-found
                                    (lambda (c)
                                      (report c)
                                      (setf refused t)
                                      (out "  taken: use-value build")
                                      (use-value build c))))
                     (ufl:serve-shell endpoint :build "/no/such/web/")))
           (wire-url (ufl:served-shell-wire-url served)))
      (unwind-protect
           (flet ((shown (url) (shape (ufl:served-shell-listener served) url)))
             (check refused t "a build that is not there")
             (check (show "(served-shell-url served)" (shown (ufl:served-shell-url served)))
                    "http://127.0.0.1:PORT/" "the page's URL")
             (check (show "(served-shell-wire-url served)" (shown wire-url))
                    "ws://127.0.0.1:PORT/ws" "the wire's URL")
             (with-http-client () (demo-files served))
             (let ((program (browser:find-browser-executable)))
               (if program
                   (demo-page-in-browser served run endpoint program)
                   (out "~%The page in a browser: not run, no Chrome, Chromium or Edge found.")))
             (out "~%(stop-served-shell served)")
             (ufl:stop-served-shell served)
             (check (show "(served-shell-running-p served)" (ufl:served-shell-running-p served))
                    nil "stopped")
             (check (show "(wire-dial wire-url)   ; the port is closed"
                          (handler-case (wws:wire-dial wire-url)
                            (wws:wire-dial-error (c) (wire:wire-error-reason c))))
                    :unreachable "nobody listens"))
        (ufl:stop-served-shell served)))))

(defparameter *page-url* "http://127.0.0.1:7000/"
  "What the stand-in for the opener is given. It opens nothing, so nobody need serve it.")

(defun demo-open-page ()
  (out "~%Opening the page, through process-protocol's OPEN-URL. The opener is the stand-in of~%~
        section 8; the system's own, which would show a browser, is not run:")
  (uiop:with-temporary-file (:pathname record)
    (let ((process-protocol:*url-opener* (stand-in record)))
      (out "(launch-shell \"~A\" :target :web)   ; with process-protocol:*url-opener* set" *page-url*)
      (check (show "the value" (ufl:launch-shell *page-url* :target :web)) t "the opener took it")
      (let ((lines (loop repeat 600
                         for lines = (uiop:read-file-lines record :external-format :utf-8)
                         until (equal "end of input" (first (last lines)))
                         do (sleep 0.1)
                         finally (return lines))))
        (out "What the opener was given:")
        (out "~{  ~A~%~}" lines)
        (check lines (list (format nil "argument ~A" *page-url*) "end of input")
               "the URL is the only argument, and nothing on standard input"))
      (out "A URL with a blank in it, which a command line could take for two:")
      (out "(launch-shell \"~Aa page\" :target :web)" *page-url*)
      (handler-case (ufl:launch-shell (format nil "~Aa page" *page-url*) :target :web)
        (ufl:shell-url-error (c)
          (out "  SHELL-URL-ERROR: ~A" c)
          (check (ufl:shell-url-error-url c) (format nil "~Aa page" *page-url*)
                 "the URL that was refused"))
        (:no-error (value)
          (check value :refused "a URL with a blank"))))
    (out "An opener that is not there, and USE-VALUE with a function of the URL:")
    (let ((process-protocol:*url-opener* "no-such-opener")
          (opened '()))
      (handler-bind ((process-protocol:url-opener-error
                       (lambda (c)
                         (out "  URL-OPENER-ERROR: ~A" c)
                         (use-value (lambda (url) (push url opened)) c))))
        (check (ufl:launch-shell *page-url* :target :web) t "use-value"))
      (check (show "what the function got" opened) (list *page-url*) "the URL"))))

(defun demo-web-shell ()
  (let ((build (ufl:find-web-build)))
    (if build
        (demo-served-page build)
        (out "The page: not run, no web build. Give RUN-DEMOS its directory as :WEB-BUILD.")))
  (demo-open-page))

(defun masked (secret)
  "SECRET, a code or a token, with an X for every letter and digit."
  (substitute-if #\X #'alphanumericp secret))

(defun demo-credentials ()
  (let ((store (wire:make-credential-store)))
    (with-counter (run endpoint :credentials store)
      (wws:with-wire-listener (listener endpoint)
        (out "(make-wire-endpoint run :credentials store)")
        (flet ((attach (token)
                 (let ((view (wire:make-wire-view :principal "Mallory" :token token)))
                   (handler-case
                       (progn (dial-in view listener)
                         (run-until "an answer" run (list view) (shows "Count: 0" view))
                         (values :attached view))
                     (wire:wire-refused (c) (wire:wire-error-reason c))))))
          (check (show "(attach nil)   ; a view that has no token" (attach nil))
                 :token "refused without a token")
          (out "~%A token is told once; the store keeps its digest:")
          (let ((token (wire:issue-credential store "laptop" :principal '(:person "Ada"))))
            (check (show "(masked (issue-credential store \"laptop\" :principal '(:person \"Ada\")))"
                         (masked token))
                   (make-string 64 :initial-element #\X) "the token's shape")
            (multiple-value-bind (answer view) (attach token)
              (check (show "(attach token)" answer) :attached "attached with the token")
              (let ((credential (first (wire:list-credentials store))))
                (out "The hello said it was Mallory. Who it acts for is the credential's to say:")
                (check (show "(credential-principal credential)"
                             (wire:credential-principal credential))
                       '(:person "Ada") "the principal")
                (out "~%Revoked, and the view says something:")
                (wire:revoke-credential store credential)
                (check (show "(credential-state credential)" (wire:credential-state credential))
                       :revoked "the state")
                (wire:wire-view-fire view '("main" "inc") :click)
                (run-until "the view is told" run (list view)
                           (lambda () (eq :detached (wire:wire-view-link view))))
                (check (show "(wire-view-link view)" (wire:wire-view-link view))
                       :detached "the session ended")
                (check (show "(ui-model run)   ; the click was not taken" (ui:ui-model run))
                       0 "the model")
                (check (show "(attach token)" (attach token)) :token "refused afterwards")))))))))

(defun page-keeps (page)
  "What the browser keeps for PAGE: the address, both storages, the cookies."
  (browser:eval-js page "JSON.stringify([location.hash, Object.keys(localStorage), Object.keys(sessionStorage), document.cookie])"))

(defun pair-in-browser (page run store served)
  "The page of SERVED pairs with a typed code, is revoked, and pairs with a code in its URL, which
waits for Connect."
  (flet ((await (text) (run-until text run '() (lambda () (search text (page-text page))))
           (check (and (search text (page-text page)) t) t text))
         (names () (mapcar #'wire:credential-name (wire:list-credentials store)))
         (shown (url) (shape (ufl:served-shell-listener served) url)))
    (browser:navigate page (ufl:served-shell-url served))
    (enable-semantics run page)
    (await "Refused: token")
    (out "The page has no token, and shows its connect screen.")
    (let ((code (wire:issue-pairing-code store "typed")))
      (check (show "(masked (issue-pairing-code store \"typed\"))" (masked code))
             "XXXX-XXXX" "the code's shape")
      (type-into run page "Pairing code (if the run shows one)" code)
      (tap run page "[role=button]" "Connect")
      (await "Count: 0")
      (out "Typed, and Connect: the page shows the run.")
      (check (show "(mapcar #'credential-name (list-credentials store))" (names))
             '("typed") "one credential"))
    (check (show "(page-keeps page)   ; hash, storages, cookies" (page-keeps page))
           "[\"\",[],[],\"\"]" "the browser keeps nothing")
    (out "~%(revoke-credential store 1), and nobody touches the page:")
    (wire:revoke-credential store 1)
    (await "Credential revoked")
    (await "The run no longer accepts this device.")
    (out "  the page says: Credential revoked. The run no longer accepts this device.")
    (let* ((code (wire:issue-pairing-code store "link"))
           (url (wire:pairing-url (ufl:served-shell-url served) code)))
      (out "~%A code in the URL of the page:")
      (check (show "(pairing-url (served-shell-url served) code)"
                   (shown (concatenate 'string (subseq url 0 (search code url)) (masked code))))
             "http://127.0.0.1:PORT/#pairing=XXXX-XXXX" "the pairing URL")
      (browser:navigate page "about:blank")
      (browser:navigate page url)
      (enable-semantics run page)
      (await "Nothing is sent until you press Connect.")
      (out "  the page says: A link brought this pairing code. Nothing is sent until you press Connect.")
      (check (show "location.href   ; the code has left the address"
                   (shown (browser:eval-js page "location.href")))
             "http://127.0.0.1:PORT/" "the code left the address")
      ;; A page that connected by itself would have paired by now.
      (linger run 2)
      (check (show "(mapcar #'credential-name (list-credentials store))   ; two seconds later"
                   (names))
             '("typed") "a link sends nothing")
      (tap run page "[role=button]" "Connect")
      (await "Count: 0")
      (out "Connect is pressed: the page shows the run.")
      (check (show "(mapcar #'credential-name (list-credentials store))" (names))
             '("typed" "link") "the press pairs"))
    (wire:revoke-credential store 2)
    (check (show "(mapcar #'credential-state (list-credentials store))   ; both ended here"
                 (mapcar #'wire:credential-state (wire:list-credentials store)))
           '(:revoked :revoked) "nothing is live at the end")
    (out "~%A link with no code in it:")
    (browser:navigate page "about:blank")
    (browser:navigate page (concatenate 'string (ufl:served-shell-url served) "#pairing=HELLO"))
    (enable-semantics run page)
    (await "The link holds no pairing code that can be read.")
    (out "  the page says: The link holds no pairing code that can be read.")))

(defun demo-pairing ()
  (let ((build (ufl:find-web-build))
        (program (browser:find-browser-executable))
        (store (wire:make-credential-store)))
    (cond ((null build)
           (out "The page: not run, no web build. Give RUN-DEMOS its directory as :WEB-BUILD."))
          ((null program)
           (out "The page in a browser: not run, no Chrome, Chromium or Edge found."))
          (t (with-counter (run endpoint :credentials store)
               (ufl:with-served-shell (served endpoint :build build)
                 (browser:with-browser (page :executable program)
                   (pair-in-browser page run store served))))))))

;;; Entry points ---------------------------------------------------------------

(defun run-demos (&key (web-build ufl:*web-build*))
  "Run every section. -> true when no section stopped and no check failed. WEB-BUILD: the
directory of the web build section 9 serves; the published ui-flutter holds none."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (fresh-line)   ; loading may have left a line open
  (out "ui-wire ~A (ui-wire/ws, wire ~{~{~D.~D~}~^, ~}), ui-flutter ~A, ui-protocol ~A, ws-protocol ~A, http-server-protocol ~A"
       (system-version "ui-wire") (wire:wire-versions) (system-version "ui-flutter")
       (system-version "ui-protocol") (system-version "ws-protocol")
       (system-version "http-server-protocol"))
  (out "(~A ~A)" (lisp-implementation-type) (lisp-implementation-version))
  (section "1. A view dials a run" (demo-dial))
  (section "2. Two views on one listener" (demo-two-views))
  (section "3. The listener stops, the view comes back" (demo-away-and-back))
  (section "4. Who may dial" (demo-who-may-dial))
  (section "5. Conditions and restarts" (demo-conditions))
  (section "6. Gallery sessions" (demo-gallery-sessions))
  (section "7. The Lisp player against the Dart end" (demo-dart-end))
  (section "8. Launching the shell" (demo-launch-shell))
  (section "9. The web shell" (let ((ufl:*web-build* web-build)) (demo-web-shell)))
  (section "10. Credentials" (demo-credentials))
  (section "11. The page pairs" (let ((ufl:*web-build* web-build)) (demo-pairing)))
  (section "12. Pictures, a class of the program's own, and drags"
    (let ((ufl:*web-build* web-build)) (demo-shelf)))
  (section "13. The same drags without a pointer"
    (let ((ufl:*web-build* web-build)) (demo-keys)))
  (section "14. The run lays out a constrained container"
    (let ((ufl:*web-build* web-build)) (demo-layout)))
  (out "~%== Summary ==")
  (out "~D self-check~:P, ~D mismatch~:*~[es~;~:;es~]; ~D section~:P stopped~@[: ~{~A~^, ~}~]"
       *checks* *mismatches* (length *failed-sections*) (reverse *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))

(defun serve-gallery (&optional (name :counter) &key (port 7000) shell web)
  "Run the gallery program NAME behind a listener on PORT until interrupted (Ctrl-C) or
until the program quits. SHELL: the Flutter shell to start on it and to stop at the end, a
path or T for ui-flutter's FIND-SHELL; without it the shell's command line is printed.
WEB: serve the web shell on PORT too and print its page's URL; the directory of the web
build, or T for ui-flutter's FIND-WEB-BUILD. A run belongs to the thread that made it, so
the run, the endpoint, the listener and the loop are all this thread's."
  (let* ((run (headless:make-headless-ui (gallery:gallery-program name)))
         (endpoint (wire:make-wire-endpoint run))
         (listener nil)
         (window nil))
    (unwind-protect
         (handler-case
             (let* ((served (when web
                              (ufl:serve-shell
                               endpoint :port port
                               :build (if (eq web t) (ufl:find-web-build) web))))
                    (url (wws:wire-listener-url
                          (setf listener
                                (if served
                                    (ufl:served-shell-listener served)
                                    (wws:start-wire-listener
                                     (wws:make-wire-listener endpoint :port port)))))))
               (fresh-line)
               (when shell
                 (setf window (ufl:launch-shell
                               url :executable (if (eq shell t) (ufl:find-shell) shell))))
               (out "The gallery's ~(~A~) at ~A, until Ctrl-C. The shell~:[:~; is started.~]"
                    name url window)
               (unless window
                 (out "  ui_flutter_shell.exe --url=~A --connect" url))
               (when served
                 (out "The page, for a browser on this machine:~%  ~A"
                      (ufl:served-shell-url served)))
               (loop until (headless:ui-quit-p run)
                     do (headless:ui-step run)
                        (sleep 0.01))
               (out "The program quit."))
           #+sbcl (sb-sys:interactive-interrupt () (out "Interrupted.")))
      (unwind-protect (when window (ufl:stop-shell window))
        (when listener (wws:stop-wire-listener listener))
        (ui:ui-stop run)))))
