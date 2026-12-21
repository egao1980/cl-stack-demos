(in-package #:harness-demos-agent-root)

;;; Demos 3 and 4 (agent-tools#29): an in-root link that points somewhere else
;;; after the permission check. They run on cl-stack-pathlib's memory
;;; filesystem, so they behave the same on every OS (local symlinks need the
;;; race-free walk: SBCL on macOS or Linux).

(define-condition write-not-allowed (error)
  ((path :initarg :path :reader write-not-allowed-path))
  (:report (lambda (c s)
             (format s "policy: no writes to ~a" (write-not-allowed-path c))))
  (:documentation "What the demo's :check signals to refuse a write."))

(defun call-with-link-tree (fn)
  "Call FN with ROOT, a memory directory /work holding a.txt, b.txt and the
in-root link ln -> a.txt."
  (p:with-filesystem ((p:make-memory-filesystem))
    (p:mkdir "/work" :parents t)
    (let ((root (p:ensure-path "/work" :directory t)))
      (p:write-text (p:join root "a.txt") "alpha-content")
      (p:write-text (p:join root "b.txt") "bravo-content")
      (p:create-symlink (p:join root "ln") (p:join root "a.txt"))
      (funcall fn root))))

(defun tree-state (root)
  "The entries of ROOT (with a link's target) and the two files' text."
  (say "   tree: ~{~a~^, ~}"
       (sort (mapcar (lambda (e)
                       (if (eq (cdr e) :symlink)
                           (format nil "~a -> ~a" (car e)
                                   (p:name (p:read-symlink (p:join root (car e)))))
                           (car e)))
                     (p:iterdir-beneath root "."))
             #'string<))
  (say "   a.txt = ~s, b.txt = ~s"
       (p:read-text (p:join root "a.txt")) (p:read-text (p:join root "b.txt"))))

(defun demo-write-check ()
  (banner "Demo 3: cl-stack-pathlib 0.18.0, write-text-beneath :check")
  (call-with-link-tree
   (lambda (root)
     (flet ((policy (rel)
              (say "   check sees ~s" rel)
              (when (eql 0 (search "new/" rel))
                (restart-case (error 'write-not-allowed :path rel)
                  (continue ()
                    :report "Write anyway."
                    nil)))))
       (say "-- write ln: the check gets the file the write reaches, not the name")
       (outcome (lambda () (p:write-text-beneath root "ln" "alpha-v2" :check #'policy)))
       (tree-state root)
       (say "-- write new/dir/f.txt; the check refuses: no file, no new directory")
       (outcome (lambda () (p:write-text-beneath root "new/dir/f.txt" "x" :check #'policy)))
       (say "   new/ exists: ~s" (p:exists-p (p:join root "new")))
       (say "-- the same write, a handler takes the check's CONTINUE restart")
       (outcome (lambda ()
                  (handler-bind ((write-not-allowed
                                   (lambda (c)
                                     (say "   signalled: ~a" c)
                                     (say "   restarts: ~{~a~^, ~}"
                                          (mapcar #'restart-name (compute-restarts c)))
                                     (continue c))))
                    (p:write-text-beneath root "new/dir/f.txt" "x" :check #'policy))))
       (say "   new/dir/f.txt = ~s" (p:read-text (p:join root "new/dir/f.txt")))))))

;;; Demo 4: an agent run with a scripted model.

(defmacro with-agent-loop (&body body)
  "Bind a libuv event backend and loop, as run-ai-agent needs."
  `(let* ((eb (event-backend-libuv:make-libuv-backend))
          (el (ev:make-event-loop eb)))
     (ev:with-event-backend (eb)
       (ev:with-event-loop-var (el)
         ,@body))))

(defun json-args (&rest kv)
  "JSON object string from alternating keys and values (what a model sends)."
  (let ((h (make-hash-table :test #'equal)))
    (loop for (k v) on kv by #'cddr do (setf (gethash k h) v))
    (json:encode h)))

(defun scripted-backend (steps)
  "Mock model: each generate answers the next of STEPS, a tool call
(name . json-arguments) or a string (the final reply)."
  (let ((n 0))
    (llm:make-mock-llm-backend
     :handler (lambda (b turns &key &allow-other-keys)
                (declare (ignore b turns))
                (let ((step (nth (min n (1- (length steps))) steps)))
                  (incf n)
                  (if (stringp step)
                      (llm:make-llm-response
                       :parts (list (llm:make-llm-text-part :text step))
                       :finish-reason :stop)
                      (llm:make-llm-response
                       :parts (list (llm:make-llm-tool-call-part
                                     :id (format nil "c~d" n)
                                     :name (car step) :arguments (cdr step)))
                       :finish-reason :tool-use)))))))

(defparameter *rules*
  (list (a:make-permission-rule "*" "*" :allow)
        (a:make-permission-rule "*" "path:b.txt" :deny
                                :feedback "b.txt is off limits."))
  "Everything is allowed but b.txt.")

(defun retarget (root)
  "Point ROOT/ln at b.txt instead of a.txt."
  (p:unlink (p:join root "ln"))
  (p:create-symlink (p:join root "ln") (p:join root "b.txt")))

(defun call-with-retarget (root fn)
  "Call FN with agent-tools' access hook retargeting ln to b.txt the first
time a tool resolves ln: after the permission check, before the read or
write. Set, not bound: in a run the tool body runs on a worker thread."
  (let ((old at:*file-tool-access-hook*))
    (setf at:*file-tool-access-hook*
          (let ((done nil))
            (lambda (tools rel)
              (declare (ignore tools))
              (when (and (not done) (string= rel "ln"))
                (setf done t)
                (retarget root)))))
    (unwind-protect (funcall fn)
      (setf at:*file-tool-access-hook* old))))

(defun run-calls (tools calls)
  "Run an agent whose model makes CALLS ((name . json) …) one per step, then
print each invocation: what the permission check saw and the result."
  (let ((run (a:run-ai-agent
              (a:make-ai-agent :name "coder"
                               :backend (scripted-backend (append calls (list "done")))
                               :tools (list tools)
                               :permissions *rules*)
              "go")))
    (dolist (inv (a:agent-run-invocations run))
      (say "   ~a ~a" (a:agent-invocation-name inv) (a:agent-invocation-arguments inv))
      (say "     permission resources: ~s" (a:agent-invocation-permission-resources inv))
      (say "     ~(~a~): ~a" (a:agent-invocation-status inv)
           (substitute #\Space #\Newline
                       (let ((r (a:agent-invocation-result inv)))
                         (if (stringp r) r (princ-to-string r))))))
    run))

(defun demo-agent-relink ()
  (banner "Demo 4: agent-tools 0.7.0 + ai-agent-protocol 0.24.0, a link retargeted after the permission check")
  (say "rules: (\"*\" \"*\" :allow), (\"*\" \"path:b.txt\" :deny)")
  (with-agent-loop
    (call-with-link-tree
     (lambda (root)
       (let ((tools (at:make-file-tools :root root)))
         (tree-state root)
         (say "-- read ln and read b.txt, nothing retargeted")
         (run-calls tools (list (cons "read" (json-args "file_path" "ln"))
                                (cons "read" (json-args "file_path" "b.txt"))))
         (say "-- read ln, then the model retries; ln is retargeted to b.txt after the first check allowed ln and a.txt")
         (call-with-retarget root (lambda ()
                                    (run-calls tools (list (cons "read" (json-args "file_path" "ln"))
                                                           (cons "read" (json-args "file_path" "ln"))))))
         (tree-state root)
         (p:unlink (p:join root "ln"))
         (p:create-symlink (p:join root "ln") (p:join root "a.txt"))
         (say "-- write ln \"pwned\"; the same retarget")
         (call-with-retarget root (lambda ()
                                    (run-calls tools (list (cons "write" (json-args "file_path" "ln" "content" "pwned"))))))
         (tree-state root)
         (say "-- the condition behind those results: agent-tools:path-changed-error, a tool-input-error")
         (outcome (lambda ()
                    (handler-case (error 'at:path-changed-error :checked "a.txt" :reached "b.txt")
                      (at:path-changed-error (c)
                        (values (type-of c) (at:path-changed-error-checked c)
                                (at:path-changed-error-reached c)
                                (typep c 'a:tool-input-error)))))))))))
