;;;; The tour. The crawler runs in a second Lisp on a real pseudo terminal; a
;;;; terminal emulator plays the screen.

(in-package #:harness-demos-tui-wake)

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (format t "~&~?~%" control args))

(defun check (actual label)
  "Count one self-check and print it."
  (incf *checks*)
  (cond (actual (out "  ok  ~A" label))
        (t (incf *mismatches*)
           (out "  !!  ~A" label)))
  actual)

(defmacro section (title &body body)
  `(progn
     (out "~%== ~A" ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "!! section stopped on an error: ~A (~S)" c (type-of c))))
     (finish-output)))

(defun show (lines)
  (dolist (line lines) (out "  | ~A" (string-right-trim " " line))))

;;; The session on a pty -------------------------------------------------------

(defstruct session pty terminal after-change)

(defun write-start-file (stream stderr)
  "What the second Lisp loads. It knows none of the installed systems, so it is
told where this one found them."
  (let ((directories (remove-duplicates
                      (loop for name in (asdf:already-loaded-systems)
                            for directory = (ignore-errors (asdf:system-source-directory name))
                            when directory collect (uiop:native-namestring directory))
                      :test #'string=)))
    (with-standard-io-syntax
        (dolist (form `((asdf:initialize-source-registry
                         '(:source-registry ,@(loop for directory in directories
                                                    collect (list :directory directory))
                           :ignore-inherited-configuration))
                        (let ((*standard-output* (make-broadcast-stream))
                              (*error-output* (make-broadcast-stream)))
                          (asdf:load-system "harness-demos-tui-wake"))
                        (uiop:symbol-call "HARNESS-DEMOS-TUI-WAKE" "CHILD-MAIN" ,stderr)))
          (let ((*package* (find-package "KEYWORD")))
            (print form stream))))))

(defun call-with-crawler-command (stderr function)
  "Call FUNCTION with the command that starts the crawler in a second Lisp."
  (uiop:with-temporary-file (:stream stream :pathname file :type "lisp")
    (write-start-file stream stderr)
    :close-stream
    (funcall function (append (process:fresh-image-command)
                              (list "--non-interactive" "--eval" "(require :asdf)"
                                    "--load" (uiop:native-namestring file))))))

