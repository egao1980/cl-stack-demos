(in-package #:harness-demos-blackboard-remote)

;;; The process that owns the board. The other process starts it as a child and
;;; talks MCP with it over stdin and stdout.

(defun process-id ()
  #+sbcl (sb-posix:getpid)
  #-sbcl 0)

(defun member-may (operation key)
  "What the other process may do; :PERMIT or nothing."
  (flet ((namespace-p (prefix)
           (eql 0 (search prefix (symbol-name key)))))
    (case operation
      (:list :permit)
      (:read (unless (namespace-p "SECRET/") :permit))
      ((:write :remove)
       (when (or (member key '(:plan :tasks)) (namespace-p "MEMBER/"))
         :permit)))))

(defun plan-is-text (board changes)
  "The board's own gate, for local and remote writes: a plan is a string."
  (declare (ignore board))
  (dolist (change changes)
    (when (and (eq :plan (section-change-key change))
               (eq :write (section-change-kind change))
               (not (stringp (section-change-value change))))
      (error 'section-write-refused :changes (list change)
                                    :message "a plan is a string"))))

(defun review-plan (board ksar)
  "An expert of the owner: reacts to a plan, whoever wrote it."
  (declare (ignore ksar))
  (let ((plan (read-section board :plan)))
    (write-section board :review (list :words (1+ (count #\Space plan))
                                       :by-process (process-id)))))

(defun make-owned-board ()
  (let ((board (make-blackboard)))
    (add-section-write-interceptor board 'plan-is-text #'plan-is-text)
    (watch board :id 'review :requires '(:plan) :handler #'review-plan)
    (update-sections board `((:write :space/owner (:process ,(process-id)))
                             (:write :secret/token "xyzzy-4711")
                             (:write :tasks ("read the brief"))))
    board))

(defun serve-owner ()
  "Own a board and serve it until the other process closes the connection."
  (let ((board (make-owned-board))
        (server (make-instance 'mcp:mcp-server :name "board-owner"
                                               :version "0.1.0")))
    (mcp:register-tool server
                       (wire-mcp:section-tool board :decide #'member-may))
    (stdio:use-stdio-mcp-backend)
    (start-scheduler board)
    (unwind-protect (mcp:mcp-serve server)
      (stop-scheduler board))))
