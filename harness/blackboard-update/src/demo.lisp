(in-package #:harness-demos-blackboard-update)

;;; A board shared by a person and agents. Every step below is one
;;; UPDATE-SECTIONS: several sections read and written as one.

(defun take-task (board worker)
  "Move the next task from :QUEUE to :RUNNING for WORKER; NIL when none is left."
  (bb:update-sections
   board
   (lambda (update)
     (let ((queue (bb:read-section update :queue)))
       (when queue
         (bb:write-section update :queue (rest queue))
         (bb:write-section update :running (cons (first queue) worker)
                           :merge-fn (lambda (old new) (cons new old)))
         (first queue))))))

(defun demo-workers-share-a-queue ()
  (format t "~&== Four workers take tasks from one queue ==~%")
  (let* ((board (bb:make-blackboard))
         (tasks (loop for i from 1 to 200 collect i))
         (seen-totals nil))
    (bb:write-section board :queue tasks)
    (bb:write-section board :running nil)
    ;; The watcher's context is the state one update committed: the two
    ;; sections always add up.
    (bb:watch board :id 'audit :requires '(:queue :running)
                    :handler (lambda (b ksar)
                               (declare (ignore b))
                               (let ((context (bb:ksar-context ksar)))
                                 (pushnew (+ (length (cdr (assoc :queue context)))
                                             (length (cdr (assoc :running context))))
                                          seen-totals))))
    (bb:run-scheduler board :until-empty t)
    (let ((threads (loop for worker in '(:ada :bob :cy :dee)
                         collect (let ((worker worker))
                                   (stack-concurrency:make-thread
                                    (lambda () (loop while (take-task board worker)))
                                    :name (string worker))))))
      (mapc #'stack-concurrency:join-thread threads))
    (bb:run-scheduler board :until-empty t)
    (let* ((running (bb:read-section board :running))
           (taken (sort (mapcar #'car running) #'<)))
      (assert (equal tasks taken))
      (assert (equal '(200) seen-totals))
      (format t "tasks taken: ~D, each once: ~A~%" (length taken) (equal tasks taken))
      (format t "queue left: ~D~%" (length (bb:read-section board :queue)))
      (format t "queue + running in every watcher context: ~{~D~^, ~}~%" seen-totals))))

(defun demo-failed-update-changes-nothing ()
  (format t "~&== An update that fails changes nothing ==~%")
  (let ((board (bb:make-blackboard)))
    (bb:write-section board :balance 100)
    (bb:write-section board :ledger '(:opened))
    (handler-case
        (bb:update-sections
         board
         (lambda (update)
           (bb:write-section update :ledger '(:withdraw 150) :merge-fn #'append)
           (let ((balance (- (bb:read-section update :balance) 150)))
             (when (minusp balance)
               (error "balance would be ~D" balance))
             (bb:write-section update :balance balance))))
      (error (c)
        (format t "update refused by its own check: ~A~%" c)))
    (assert (equal '(:opened) (bb:read-section board :ledger)))
    (format t "balance ~D, ledger ~S~%"
            (bb:read-section board :balance) (bb:read-section board :ledger))))

(defvar *member* :owner
  "Who is writing, for the gate below.")

(defun key-namespace (key)
  (let ((name (symbol-name key)))
    (subseq name 0 (or (position #\/ name) (length name)))))

(defun gate (board changes)
  "Only the owner writes :SPACE/... sections."
  (declare (ignore board))
  (let ((refused (remove-if-not (lambda (change)
                                  (string= "SPACE" (key-namespace (bb:section-change-key change))))
                                changes)))
    (when (and refused (not (eq *member* :owner)))
      (error 'bb:section-write-refused
             :changes refused
             :message (format nil "~(~A~) may not write the space's own sections" *member*)))))

(defun demo-write-gate ()
  (format t "~&== A gate sees every write before it commits ==~%")
  (let ((board (bb:make-blackboard)))
    (bb:add-section-write-interceptor board :gate #'gate)
    (bb:add-section-write-interceptor
     board :log
     (lambda (b changes)
       (declare (ignore b))
       (format t "  ~(~A~) commits:~{ ~A~}~%" *member*
               (mapcar (lambda (change)
                         (format nil "~(~A~) ~S" (bb:section-change-kind change)
                                 (bb:section-change-key change)))
                       changes))))
    (format t "interceptors: ~S~%" (bb:list-section-write-interceptors board))
    (bb:write-section board :space/manifest "v1")
    (let ((*member* :agent))
      (bb:write-section board :agent/notes "reading the manifest")
      (handler-case
          (bb:update-sections board
                              (lambda (update)
                                (bb:write-section update :agent/notes "rewrote the manifest")
                                (bb:write-section update :space/manifest "v2")))
        (bb:section-write-refused (c)
          (format t "refused: ~A~%" c)))
      (handler-case (bb:remove-section board :space/manifest)
        (bb:section-write-refused (c)
          (format t "refused: ~A~%" c))))
    (assert (equal "v1" (bb:read-section board :space/manifest)))
    (assert (equal "reading the manifest" (bb:read-section board :agent/notes)))
    (format t "manifest ~S, notes ~S~%"
            (bb:read-section board :space/manifest) (bb:read-section board :agent/notes))))

(defun demo-merge-is-one-update ()
  (format t "~&== A workspace merges as one update ==~%")
  (let* ((board (bb:make-blackboard))
         (fires nil))
    (bb:write-section board :plan "draft")
    (bb:write-section board :scratch "old notes")
    (bb:watch board :id 'review :requires '(:plan :result)
                    :handler (lambda (b ksar)
                               (declare (ignore b))
                               (push (bb:ksar-context ksar) fires)))
    (let* ((workspace (bb:fork-workspace board "agent-1"))
           (child (bb:workspace-blackboard workspace)))
      (bb:write-section child :plan "final")
      (bb:write-section child :result 42)
      (bb:remove-section child :scratch)
      ;; Meanwhile the person edits the plan on the shared board.
      (bb:write-section board :plan "draft, reviewed")
      ;; The failure path: the conflict is a condition; the handler runs
      ;; outside the board's lock, reads the board and answers with USE-VALUE.
      (handler-bind ((bb:workspace-merge-conflict
                       (lambda (c)
                         (format t "  conflict: ~A~%" c)
                         (bb:invoke-use-value
                          (format nil "~A + ~A"
                                  (bb:read-section board :plan)
                                  (bb:workspace-merge-conflict-child-value c))
                          c))))
        (bb:merge-workspace workspace :strategy :fail-on-conflict))
      (bb:run-scheduler board :until-empty t)
      (progn
        (assert (= 1 (length fires)))
        (format t "review fired ~D time, with ~S~%" (length fires) (first fires)))
      (assert (not (bb:section-bound-p board :scratch)))
      (format t "plan ~S, result ~S, scratch bound: ~A, workspace ~(~A~)~%"
              (bb:read-section board :plan) (bb:read-section board :result)
              (bb:section-bound-p board :scratch) (bb:workspace-status workspace)))))

(defun run-demos ()
  (demo-workers-share-a-queue)
  (demo-failed-update-changes-nothing)
  (demo-write-gate)
  (demo-merge-is-one-update)
  t)