(defun screen (session)
  (coerce (getf (tp:terminal-snapshot (session-terminal session) :cells nil) :lines) 'list))

(defun on-screen-p (session text)
  (some (lambda (line) (search text line)) (screen session)))

(defun pump (session)
  "Hand on what the program wrote. → NIL when it is gone."
  (let ((octets (pty:pty-read (session-pty session) :timeout 0.02))
        (terminal (session-terminal session)))
    (when octets
      (when (plusp (length octets))
        (tp:terminal-feed terminal octets)
        (let ((replies (tp:terminal-take-replies terminal)))
          (when (plusp (length replies)) (pty:pty-write (session-pty session) replies)))
        (when (session-after-change session)
          (funcall (session-after-change session) terminal)))
      t)))

(defun wait-for (session text &key (timeout 120))
  (loop with deadline = (+ (get-internal-real-time) (* timeout internal-time-units-per-second))
        until (on-screen-p session text)
        do (unless (pump session)
             (error "The program ended before ~S was on the screen:~%~{~A~%~}" text (screen session)))
           (when (> (get-internal-real-time) deadline)
             (error "No ~S on the screen after ~D s:~%~{~A~%~}" text timeout (screen session)))))

(defun settle (session seconds)
  (loop with deadline = (+ (get-internal-real-time) (* seconds internal-time-units-per-second))
        while (and (< (get-internal-real-time) deadline) (pump session))))

(defun send-keys (session string)
  (pty:pty-write (session-pty session) (map '(vector (unsigned-byte 8)) #'char-code string)))

(defun play-crawler (session after-step crawls after-warning)
  (flet ((step-done (label) (funcall after-step label (session-terminal session))))
    ;; The first start may compile.
    (wait-for session "q quit" :timeout 400)
    (when crawls
      (step-done "p: the loop looks for results at its next poll")
      (send-keys session "p")
      (wait-for session "100/100")
      (step-done "w: every result wakes the loop")
      (send-keys session "w")
      (loop until (= 2 (count-if (lambda (line) (search "100/100" line)) (screen session)))
            do (unless (pump session) (error "The program ended early.")))
      (step-done "Both done"))
    (send-keys session "e")
    (wait-for session after-warning)
    (settle session 1)
    (step-done "e: a library writes a warning to standard error")
    (send-keys session "q")
    (loop while (pump session))
    (step-done "q: the shell's screen again")
    (values (pty:pty-wait (session-pty session) :timeout 20))))

(defun crawler-session (stderr after-step &key after-change crawls
                                            (after-warning "library calls: 1"))
  "Play one session. AFTER-STEP is called with a label and the terminal,
AFTER-CHANGE with the terminal whenever the program wrote something.
AFTER-WARNING: the text that shows the library has written. → its exit code."
  (tp:with-terminal (terminal :cols 64 :rows 12)
    (call-with-crawler-command
     stderr
     (lambda (command)
       (pty:with-pty (pty command :cols 64 :rows 12)
         (play-crawler (make-session :pty pty :terminal terminal :after-change after-change)
                       after-step crawls after-warning))))))

(defun crawl-seconds-on (lines label)
  "The time that the row LABEL shows."
  (let* ((line (find-if (lambda (line) (search label line)) lines))
         (end (search " s" line :from-end t))
         (start (1+ (position #\Space line :end end :from-end t))))
    (with-standard-io-syntax (let ((*read-eval* nil)) (read-from-string line t nil :start start :end end)))))

;;; Sections -------------------------------------------------------------------

(defun demo-pty ()
  (uiop:with-temporary-file (:pathname file)
    (uiop:delete-file-if-exists file)
    (let* ((steps '())
           (path (uiop:native-namestring file))
           (code (crawler-session path
                                  (lambda (label terminal)
                                    (push (cons label (coerce (getf (tp:terminal-snapshot terminal :cells nil) :lines)
                                                              'list))
                                          steps))
                                  :crawls t)))
      (flet ((step-screen (prefix)
               (cdr (find-if (lambda (step) (eql 0 (search prefix (car step)))) steps))))
        (loop for (label . lines) in (reverse steps)
              do (out "~%  ~A" label)
                 (show lines))
        (out "")
        (let ((polling (crawl-seconds-on (step-screen "Both") "polling"))
              (waking (crawl-seconds-on (step-screen "Both") "waking")))
          (out "  per page: ~,1F ms polling, ~,1F ms waking" (* 10 polling) (* 10 waking))
          (check (< (* 3 waking) polling) "waking is at least three times as fast"))
        (check (notany (lambda (line) (search "libthumb" line)) (step-screen "e:"))
               "the library's warning is not on the screen")
        (let ((text (uiop:read-file-string file)))
          (out "  in the file: ~A" (string-trim '(#\Space #\Return #\Newline) text))
          (check (search "libthumb: warning" text) "but in the file"))
        (check (some (lambda (line) (search "terminal-size: 64 x 12" line)) (step-screen "q:"))
               "terminal-size, asked before the program took the terminal")
        (check (eql 0 code) "the program ended with code 0")))))

(defun demo-without ()
  (uiop:with-temporary-file (:pathname file)
    (crawler-session
     ;; FILE is a file, so nothing can be made below it.
     (format nil "~A/stderr.log" (uiop:native-namestring file))
     (lambda (label terminal)
       (when (eql 0 (search "e:" label))
         (let ((lines (coerce (getf (tp:terminal-snapshot terminal :cells nil) :lines) 'list)))
           (show lines)
           (check (some (lambda (line) (search "no log for stderr" line)) lines)
                  "the program was told, and went on")
           (check (some (lambda (line) (search "libthumb" line)) lines)
                  "without the file the warning lands on the screen and spoils it"))))
     :after-warning "libthumb")))

(defun demo-headless ()
  (let* ((crawler (make-instance 'crawler))
         (tui (headless:make-headless-tui crawler :cols 64 :rows 12)))
    (headless:tui-type tui "w")
    (headless:tui-wait-for tui "100/100" :timeout 30)
    (headless:tui-type tui "q")
    (headless:tui-result tui)
    (headless:tui-stop tui)
    (let ((seconds (crawl-seconds (crawler-waking crawler))))
      (out "  100 pages in ~,2F s" seconds)
      (check (< seconds 2.5) "no page waited for a poll of 50 ms"))))

(defun demo-size ()
  (multiple-value-bind (cols rows) (tty:terminal-size)
    (out "  this process: ~:[no terminal, so NIL~;~:*~D x ~D~]" cols rows)))

;;; 5. OPEN-HEADLESS-TUI: the terminal is there first, and this thread runs the loop.

(defclass fragile-crawler (crawler) ()
  (:documentation "A crawler with a defect: it fails on the first key."))

(defmethod tui:tui-update :before ((crawler fragile-crawler) model (message tui:key-message))
  (declare (ignore model message))
  (error "the crawler cannot read a key"))

(defun run-here (crawler tui)
  "The loop of CRAWLER on TUI's terminal, on this thread. → the final model."
  (tui:run-tui crawler :backend (headless:headless-tui-backend tui) :alt-screen nil))

(defun demo-own-loop ()
  (let* ((crawler (make-instance 'crawler))
         (tui (headless:open-headless-tui :cols 64 :rows 12))
         (person (bt2:make-thread
                  (lambda ()
                    (headless:tui-type tui "w")
                    (prog1 (headless:tui-wait-for tui "100/100" :timeout 30)
                      ;; no quit key: the terminal goes away
                      (headless:tui-hang-up tui)))
                  :name "person")))
    (let ((model (run-here crawler tui)))
      (show (headless:tui-screen tui))
      (check (bt2:join-thread person) "the keys came from another thread, the loop ran on this one")
      (check model "the end of the input ended the loop, and the model is its value")
      (check (not (headless:tui-running-p tui)) "the terminal knows that the loop is over")))
  (let ((tui (headless:open-headless-tui :cols 64 :rows 12)))
    (headless:tui-type tui "w")         ; before the loop: kept for it
    (check (handler-case (progn (run-here (make-instance 'fragile-crawler) tui) nil)
             (simple-error (condition) (out "  condition: ~A" condition) t))
           "an error of the program reaches the caller of the loop")))

(defun run-demos ()
  "Print the tour. Returns T when every check held and no section failed."
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (section "1. Background results on a real pty; a library's warning goes to a file" (demo-pty))
  (section "2. A file that does not open: TTY-STDERR-ERROR, answered by CONTINUE" (demo-without))
  (section "3. The same program on the headless backend" (demo-headless))
  (section "4. TERMINAL-SIZE without a backend" (demo-size))
  (section "5. A loop of the caller's own on the headless terminal" (demo-own-loop))
  (out "~%~D checks, ~D failed; ~D section~:P stopped." *checks* *mismatches*
       (length *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
