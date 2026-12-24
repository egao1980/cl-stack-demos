(in-package #:harness-demos-ui-mcp)

;;;; lisp-mcp 0.25.0 (lisp-mcp#148): the ui tools. An MCP client drives
;;;; ui-protocol programs that run in a spawned image: ui-list, ui-tree,
;;;; ui-find, ui-act, ui-wait and the resource lisp-ui://{run}/tree. The run's
;;;; policy decides what the client may do; a refusal is a tool error with the
;;;; reason. Every line printed comes from the server.

(defvar *checks* 0)
(defvar *failures* '())

(defun out (control &rest args)
  (apply #'format t control args)
  (finish-output))

(defun check (label ok)
  (incf *checks*)
  (unless ok
    (push label *failures*)
    (out "  CHECK FAILED: ~a~%" label))
  ok)

(defun banner (title) (out "~%== ~a ==~%" title))

(defun first-line (text)
  (subseq text 0 (or (position #\Newline text) (length text))))

(defun show (text)
  "Print TEXT indented. Returns TEXT."
  (with-input-from-string (s text)
    (loop for line = (read-line s nil) while line do (out "    ~a~%" line)))
  text)

;;; The server: lisp-mcp's MAIN in a child Lisp over stdio, as a client starts it.

(defun server-command (root)
  "argv running lisp-mcp over stdio rooted at ROOT, with this image's ASDF setup."
  (let ((setup (merge-pathnames "lisp-mcp-child.lisp" root)))
    (with-open-file (s setup :direction :output :if-exists :supersede :external-format :utf-8)
      (with-standard-io-syntax
        (format s "(require \"asdf\")~%")
        (alexandria:when-let ((registry asdf/source-registry:*source-registry-parameter*))
          (format s "(asdf:initialize-source-registry '~S)~%" registry))
        (format s "(let ((*standard-output* *error-output*)) (asdf:load-system \"lisp-mcp\"))~%")
        (format s "(lisp-mcp:main :args (list \"--root\" ~S))~%" (uiop:native-namestring root))))
    (append (repl-protocol:current-lisp-command)
            (list "--non-interactive" "--load" (uiop:native-namestring setup)))))

(define-condition tool-error (error)
  ((tool :initarg :tool :reader tool-error-tool)
   (text :initarg :text :reader tool-error-text))
  (:report (lambda (c s) (format s "~a: ~a" (tool-error-tool c) (first-line (tool-error-text c))))))

(defun caller (client)
  "(tool &rest kvs) -> the tool's text; a tool error signals TOOL-ERROR."
  (lambda (tool &rest kvs)
    (let* ((result (mcp:call-tool client tool (apply #'mcp:json-object kvs) :timeout 300))
           (text (format nil "~{~a~}" (map 'list (lambda (c) (gethash "text" c)) (gethash "content" result)))))
      (if (eq t (gethash "isError" result))
          (error 'tool-error :tool tool :text text)
          text))))

(defun refusal (call tool &rest kvs)
  "Call TOOL expecting a tool error. -> its text, or NIL when the call went through."
  (handler-case (progn (apply call tool kvs) nil)
    (tool-error (e) (tool-error-text e))))

(defun keys (&rest keys)
  "A key path as the tools take it: a JSON array."
  (coerce keys 'vector))

;;; The image: where it finds ui-protocol, and a host for headless runs.

(defun dependency-name (spec)
  (cond ((or (stringp spec) (symbolp spec)) (string-downcase spec))
        ((and (consp spec) (eq (first spec) :version)) (dependency-name (second spec)))
        ((and (consp spec) (eq (first spec) :feature)) (dependency-name (third spec)))))

(defun system-closure (names)
  "NAMES and every system they depend on, as this image's ASDF finds them."
  (let ((seen '()))
    (labels ((walk (name)
               (unless (member name seen :test #'string=)
                 (alexandria:when-let ((system (asdf:find-system name nil)))
                   (push name seen)
                   (dolist (spec (append (asdf:system-defsystem-depends-on system)
                                         (asdf:system-depends-on system)))
                     (alexandria:when-let ((dependency (dependency-name spec)))
                       (walk dependency)))))))
      (mapc #'walk names))
    (nreverse seen)))

(defparameter *host-ui*
  "(progn
  (defun cl-user::host-ui (name program &rest keys)
    (let ((ready nil))
      (bt:make-thread
       (lambda ()
         (let ((run (apply (function stack-ui-headless:make-headless-ui)
                           (stack-ui-gallery:gallery-program program) :name name keys)))
           (setf ready t)
           (loop while (stack-ui:ui-run-live-p run)
                 do (sleep 0.05)
                    (stack-ui:ui-run-step run)
                    (stack-ui-headless:ui-advance run 0.05))))
       :name (concatenate (quote string) \"ui host \" name))
      (loop until ready do (sleep 0.01))
      name))
  :host-ready)"
  "A headless run's UI thread is the thread that made it. HOST-UI gives each run
a thread of its own that steps it and moves its virtual clock with real time.")

(defparameter *guarded*
  ":agent-access (stack-policy:make-policy :name \"counter-agent\" :rules (quote ((cl-user::permit :id \"read\" :action \"read\") (cl-user::ask :id \"ask-before-inc\" :action \"click\" :resource \"main/inc\") (cl-user::forbid :id \"never-dec\" :action \"click\" :resource \"main/dec\"))))"
  "Reading is free, a click on + asks a person, a click on - is forbidden.")

(defun host (call name program &optional (keys ""))
  (funcall call "repl-eval" "code" (format nil "(cl-user::host-ui ~S ~S ~A)" name program keys)))

(defun start-image (call)
  (out "  ~a~%" (first-line (funcall call "repl-spawn" "name" "app")))
  (funcall call "repl-eval" "code"
           (repl-protocol:system-registry-form
            (system-closure '("ui-protocol" "ui-protocol/headless" "ui-protocol/gallery"))))
  (dolist (system '("ui-protocol/headless" "ui-protocol/gallery"))
    (funcall call "repl-load-system" "system" system))
  (funcall call "repl-eval" "code" *host-ui*)
  (host call "counter" :counter ":agent-access :act")
  (host call "todo" :todo ":agent-access :act")
  (host call "clock" :clock)
  (host call "readonly" :counter)
  (host call "guarded" :counter *guarded*))

;;; 1. Reading

(defun demo-read (call)
  (banner "1. ui-list, ui-tree, ui-find")
  (out "  ui-list~%")
  (let ((runs (show (funcall call "ui-list"))))
    (check "five runs listed" (every (lambda (name) (search name runs))
                                     '("counter" "todo" "clock" "readonly" "guarded"))))
  (out "  ui-tree {run: counter}~%")
  (let ((tree (show (funcall call "ui-tree" "run" "counter"))))
    (check "the outline has the + button" (search "button \"+\" [main inc]" tree)))
  (out "  ui-tree {run: counter, path: [main, inc], verbose: true}~%")
  (check "the node as data has its actions"
         (search ":click" (show (funcall call "ui-tree" "run" "counter" "path" (keys "main" "inc") "verbose" t))
                 :test #'char-equal))
  (out "  ui-find {run: counter, role: button, name: +}~%")
  (check "found by role and name, as a path"
         (search "[\"main\",\"inc\"]" (show (funcall call "ui-find" "run" "counter" "role" "button" "name" "+"))))
  (out "  ui-tree with five live runs and no run argument~%")
  (check "which run? is a tool error that lists them"
         (search "counter" (show (or (refusal call "ui-tree") "")))))

;;; 2. Acting and waiting

(defun demo-act (call)
  (banner "2. ui-act, ui-wait")
  (out "  ui-act {run: counter, path: [main, inc], action: click}~%")
  (let ((text (show (funcall call "ui-act" "run" "counter" "path" (keys "main" "inc") "action" "click"))))
    (check "the result names what changed" (search "[\"main\",\"count\"]" text))
    (check "and shows the changed subtree" (search "Count: 1" text)))
  (let* ((now (funcall call "ui-tree" "run" "clock" "path" (keys "main" "ticks")))
         (ticks (parse-integer now :start (1+ (position #\" now)) :junk-allowed t))
         (target (princ-to-string (+ ticks 2))))
    (out "  the clock reads ~a; ui-wait {run: clock, role: text, name: ~a, timeout: 30}~%" ticks target)
    (check "the wait returns the match"
           (search "[\"main\",\"ticks\"]"
                   (show (funcall call "ui-wait" "run" "clock" "role" "text" "name" target "timeout" 30)))))
  (out "  ui-wait {run: clock, name: never, timeout: 1}~%")
  (check "a timeout is a tool error"
         (search "timed out" (show (or (refusal call "ui-wait" "run" "clock" "name" "never" "timeout" 1) "")))))

;;; 3. The resource

(defun demo-resource (call client)
  (banner "3. lisp-ui://counter/tree after a commit made in the image")
  ;; not through a ui tool: what a user's click or a timer would do
  (funcall call "repl-eval" "code" "(stack-ui:ui-act (list \"main\" \"inc\") :click :run \"counter\")")
  (let ((text (gethash "text" (elt (gethash "contents" (mcp:read-resource client "lisp-ui://counter/tree")) 0))))
    (show text)
    (check "the resource reads the new tree" (search "Count: 2" text))))

;;; 4. Refusals are results

(defun act-or-find-again (call run path action name)
  "ui-act on PATH. When the control is gone, the FIND-AGAIN restart looks it up
by NAME and acts on the path ui-find prints."
  (restart-case (funcall call "ui-act" "run" run "path" path "action" action)
    (find-again ()
      :report "Find the control by name and act on it"
      (let* ((found (funcall call "ui-find" "run" run "name" name))
             (json (subseq found 0 (1+ (position #\] found))))
             (keys (mapcar (lambda (key) (or (ignore-errors (parse-integer key)) (string-trim "\"" key)))
                           (uiop:split-string (string-trim "[]" json) :separator ","))))
        (out "  find-again: ui-find {name: ~a} -> ~a~%" name json)
        (funcall call "ui-act" "run" run "path" (coerce keys 'vector) "action" action)))))

(defun demo-refusals (call asked answer)
  "ASKED: () -> the messages the person was shown. ANSWER: (action) sets what the person says next."
  (banner "4. Refusals: the run's policy decides, the tool reports")
  (out "  a read-only run (the default): ui-act click on +~%")
  (let ((text (show (or (refusal call "ui-act" "run" "readonly" "path" (keys "main" "inc") "action" "click") ""))))
    (check "denied, with policy-explain's reason" (and (search "denied" text) (search "Deciding layer" text))))
  (check "nothing happened"
         (search "Count: 0" (funcall call "ui-tree" "run" "readonly" "path" (keys "main" "count"))))
  (out "  a policy that asks before +: the server asks the person (an MCP input request)~%")
  (funcall answer "decline")
  (let ((text (show (or (refusal call "ui-act" "run" "guarded" "path" (keys "main" "inc") "action" "click") ""))))
    (out "  the person was asked: ~a~%  and said: decline~%" (first (funcall asked)))
    (check "asked once" (= 1 (length (funcall asked))))
    (check "declined is a tool error" (search "declined" text)))
  (check "still 0"
         (search "Count: 0" (funcall call "ui-tree" "run" "guarded" "path" (keys "main" "count"))))
  (funcall answer "accept")
  (out "  the same call, and the person says: accept~%")
  (check "approved, and done"
         (search "Count: 1" (show (funcall call "ui-act" "run" "guarded" "path" (keys "main" "inc") "action" "click"))))
  (out "  the same policy forbids -: nobody is asked~%")
  (let ((before (length (funcall asked))))
    (check "denied by rule never-dec"
           (search "never-dec" (show (or (refusal call "ui-act" "run" "guarded" "path" (keys "main" "dec") "action" "click") ""))))
    (check "nobody was asked" (= before (length (funcall asked)))))
  ;; a control that went away: the condition and a restart
  (out "  two todo items that read the same; the first is removed, then acted on again~%")
  (dotimes (i 2)
    (funcall call "ui-act" "run" "todo" "path" (keys "main" "new") "action" "change" "value" "milk")
    (funcall call "ui-act" "run" "todo" "path" (keys "main" "add") "action" "click"))
  (show (funcall call "ui-find" "run" "todo" "name" "Remove milk"))
  (funcall call "ui-act" "run" "todo" "path" (keys "main" "items" 1 "remove") "action" "click")
  (let ((text (handler-bind ((tool-error (lambda (e)
                                           (out "  tool error: ~a~%" (first-line (tool-error-text e)))
                                           (invoke-restart 'find-again))))
                (act-or-find-again call "todo" (keys "main" "items" 1 "remove") "click" "Remove milk"))))
    (show text)
    (check "the restart acted on the item that is left" (search "closed: [\"main\",\"items\",2]" text)))
  (check "no item is left"
         (not (search "milk" (funcall call "ui-tree" "run" "todo")))))

(defun run-demos ()
  (setf *checks* 0 *failures* '())
  (out "lisp-mcp ~a, ui-protocol ~a, mcp-protocol ~a~%"
       (asdf:component-version (asdf:find-system "lisp-mcp"))
       (asdf:component-version (asdf:find-system "ui-protocol"))
       (asdf:component-version (asdf:find-system "mcp-protocol")))
  (let* ((root (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "ui-mcp-demo-~d/" (random 1000000 (make-random-state t)))
                                 (uiop:temporary-directory))))
         (asked '())
         (answer "decline")
         ;; the person behind the client: shown the server's question, answers it
         (client (progn (ensure-directories-exist root)
                   (mcp:mcp-connect :backend (mcp-backend-stdio:make-stdio-mcp-backend)
                                    :command (server-command root) :directory root
                                    :error-output (merge-pathnames "server-stderr.log" root)
                                    :name "ui-mcp-demo"
                                    :elicitation-handler
                                    (lambda (params)
                                      (push (gethash "message" params) asked)
                                      (mcp:json-object "action" answer)))))
         (call (caller client)))
    (unwind-protect
         (progn
           (mcp:mcp-initialize client)
           (start-image call)
           (demo-read call)
           (demo-act call)
           (demo-resource call client)
           (demo-refusals call (lambda () asked) (lambda (action) (setf answer action))))
      (ignore-errors (funcall call "repl-disconnect"))
      (mcp-backend-stdio:close-stdio-mcp-client client :timeout 10)
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore)))
  (out "~%~d checks, ~d failed~{~%  ~a~}~%" *checks* (length *failures*) (reverse *failures*))
  (null *failures*))
