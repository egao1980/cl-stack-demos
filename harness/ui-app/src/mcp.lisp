(in-package #:harness-demos-ui-app)

;;;; The desk over MCP. lisp-mcp runs as a server over stdio; it spawns an
;;;; image, the image loads this system and serves the desk as a web page. From
;;;; then on this process is only an MCP client: it reads and drives the desk
;;;; through the server's ui tools (ui-list, ui-tree, ui-find, ui-act), and the
;;;; desk's policy question about a delete arrives as an MCP input request.

;;; In the spawned image ------------------------------------------------------------

(defvar *served-url* nil "The URL of the desk this image serves.")

(defun serve-desk (name)
  "Serve the desk as a web page under the run name NAME, its agent access the
policy that asks before a delete. Called in the spawned image. -> the page's URL."
  (setf *served-url* nil)
  (let ((backend (webview:make-webview-backend
                  :mode :browser :open (lambda (url) (setf *served-url* url)))))
    (bt:make-thread
     (lambda ()
       (with-quiet-log ()
         (apply #'ui:run-ui (make-desk) :backend backend :name name
                :agent-access (agent-policy) (desk-run-options))))
     :name name)
    (let ((run (wait-until (lambda ()
                             (let ((run (ui:find-ui-run name)))
                               (and run (ui:ui-run-live-p run) *served-url* run)))
                           :timeout 30)))
      (unless run (error "the desk ~a did not start" name))
      (tell-facts run (backend-facts :webview))
      (ui:ui-act '("desk" "bar" "layout") :change :value "table" :run run)
      *served-url*)))

(defun served-goal-p (name)
  "True when the desk served as NAME has reached the agents' goal."
  (and (goal-reached-p (ui:find-ui-run name)) t))

;;; The server and the client ---------------------------------------------------------

(defun mcp-server-command (root)
  "argv that runs lisp-mcp over stdio rooted at ROOT, with this image's ASDF setup."
  (let ((setup (merge-pathnames "lisp-mcp-child.lisp" root)))
    (with-open-file (stream setup :direction :output :if-exists :supersede
                                  :external-format :utf-8)
      (with-standard-io-syntax
        (format stream "(require \"asdf\")~%")
        (let ((registry asdf/source-registry:*source-registry-parameter*))
          (when registry
            (format stream "(asdf:initialize-source-registry '~s)~%" registry)))
        (format stream "(let ((*standard-output* *error-output*)) (asdf:load-system \"lisp-mcp\"))~%")
        (format stream "(lisp-mcp:main :args (list \"--root\" ~s))~%"
                (uiop:native-namestring root))))
    (append (repl-protocol:current-lisp-command)
            (list "--non-interactive" "--load" (uiop:native-namestring setup)))))

(defun dependency-name (spec)
  (cond ((or (stringp spec) (symbolp spec)) (string-downcase spec))
        ((and (consp spec) (eq (first spec) :version)) (dependency-name (second spec)))
        ((and (consp spec) (eq (first spec) :feature)) (dependency-name (third spec)))))

(defun system-closure (name)
  "The system NAME and every system it depends on, as this image's ASDF finds them."
  (let ((seen '()))
    (labels ((walk (name)
               (unless (member name seen :test #'string=)
                 (let ((system (asdf:find-system name nil)))
                   (when system
                     (push name seen)
                     (dolist (spec (append (asdf:system-defsystem-depends-on system)
                                           (asdf:system-depends-on system)))
                       (let ((dependency (dependency-name spec)))
                         (when dependency (walk dependency)))))))))
      (walk name))
    (nreverse seen)))

(defun tool-text (result)
  "The text of a tools/call result."
  (format nil "~{~a~}" (map 'list (lambda (content) (or (gethash "text" content) ""))
                            (gethash "content" result))))

(defun mcp-call (client tool arguments)
  "Call TOOL of the server with ARGUMENTS, a string-keyed hash table.
-> its text; true as the second value when the result is a tool error."
  (let ((result (mcp:call-tool client tool arguments :timeout 600)))
    (values (tool-text result) (eq t (gethash "isError" result)))))

(defun short (text &optional (lines 4))
  "The first LINES lines of TEXT, with a count of the rest."
  (let* ((all (uiop:split-string (string-right-trim '(#\Newline) text) :separator '(#\Newline)))
         (rest (- (length all) lines)))
    (format nil "~{~a~^~%~}~:[~;~%... ~d more line~:p~]"
            (subseq all 0 (min lines (length all))) (plusp rest) rest)))

(defun ui-call (client tool arguments)
  "MCP-CALL of a ui tool, shown in the transcript. -> the text, as the caller
(a script or a model) gets it."
  (say "call" tool (json-protocol:encode arguments))
  (multiple-value-bind (text errorp)
      (handler-case (mcp-call client tool arguments)
        (error (condition) (values (condition-line condition) t)))
    (say "reply" (if errorp "tool error" "lisp-mcp") (short text))
    text))

(defun call-with-mcp-desk (name title function)
  "Start lisp-mcp, have it spawn an image that serves the desk, and film the
desk's page with the transcript titled TITLE beside it. FUNCTION gets the MCP
client. The person behind the client accepts what the server asks.
-> true when the goal was reached."
  (setf *approvals* 0)
  (let* ((root (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "ui-app-mcp-~d/" (random 1000000 (make-random-state t)))
                                 (uiop:temporary-directory))))
         (client (progn
                   (ensure-directories-exist root)
                   (mcp:mcp-connect
                    :backend (mcp-backend-stdio:make-stdio-mcp-backend)
                    :command (mcp-server-command root) :directory root
                    :error-output (merge-pathnames "server-stderr.log" root)
                    :name "ui-app-demo"
                    :elicitation-handler
                    (lambda (params)
                      (incf *approvals*)
                      (say "person" "lisp-mcp asks the person" (gethash "message" params))
                      (say "person" "person" "accept")
                      (mcp:json-object "action" "accept")))))
         (reached nil))
    (flet ((server (tool &rest arguments)
             (multiple-value-bind (text errorp)
                 (mcp-call client tool (apply #'mcp:json-object arguments))
               (when errorp (error "~a: ~a" tool text))
               text)))
      (unwind-protect
           (progn
             (mcp:mcp-initialize client)
             (server "repl-spawn" "name" "desk")
             (server "repl-eval" "code"
                     (repl-protocol:system-registry-form (system-closure "harness-demos-ui-app")))
             (server "repl-load-system" "system" "harness-demos-ui-app")
             (let* ((answer (server "repl-eval" "code" "(harness-demos-ui-app:serve-desk \"desk\")"))
                    (start (search "http" answer))
                    (url (and start (subseq answer start (position #\" answer :start start)))))
               (unless url (error "the image gave no URL: ~a" answer))
               (out "  lisp-mcp spawned an image; it serves the desk at a local URL~%")
               (call-with-chrome
                (lambda (chrome)
                  (browser:navigate chrome url)
                  (browser:eval-js chrome (side-script title))
                  (sleep 1)
                  (let ((recording (record:start-recording chrome :audio nil)))
                    (unwind-protect
                         (progn
                           (setf *side-browser* chrome)
                           (say "goal" "goal" *agent-goal*)
                           (sleep *frame-seconds*)
                           (funcall function client)
                           (sleep (* 2 *frame-seconds*))
                           (setf reached
                                 (and (search "T" (server "repl-eval" "code"
                                                          "(harness-demos-ui-app:served-goal-p \"desk\")"))
                                      t))
                           (record:stop-recording recording)
                           (handler-case
                               (progn
                                 (record:write-video recording
                                                     (recording-file (format nil "~a.mp4" name)))
                                 (out "  ~a.mp4: the page filmed in headless Chrome~%" name))
                             (record:ffmpeg-not-found ()
                               (out "  no ffmpeg: no film of the page~%"))))
                      (setf *side-browser* nil)
                      (record:discard-recording recording))))
                :width 1560 :height 940)
               (check reached (format nil "~a: ticket #4 resolved and ticket #6 deleted" name))
               (check (= *approvals* 1) (format nil "~a: the person was asked once" name))
               (out "  ~a: goal ~:[missed~;reached~]; the person was asked ~d time~:p~%"
                    name reached *approvals*)
               reached))
        (ignore-errors (server "repl-disconnect"))
        (ignore-errors (mcp-backend-stdio:close-stdio-mcp-client client :timeout 10))
        (ignore-errors (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore))))))

;;; A scripted MCP client ----------------------------------------------------------------

(defun found-path (text)
  "The key path at the start of a line ui-find printed, as a vector."
  (let ((end (position #\] text)))
    (and end (json-protocol:decode (subseq text 0 (1+ end))))))

(defun stage-mcp-scripted ()
  "An MCP client without a model: it lists, reads and finds, then makes the
calls of *SCRIPTED-CALLS* through ui-act. -> true when the goal was reached."
  (call-with-mcp-desk
   "mcp-scripted" "MCP client: scripted, through lisp-mcp"
   (lambda (client)
     (flet ((ui (tool &rest arguments)
              (prog1 (ui-call client tool (apply #'mcp:json-object arguments))
                (sleep *frame-seconds*)))
            (note ()
              (mcp-call client "ui-tree" (mcp:json-object "run" "desk" "path" (vector "desk" "note")))))
       (check (search "desk" (ui "ui-list")) "mcp-scripted: ui-list names the run")
       (ui "ui-tree" "run" "desk" "depth" 2)
       ;; A line of ui-find starts with the path the next call takes.
       (let ((path (found-path (ui "ui-find" "run" "desk" "role" "combobox" "contains" "layout"))))
         (check (equalp path (vector "desk" "bar" "layout")) "mcp-scripted: ui-find gives the path"))
       (loop for (key-path action value) on *scripted-calls* by #'cdddr
             do (if value
                    (ui "ui-act" "run" "desk" "path" (coerce key-path 'vector)
                                 "action" action "value" value)
                    (ui "ui-act" "run" "desk" "path" (coerce key-path 'vector) "action" action))
                (say "reply" "desk" (string-trim '(#\Space #\Newline) (note))))))))

;;; Claude as the MCP client ----------------------------------------------------------------

(defparameter *mcp-tools-for-model* '("ui-tree" "ui-find" "ui-act")
  "The server's tools the model is given, with the server's own descriptions
and input schemas.")

(defun mcp-function-tools (client)
  "The tools of *MCP-TOOLS-FOR-MODEL* as the server lists them, as function
tools whose handler is the server's tools/call."
  (let ((output *standard-output*))
    (loop for tool in (coerce (mcp:list-tools client) 'list)
          for name = (mcp:mcp-tool-name tool)
          when (member name *mcp-tools-for-model* :test #'equal)
            collect (let ((name name))
                      (agent:make-function-tool
                       :name name
                       :description (mcp:mcp-tool-description tool)
                       :parameters (mcp:mcp-tool-input-schema tool)
                       ;; its name, and "*" for what the server touches
                       :permission-resources (constantly (list name "*"))
                       :handler (lambda (arguments)
                                  (let ((*standard-output* output))
                                    (ui-call client name (tool-arguments arguments)))))))))

(defun stage-mcp-claude ()
  "Claude with the server's ui tools. -> true when the goal was reached,
:SKIPPED without ANTHROPIC_API_KEY."
  (if (zerop (length (uiop:getenv "ANTHROPIC_API_KEY")))
      (progn (out "  ANTHROPIC_API_KEY is not set: the Claude run is skipped~%")
             :skipped)
      (progn
        (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend
              http-protocol:*http-backend* (http-backend-async:make-async-backend))
        (call-with-mcp-desk
         "mcp-claude" (format nil "MCP client: ~a, through lisp-mcp" *agent-model*)
         (lambda (client)
           (let* ((event-backend (event-backend-libuv:make-libuv-backend))
                  (event-loop (event-protocol:make-event-loop event-backend)))
             (event-protocol:with-event-backend (event-backend)
               (event-protocol:with-event-loop-var (event-loop)
                 (let ((claude (agent:make-ai-agent
                                :name "desk-mcp-agent"
                                :backend (stack-llm-anthropic:make-anthropic-backend)
                                :model *agent-model*
                                :instructions "You operate a ticket desk application through an MCP server's ui tools. The run is named desk. ui-tree prints every control with its key path in brackets; a path argument is a JSON array of those keys. Open a ticket with ui-act action activate on the tickets table, value = the row's index from 0. Change a combobox or textbox with action change and a value. Answer an alert with action dismiss, value = the button's label. The desk enforces its own rules: read the note and the hint after an action to see whether it was done and what a disabled button needs. A person approves deletes."
                                :tools (mcp-function-tools client))))
                   (say "says" *agent-model*
                        (string-trim '(#\Space #\Newline)
                                     (agent:agent-run-text
                                      (agent:run-ai-agent claude *agent-goal*)))))))))))))
