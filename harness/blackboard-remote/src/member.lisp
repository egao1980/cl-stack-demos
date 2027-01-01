(in-package #:harness-demos-blackboard-remote)

;;; The other process: a member that works on the owner's board.

(defvar *checks* '()
  "(claim . ok) of every CHECK, newest first.")

(defun banner (title)
  (format t "~&~%== ~A~%" title))

(defun say (control &rest arguments)
  (format t "~&   ~?~%" control arguments))

(defun check (claim ok)
  (push (cons claim ok) *checks*)
  (format t "~&   [~:[FAIL~;ok~]] ~A~%" ok claim)
  ok)

(defun registry-text ()
  "CL_SOURCE_REGISTRY for the child: the directories of what is loaded here."
  (with-standard-io-syntax
    (let ((*print-readably* nil))
      (prin1-to-string
       `(:source-registry
         ,@(mapcar (lambda (directory)
                     (list :directory (uiop:native-namestring directory)))
                   (remove-duplicates
                    (loop for name in (asdf:already-loaded-systems)
                          for directory = (asdf:system-source-directory name)
                          when directory collect directory)
                    :test #'equal))
         :ignore-inherited-configuration)))))

(defun start-owner ()
  "Start the owner's process. Returns an MCP client connected to it."
  (stdio:use-stdio-mcp-backend)
  (mcp:mcp-connect
   :command (list #+sbcl (uiop:native-namestring sb-ext:*runtime-pathname*) #-sbcl "sbcl"
                  "--noinform" "--non-interactive" "--no-sysinit" "--no-userinit"
                  "--eval" "(require \"asdf\")"
                  "--eval" "(let ((*standard-output* *error-output*)) (asdf:load-system \"harness-demos-blackboard-remote\"))"
                  "--eval" "(harness-demos-blackboard-remote:serve-owner)")
   :env (list (cons "CL_SOURCE_REGISTRY" (registry-text)))
   :error-output (uiop:native-namestring
                  (uiop:merge-pathnames* "blackboard-remote-owner.log"
                                         (uiop:temporary-directory)))
   :probe t))

(defun wait-for-section (board key &key (seconds 10))
  "The value of KEY once it is bound: the owner's expert writes it."
  (loop repeat (* 20 seconds)
        when (section-bound-p board key)
          return (read-section board key)
        do (sleep 1/20)))

(defun add-task (board task)
  "Plain blackboard-protocol code; BOARD may be local or remote."
  (write-section board :tasks
                 (append (read-section board :tasks) (list task)))
  (update-sections board `((:write :member/last ,task)
                           (:write :member/state :busy)))
  (read-section board :tasks))

(defun section-two-processes (board)
  (banner "1. Two processes, one board")
  (let ((owner (getf (read-section board :space/owner) :process)))
    (check "the board's owner is another process"
           (and (integerp owner) (/= owner (process-id)))))
  (say "sections: ~{~S~^ ~}" (list-sections board))
  (let ((local (make-blackboard)))
    (write-section local :tasks '("read the brief"))
    (let ((here (add-task local "write the demo"))
          (there (add-task board "write the demo")))
      (say "ADD-TASK on a local board:  ~S" here)
      (say "ADD-TASK on the remote one: ~S" there)
      (check "the same function gives the same result on both"
             (equal here there)))))

(defun section-expert (board)
  (banner "2. An expert in the owner's process answers a write from here")
  (write-section board :plan "ship the remote board today")
  (let ((review (wait-for-section board :review)))
    (say ":review has ~D words" (getf review :words))
    (check "the review was written by the owner's process"
           (eql (getf review :by-process)
                (getf (read-section board :space/owner) :process)))))

(defun section-gate (board)
  (banner "3. The owner decides each request")
  (check "the list does not show :secret/token"
         (not (member :secret/token (list-sections board))))
  (let ((answers (loop for key in '(:secret/token :secret/nothing)
                       collect (handler-bind
                                   ((wire:wire-refused
                                      (lambda (c)
                                        (say "~A" c)
                                        (use-value :refused c))))
                                 (read-section board key)))))
    (check "a bound and an unbound secret are refused alike (USE-VALUE goes on)"
           (equal '(:refused :refused) answers)))
  (let ((before (read-section board :plan)))
    (handler-case
        (update-sections board '((:write :plan "take over")
                                 (:write :space/owner :me)
                                 (:remove :tasks)))
      (section-write-refused (c)
        (say "~A" c)
        (check "the refused change is named"
               (equal '(:space/owner)
                      (mapcar #'section-change-key
                              (section-write-refused-changes c))))))
    (check "nothing of the refused update was written"
           (and (equal before (read-section board :plan))
                (section-bound-p board :tasks))))
  (handler-case (write-section board :plan 42)
    (section-write-refused (c)
      (say "~A" c)
      (check "the board's own gate holds for a remote write too"
             (stringp (read-section board :plan))))))

(defun section-unsupported (board)
  (banner "4. What a remote board cannot do")
  (flet ((refused-p (thunk)
           (handler-case (progn (funcall thunk) nil)
             (wire:wire-unsupported (c) (say "~A" c) t))))
    (check "a function is not sent"
           (refused-p (lambda () (update-sections board (lambda (u) u)))))
    (check "no watcher on a board elsewhere"
           (refused-p (lambda ()
                        (watch board :id 'x :requires '(:plan)
                                     :handler #'list))))))

(defun section-raw (client)
  (banner "5. The same tool for any MCP client")
  (flet ((call (&rest arguments)
           (let ((result (mcp:call-tool client "sections"
                                        (apply #'mcp:json-object arguments))))
             (say "~{~A~^ ~}~%      ~:[~;error: ~]~A"
                  (loop for (nil value) on arguments by #'cddr collect value)
                  (eq t (gethash "isError" result))
                  (substitute #\Space #\Newline
                              (gethash "text" (elt (gethash "content" result) 0))))
             result)))
    (call "op" "list")
    (call "op" "read" "key" "tasks")
    (call "op" "write" "key" "plan" "value" "\"from a plain client\"")
    (let ((result (call "op" "write" "key" "plan" "value" "#.(uiop:quit)")))
      (check "text is read, never evaluated" (eq t (gethash "isError" result))))
    (call "op" "read" "key" "secret/token")))

(defun run-demos ()
  "Run every section; T when every check passed."
  (setf *checks* '())
  (let ((client (start-owner)))
    (unwind-protect
         (let ((board (wire-mcp:make-remote-blackboard client :timeout 60)))
           (section-two-processes board)
           (section-expert board)
           (section-gate board)
           (section-unsupported board)
           (section-raw client))
      (stdio:close-stdio-mcp-client client)))
  (let ((failed (count nil *checks* :key #'cdr)))
    (format t "~&~%~D checks, ~D failed~%" (length *checks*) failed)
    (zerop failed)))
