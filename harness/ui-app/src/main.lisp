(in-package #:harness-demos-ui-app)

;;;; Entry points: the desk for a person on a backend of their choice, and the
;;;; recorded run of every backend.

;;; A second view of the same run ---------------------------------------------

(defun stage-wallboard ()
  "A :wallboard view attached to a run through an in-process transport: it is
pushed the frames of its own tree while the session is played on the run."
  (let* ((run (make-twin))
         (pipe (ui:make-local-transport)))
    (unwind-protect
         (flet ((frames ()
                  (loop for item = (ui:local-transport-take pipe)
                        while item
                        count (eq (first item) :frame))))
           (ui:ui-attach-view run :class :wallboard :transport pipe)
           (check (equal (ui:ui-run-mirrors run) '(:full :wallboard))
                  "the run holds a mirror per view class")
           (let ((first-frames (frames)))
             (dolist (step (subseq *session* 0 3)) (act run step))
             (let ((later (frames)))
               (check (= first-frames 1) "the wallboard got its tree in one frame")
               (check (= later 3) "the wallboard got one frame per commit")
               (out "  mirrors ~(~a~); wallboard frames: ~d at the attach, ~d for 3 steps~%"
                    (ui:ui-run-mirrors run) first-frames later))))
      (ui:ui-stop run))))

;;; The page of recordings ------------------------------------------------------

(defun recordings-page ()
  "recordings/index.html: the films side by side."
  (flet ((film (file title note)
           (if (probe-file (recording-file file))
               (format nil "<figure><video src=\"~a\" controls muted loop playsinline></video><figcaption><b>~a</b><br>~a</figcaption></figure>"
                       file title note)
               "")))
    (write-text-file
     (recording-file "index.html")
     (format nil "<!doctype html><html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><title>Ticket desk: one program, every backend</title><style>body{font:16px/1.5 system-ui,sans-serif;margin:2rem auto;max-width:1200px;padding:0 1rem;color:#1c1e21;background:#fafaf8}h1{font-size:1.6rem}.films{display:grid;grid-template-columns:repeat(auto-fit,minmax(340px,1fr));gap:1.5rem}figure{margin:0}video{width:100%;border:1px solid #d0d0cc;border-radius:6px;background:#fff}figcaption{font-size:.9rem;margin-top:.4rem}@media(prefers-color-scheme:dark){body{background:#15171c;color:#e8e8e3}video{border-color:#3a3d45}}</style></head><body><h1>Ticket desk: one program, every backend</h1><p>One ui-protocol program with one view tree. Datalog rules decide the desk's logic and, from what each view says of itself, which alternative fills each CHOOSE place. The same twelve steps are taken through UI-ACT on every backend.</p><div class=\"films\">~{~a~}</div></body></html>"
             (list
              (film "tui.mp4" "Terminal (ui-backend-tui)" "76 cells wide: the table, also when the board is asked for; a modal dialog.")
              (film "webview.mp4" "Web page (ui-backend-webview)" "1000 px wide: the rules choose the board from the start.")
              (film "iup.mp4" "Native widgets (ui-backend-iup)" "A Cocoa window: the table, then the board when asked.")
              (film "agent-scripted.mp4" "Agent, scripted tool calls" "The desk refuses an over-capacity assignment; a person approves the delete.")
              (film "agent-claude.mp4" "Agent, Claude" "The same two tools, driven by a model.")
              (film "mcp-scripted.mp4" "MCP client, scripted" "The desk runs in an image lisp-mcp spawned; the client uses the server's ui tools, and the delete is asked of the person as an MCP input request.")
              (film "mcp-claude.mp4" "MCP client, Claude" "The server's ui-tree, ui-find and ui-act, as it lists them, given to a model."))))))

;;; Everything, recorded --------------------------------------------------------

(defun run-demos ()
  "Play the session on every backend and both agents, record them, and print a
summary. Call it on the process's main thread: IUP needs it on macOS.
-> true when every check held."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (with-quiet-log ()
    (section "1. Headless: what an agent reads" (stage-headless))
    (section "2. Terminal" (stage-tui))
    (section "3. Web page" (stage-webview))
    (section "4. Native widgets" (stage-iup))
    (section "5. A second view class on one run" (stage-wallboard))
    (section "6. Agent: scripted tool calls" (stage-scripted-agent))
    (section "7. Agent: Claude" (stage-claude-agent))
    (section "8. MCP client: scripted, through lisp-mcp" (stage-mcp-scripted))
    (section "9. MCP client: Claude, through lisp-mcp" (stage-mcp-claude))
    (section "10. Recordings"
      (recordings-page)
      (out "  recordings/index.html~%")))
  (banner "Summary")
  (out "  ~d checks, ~d mismatches, ~d sections stopped~%"
       *checks* *mismatches* (length *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))

;;; The desk for a person -------------------------------------------------------

(defun run-desk (backend)
  "Run the desk for a person on BACKEND (:tui, :iup, :webview) until its window
is closed. The calling thread is the UI thread."
  (let* ((name (format nil "desk-~(~a~)" backend))
         (facts (backend-facts backend))
         (teller (bt:make-thread
                  (lambda ()
                    (let ((run (wait-until (lambda ()
                                             (let ((run (ui:find-ui-run name)))
                                               (and run (ui:ui-run-live-p run) run)))
                                           :timeout 30)))
                      (when run (ignore-errors (tell-facts run facts)))))
                  :name "desk facts")))
    (declare (ignorable teller))
    (with-quiet-log ()
      (apply #'ui:run-ui (make-desk)
             :backend (ecase backend
                        (:tui (uit:make-ui-tui-backend))
                        (:iup (iup:make-iup-backend))
                        (:webview (webview:make-webview-backend :mode :browser)))
             :name name
             (append (when (eq backend :iup) '(:on-main-thread t))
                     (desk-run-options))))))

(defun main (&optional (arguments (uiop:command-line-arguments)))
  "harness-demos-ui-app [tui | iup | webview | record]. Default: record."
  (let ((what (or (first arguments) "record")))
    (cond ((member what '("tui" "iup" "webview") :test #'equal)
           (run-desk (intern (string-upcase what) :keyword))
           (uiop:quit 0))
          ((equal what "record")
           (uiop:quit (if (run-demos) 0 1)))
          (t
           (format *error-output* "usage: [tui | iup | webview | record]~%")
           (uiop:quit 2)))))
