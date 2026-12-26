(in-package #:harness-demos-agent-runs)

(defmacro with-loop (&body body)
  `(let* ((backend (event-backend-libuv:make-libuv-backend))
          (loop (event-protocol:make-event-loop backend)))
     (unwind-protect
          (event-protocol:with-event-backend (backend)
            (event-protocol:with-event-loop-var (loop)
              ,@body))
       (event-protocol:close-event-loop backend loop))))

(defun heading (text)
  (format t "~2&== ~a ==~2%" text))

;;; A scripted model: it drops the first request, calls a tool that fails, then
;;; answers.

(defun reply (&rest parts)
  (make-llm-response :finish-reason (if (llm-text-part-p (first parts)) :stop :tool-use)
                     :parts parts))

(defun scripted-model (&rest steps)
  (make-mock-llm-backend
   :handler (lambda (backend turns &key &allow-other-keys)
              (declare (ignore backend turns))
              (let ((step (pop steps)))
                (if (functionp step) (funcall step) step)))))

(defun save-tool ()
  (make-function-tool :name "save" :description "Save a value"
                      :handler (lambda (arguments)
                                 (error "The disk is full: ~a" arguments))))

(defun demo-agent ()
  (make-ai-agent
   :name "clerk" :session "conversation-7"
   :backend (scripted-model
             (lambda () (error 'llm-transport-error :kind :reset))
             (reply (make-llm-tool-call-part :id "call-1" :name "save"
                                             :arguments "{\"password\":\"hunter2\"}"))
             (reply (make-llm-text-part :text "I could not save it.")))
   :tools (list (save-tool))
   :settings (make-agent-settings
              :timeout 10
              :extra (list :retry-policy (make-retry-policy :base-delay 0 :max-delay 0)))))

;;; --- the log ---

(defun without-timestamp (line)
  (subseq line (1+ (or (position #\Space line) -1))))

(defun call-with-log (level thunk)
  "Call THUNK, then print the log lines from LEVEL up that it wrote."
  (let ((out (make-string-output-stream)))
    (let ((stack-log:*log-backend* (stack-log:make-stream-log-backend :stream out))
          (stack-log:*log-level* level))
      (funcall thunk))
    (with-input-from-string (in (get-output-stream-string out))
      (loop for line = (read-line in nil)
            while line
            do (format t "  ~a~%" (without-timestamp line))))))

(defun demo-log ()
  (heading "Log lines of a run (a dropped request, a tool that fails)")
  (with-loop
    (call-with-log :info (lambda () (run-ai-agent (demo-agent) "Save my password"))))
  (format t "~&The tool's arguments and its error text are not in the log.~%")
  (heading "The same run at level :warn")
  (with-loop
    (call-with-log :warn (lambda () (run-ai-agent (demo-agent) "Save my password")))))

;;; --- the event kinds ---

(defun demo-event-kinds ()
  (heading "Every kind of event a run can report, and how often this run did")
  (let ((seen '()))
    (with-loop
      (call-with-log :error
                     (lambda ()
                       (run-ai-agent (demo-agent) "Save my password"
                                     :on-event (lambda (kind payload)
                                                 (declare (ignore payload))
                                                 (push kind seen))))))
    (dolist (kind (agent-event-kinds))
      (format t "  ~22s ~2d  ~a~%" kind (count kind seen)
              (agent-event-kind-documentation kind)))))

;;; --- an observer for one kind ---

(defvar *retries* '())

(defmethod observe-agent-run (run (kind (eql :retry)) payload)
  (declare (ignore run))
  (push (getf payload :reason) *retries*))

(defun demo-observer ()
  (heading "An observer method for one kind")
  (setf *retries* '())
  (with-loop
    (call-with-log :error (lambda () (run-ai-agent (demo-agent) "Save my password"))))
  (format t "  (defmethod observe-agent-run (run (kind (eql :retry)) payload) ...)~%")
  (format t "  retries seen: ~s~%" *retries*))

(defun run-demos ()
  (format t "ai-agent-protocol ~a, log-protocol ~a~%"
          (asdf:component-version (asdf:find-system "ai-agent-protocol"))
          (asdf:component-version (asdf:find-system "log-protocol")))
  (demo-log)
  (demo-event-kinds)
  (demo-observer)
  (terpri))
