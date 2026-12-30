(defpackage #:micro-live
  (:use #:cl)
  (:local-nicknames (#:ui #:stack-ui) (#:tt #:tui-backend-terminal)
                    (#:web #:stack-ui-webview) (#:browser #:stack-browser))
  (:export #:record))
(in-package #:micro-live)

(defun attach-terminal (run)
  (multiple-value-bind (local remote) (ui-wire:make-memory-channel-pair)
    (ui-wire:wire-serve (ui-wire:wire-accept (ui-wire:make-wire-endpoint run) local))
    (tui-backend-terminal:make-headless-tui
     (ui-backend-tui/wire:make-ui-tui-view (ui-wire:make-wire-view :reports t) remote)
     :cols 90 :rows 40 :terminal-backend (make-instance 'terminal-backend-lisp:lisp-backend) :mouse t)))

(defparameter *bug*
  "(defun minutes (s)
  (let ((n (parse-integer s :junk-allowed t)))
    (if (char= (char s (1- (length s))) #\\h) (* n 60) n)))")

(defparameter *brief*
  "This is a fresh Common Lisp image for a duration parser exercise.
Your reply is evaluated as Lisp. Change only the MINUTES function in memory.
Use only pure Common Lisp string, character, arithmetic and list operations.
Do not use files, network, packages, environment variables or external tools.
Reply with the corrected DEFUN and a short test expression. Use lines under 60
characters. No prose or markdown. After a successful test reply only with
a Lisp comment beginning with a semicolon summarizing what changed.")

(defun openai-model ()
  (let ((id "gpt-5.4-mini")
        (key (or (uiop:getenv "OPENAI_API_KEY") (error "Set OPENAI_API_KEY"))))
    (process-protocol:unset-environment-variable "OPENAI_API_KEY")
    (micro:make-model
     (llm-protocol-openai:make-openai-compat-backend
      :base-url "https://api.openai.com/v1" :api-key key :default-model id)
     :id id :provider :openai-responses :replay :text
     :settings (llm-protocol:make-llm-settings
                :max-tokens 8200 :extra '(:store nil :reasoning (:effort :medium :summary :detailed))))))

(defun pump (run)
  (ui:ui-run-wait run 0.02)
  (ui:ui-run-step run))

(defun wait-for (run predicate what)
  (let ((deadline (+ (get-internal-real-time) (* 90 internal-time-units-per-second))))
    (loop until (funcall predicate)
          do (when (> (get-internal-real-time) deadline)
               (error "Timed out waiting for ~a" what))
             (pump run))))

(defun capture (dir index title run term chrome ms focus)
  ;; A pair belongs to one instant, with the UI thread between commits.
  (sleep (if (= ms 300) 0.01 0.035))
  (with-open-file (out (merge-pathnames "timeline.txt" dir) :direction :output
                                                            :if-does-not-exist :create :if-exists :append)
    (format out "~d ~a~%" ms focus))
  (let ((base (merge-pathnames (format nil "pair-~3,'0d" index) dir)))
    (with-open-file (s (make-pathname :type "txt" :defaults base)
                       :direction :output :if-exists :supersede :external-format :utf-8)
      (write-line title s)
      (dolist (row (tt:tui-screen term)) (write-line (string-right-trim " " row) s)))
    (with-open-file (s (make-pathname :type "png" :defaults base)
                       :direction :output :if-exists :supersede :element-type '(unsigned-byte 8))
      (write-sequence (browser:screenshot chrome) s)))
  (format t "~&~d  ~a  (commit ~d)~%" index title (ui:ui-run-commit run))
  (finish-output))

(defun perform-demo (run term chrome dir)
  (let ((index 0) (opened nil))
    (labels ((frame (title ms &optional (focus "both") (follow t))
               (when (and follow (or (> ms 100) (equal focus "web")))
                 (js "for(let e of document.querySelectorAll('*')) if(e.scrollHeight>e.clientHeight && /^(auto|scroll)$/.test(getComputedStyle(e).overflowY)) e.scrollTop=e.scrollHeight; void 0"))
               (capture dir (incf index) title run term chrome ms focus))
             (js (script) (browser:eval-js chrome script))
             (row (text)
               (position-if (lambda (s) (search text s :test #'char-equal))
                            (tt:tui-screen term)))
             (shown (text)
               (wait-for run (lambda () (and (row text)
                                             (search text (js "document.body.innerText")
                                                     :test #'char-equal)))
                         text))
             (ready () (ui:ui-find :run run :name "Ready"))
             (type-in (side text caption)
               (let ((terminal (equal side "tui")))
                 (if terminal
                     (tt:tui-click term 2 (or (row "Message Micro") (error "No composer")))
                     (browser:click chrome :selector "input"))
                 (loop repeat 3 do (pump run))
                 (loop for i from 1 to (length text)
                       for draft = (subseq text 0 i)
                       for ch = (subseq text (1- i) i)
                       do (if terminal (tt:tui-type term ch) (browser:type-text chrome ch))
                          ;; Pace each keystroke by its echo on the other frontend.
                          (wait-for run
                                    (lambda ()
                                      (and (row draft)
                                           (equal draft (js "document.querySelector('input').value"))))
                                    draft)
                          (frame caption (if (= i (length text)) 1200 55) side))
                 (if terminal (tt:tui-press term :enter)
                     (browser:click chrome :selector "button"))))
             (explain ()
               (when (and (not opened) (row "Thinking summary"))
                 (let ((toggle "Array.from(document.querySelectorAll('summary')).find(s=>s.textContent.includes('Thinking summary')).click()"))
                   (js toggle)
                   (wait-for run (lambda () (js "!!document.querySelector('details[open]')"))
                             "open summary")
                   (js "document.querySelector('details[open]').scrollIntoView({block:'start'})")
                   (frame "Browser   /   Open the thinking summary" 3000 "web" nil)
                   ;; Disclosure state is local to the view. Toggle the TUI separately.
                   (tt:tui-click term 1 (row "Thinking summary"))
                   (loop repeat 8 do (pump run))
                   (assert (row ";;"))
                   (frame "Terminal   /   Read the same Lisp comments" 2700 "tui" nil)
                   (tt:tui-click term 1 (row "Thinking summary"))
                   (loop repeat 8 do (pump run))
                   (js toggle)
                   (wait-for run (lambda () (not (js "!!document.querySelector('details[open]')")))
                             "closed summary")
                   (frame "Browser   /   Collapse the summary to see the code" 1600 "web")
                   (setf opened t))))
             (reply (caption)
               (wait-for run (lambda () (not (ready))) "model request")
               (frame "OpenAI   /   Working in the live Miser image" 700)
               (let ((last (tt:tui-screen term)))
                 (wait-for run
                           (lambda ()
                             (let ((now (tt:tui-screen term)))
                               (unless (equal last now)
                                 (setf last now)
                                 (frame caption 300)))
                             (ready))
                           "completed reply"))
               (loop repeat 4 do (pump run))
               (frame caption 2300)
               (when (or (search "bad shape" (js "document.body.innerText")) (row "⚠")) (error "Micro reported an error"))
               (explain)))
      (shown "Ready")
      (frame "One Micro session   /   Two live frontends" 1300)
      (type-in "tui" "!(list (lisp-implementation-type) (minutes \"1H\"))"
               "Terminal   /   Check the runtime and reproduce the bug")
      (shown "=> (\"Miser\" 1)")
      (wait-for run #'ready "ready")
      (frame "One hour came back as one minute" 2000)
      (type-in "web" "Fix 1H and 1h. Keep 15m working."
               "Browser   /   Ask Micro to fix the parser")
      (reply "Micro   /   Fix the case check and run a test")
      (type-in "tui" "Add 2H05m and 1h30m. Retest 15m, 1H and 1h too."
               "Terminal   /   Extend the same function")
      (reply "Micro   /   Add hours and minutes in the same image")
      (type-in "web" "!(mapcar #'minutes '(\"1H\" \"1h\" \"15m\" \"2H05m\" \"1h30m\"))"
               "Browser   /   Check all five cases")
      (wait-for run (lambda () (and (ready) (equal "" (js "document.querySelector('input').value"))))
                "final verification")
      (loop repeat 5 do (pump run))
      (frame "Browser   /   Read the result in both views" 800)
      (assert (row "=> (60 60 15 125 90)"))
      (shown "=> (60 60 15 125 90)")
      (assert opened () "The provider did not return a summary for this run.")
      (frame "Verified   /   60, 60, 15, 125 and 90 minutes" 3800))))

(defun show-session (session dir)
  (let* ((backend (web:make-webview-backend :mode :browser :open nil))
         (run (ui:make-ui-run (micro:make-ui-program session) backend
                              :audience-rules (ui:ui-audience-rules :echo :per-view)))
         (chrome (browser:launch-browser :args '("--window-size=800,820" "--hide-scrollbars")))
         (term nil))
    (unwind-protect
         (progn
           (ui:ui-run-start run)
           (ui:ui-run-step run)
           (setf term (attach-terminal run))
           (browser:navigate chrome (web:webview-open-url backend))
           (perform-demo run term chrome dir))
      (when term (tt:tui-stop term :timeout 5))
      (ui:ui-stop run)
      (ui:backend-stop backend)
      (browser:close-browser chrome))))

(defun record (dir miser)
  "Capture a live Micro session under DIR, running both processes on Miser."
  (assert (string-equal "Miser" (lisp-implementation-type)))
  (let* ((dir (uiop:ensure-directory-pathname dir))
         (work (ensure-directories-exist (merge-pathnames "duration/" dir)))
         (model (openai-model)))
    (format t "~&Micro ~a, host ~a ~a, model ~a~%"
            (asdf:component-version (asdf:find-system "cl-stack-micro"))
            (lisp-implementation-type) (lisp-implementation-version) (micro:model-id model))
    (finish-output)
    (micro:with-session (session :model model :directory work :cwd work
                                 :command (list miser "--eval" "(require :asdf)")
                                 :system-prompt *brief*)
      (micro:run-user-code session *bug*)
      (assert (search "=> 1" (micro:run-user-code session "(minutes \"1H\")")))
      (show-session session dir)
      (assert (search "=> (60 60 15 180 9 125 90)"
                      (micro:run-user-code
                       session "(mapcar #'minutes '(\"1H\" \"1h\" \"15m\" \"3H\" \"9m\" \"2H05m\" \"1h30m\"))"))))))
