;;;; blackboard-journal (egao1980/blackboard-journal#3, #5): the journal of a
;;;; board is written inside the board's lock, one event per update, so a
;;;; replay gives the board memory had; a snapshot is one more event, and a
;;;; replay starts from the newest one.

(in-package #:harness-demos-blackboard-journal)

;;; Output and checks

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")

(defun out (control &rest args)
  (format t "~&~?~%" control args))

(defun banner (title)
  (out "~%== ~a" title))

(defun check (actual expected label)
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (equal actual expected)
    (incf *mismatches*)
    (out "  MISMATCH ~a: got ~s, expected ~s" label actual expected))
  actual)

(defun board-steps (board)
  "The journaled steps of BOARD, oldest first, as (name result)."
  (loop for event in (task:journal-events (bbj:board-journal board)
                                          (bbj:board-journal-task board))
        when (typep event 'task:step-completed)
          collect (list (task:step-name event) (task:step-result event))))

(defun sections (board)
  (sort (mapcar (lambda (key) (cons key (bb:read-section board key)))
                (bb:list-sections board))
        #'string< :key (lambda (pair) (string (car pair)))))

(defun show-steps (steps)
  (loop for (name result) in steps
        do (out "    ~a ~s" name result)))

;;; 1. Several writers

(defun demo-writers ()
  (banner "1. Eight threads add to one section; the journal has their order")
  (let* ((journal (task:make-in-memory-journal))
         (board (bbj:make-journaled-blackboard :journal journal
                                               :task-id "writers"))
         (threads 8)
         (writes 200))
    (bb:write-section board :count 0)
    (mapc #'conc:join-thread
          (loop for n below threads
                collect (conc:make-thread
                         (lambda ()
                           (dotimes (i writes)
                             (bb:write-section board :count 1 :merge-fn #'+)))
                         :name (format nil "writer-~d" n))))
    (let* ((total (* threads writes))
           (journaled (mapcar (lambda (step) (getf (second step) :value))
                              (board-steps board)))
           (replayed (bbj:replay-blackboard journal :task-id "writers")))
      (out "  in memory:          :count = ~d" (bb:read-section board :count))
      (out "  journal events:     ~d, values 0 to ~d in order: ~a"
           (length journaled) total
           (if (equal journaled (loop for n from 0 to total collect n))
               "yes" "NO"))
      (out "  replayed:           :count = ~d" (bb:read-section replayed :count))
      (check (bb:read-section board :count) total "memory count")
      (check journaled (loop for n from 0 to total collect n) "journal order")
      (check (bb:read-section replayed :count) total "replayed count"))))

;;; 2. One update, one event

(defun demo-update ()
  (banner "2. A direct update-sections is one event")
  (let* ((journal (task:make-in-memory-journal))
         (board (bbj:make-journaled-blackboard :journal journal
                                               :task-id "update")))
    (bb:write-section board :stock 5)
    (bb:write-section board :reserved-for "nobody")
    (let ((before (length (board-steps board))))
      (bb:update-sections
       board
       (lambda (update)
         (bb:write-section update :stock (1- (bb:read-section update :stock)))
         (bb:write-section update :order '(:item "lamp" :for "ada"))
         (bb:remove-section update :reserved-for)))
      (let ((added (nthcdr before (board-steps board))))
        (out "  take one from stock, write the order, drop the reservation:")
        (show-steps added)
        (check (length added) 1 "events for one update")))
    (bb:update-sections board (lambda (update) (bb:read-section update :stock)))
    (out "  a read-only update adds no event: ~d events"
         (check (length (board-steps board)) 3 "events after a read"))
    (let ((replayed (bbj:replay-blackboard journal :task-id "update")))
      (out "  replayed: ~s" (sections replayed))
      (check (sections replayed) (sections board) "replayed update"))))

;;; 3. A merge answered by a restart

(defun demo-merge ()
  (banner "3. A merge conflict answered with use-parent replays as answered")
  (let* ((journal (task:make-in-memory-journal))
         (board (bbj:make-journaled-blackboard :journal journal
                                               :task-id "merge")))
    (bb:write-section board :title "Draft")
    (let* ((workspace (bb:fork-workspace board "edit"))
           (child (bb:workspace-blackboard workspace)))
      (bb:write-section child :title "Draft, edited in the workspace")
      (bb:write-section child :summary "added in the workspace")
      (bb:write-section board :title "Final")
      (let ((before (length (board-steps board))))
        (handler-bind ((bb:workspace-merge-conflict
                         (lambda (conflict)
                           (out "  conflict on ~s: parent ~s, child ~s -> use-parent"
                                (bb:workspace-merge-conflict-key conflict)
                                (bb:workspace-merge-conflict-parent-value conflict)
                                (bb:workspace-merge-conflict-child-value conflict))
                           (bb:invoke-use-parent conflict))))
          (bb:merge-workspace workspace :strategy :fail-on-conflict))
        (out "  the merge in the journal:")
        (show-steps (nthcdr before (board-steps board)))))
    (let ((replayed (bbj:replay-blackboard journal :task-id "merge")))
      (out "  in memory: ~s" (sections board))
      (out "  replayed:  ~s, workspace ~(~s~)"
           (sections replayed)
           (bb:workspace-status (bb:get-workspace replayed "edit")))
      (check (sections replayed) (sections board) "replayed merge")
      (check (bb:workspace-status (bb:get-workspace replayed "edit"))
             :completed "replayed workspace status"))))

;;; 4. A write the journal cannot record

(defun demo-refused ()
  (banner "4. A write the journal cannot record is refused")
  (let* ((journal (task:make-in-memory-journal))
         (board (bbj:make-journaled-blackboard :journal journal
                                               :task-id "refused")))
    (bb:write-section board :handler "none")
    (handler-case (bb:write-section board :handler (lambda () :called))
      (task:task-serialization-error (e)
        (out "  writing a function: ~a" (type-of e))))
    (out "  the section is unchanged: ~s, ~d event~:p"
         (check (bb:read-section board :handler) "none" "refused write")
         (check (length (board-steps board)) 1 "events after a refusal"))
    (handler-bind ((task:task-serialization-error
                     (lambda (e)
                       (declare (ignore e))
                       (use-value "#<a function>"))))
      (bb:write-section board :handler (lambda () :called)))
    (let ((replayed (bbj:replay-blackboard journal :task-id "refused")))
      (out "  with use-value the write goes through; the journal has the stand-in:")
      (show-steps (last (board-steps board)))
      (out "  memory has a function: ~a; replayed: ~s"
           (functionp (bb:read-section board :handler))
           (bb:read-section replayed :handler))
      (check (bb:read-section replayed :handler) "#<a function>"
             "replayed stand-in"))))

;;; 5. Snapshots

(defun workspaces (board)
  "Each workspace of BOARD as (name status sections), by name."
  (sort (mapcar (lambda (workspace)
                  (list (bb:workspace-name workspace)
                        (bb:workspace-status workspace)
                        (sections (bb:workspace-blackboard workspace))))
                (bb:list-workspaces board))
        #'string< :key #'first))

(defun whole-board (board)
  (list (sections board) (workspaces board) (bb:agenda-size board)))

(defun replay-milliseconds (journal task-id)
  "The fastest of three replays, in milliseconds."
  (/ (loop repeat 3
           minimize (let ((start (get-internal-real-time)))
                      (bbj:replay-blackboard journal :task-id task-id)
                      (- (get-internal-real-time) start)))
     (/ internal-time-units-per-second 1000.0)))

(defun demo-snapshot ()
  (banner "5. A snapshot is one event; replay starts from the newest one")
  (let* ((journal (task:make-in-memory-journal))
         (board (bbj:make-journaled-blackboard :journal journal
                                               :task-id "snapshot"))
         (draft (bb:workspace-blackboard (bb:fork-workspace board "draft")))
         (writes 50000))
    (bb:write-section board :title "Plan")
    (bb:write-section board :owner "ada")
    (bb:write-section draft :title "Plan, second draft")
    (bb:remove-section draft :owner)
    (bb:enqueue-ksar board (bb:make-ksar :id "review-1" :watcher-id 'review
                                         :triggered-key :title))
    (dotimes (i writes)
      (bb:write-section board :count i))
    (let ((before (replay-milliseconds journal "snapshot"))
          (events (length (board-steps board))))
      (bbj:snapshot-blackboard board)
      (out "  ~d events, then the snapshot:" events)
      (show-steps (last (board-steps board)))
      (check (- (length (board-steps board)) events) 1 "events for a snapshot")
      ;; The tail: the root, the workspace, the agenda.
      (bb:write-section board :owner "grace")
      (bb:write-section draft :note "after the snapshot")
      (bb:enqueue-ksar board (bb:make-ksar :id "review-2" :watcher-id 'review
                                           :triggered-key :owner))
      (let ((after (replay-milliseconds journal "snapshot"))
            (replayed (bbj:replay-blackboard journal :task-id "snapshot")))
        (out "  replayed from the snapshot and 3 events after it:")
        (out "    root      ~s" (sections replayed))
        (out "    workspace ~s" (workspaces replayed))
        (out "    agenda    ~d KSARs" (bb:agenda-size replayed))
        (check (whole-board replayed) (whole-board board) "replayed snapshot")
        (out "  replay of ~d events: ~,1f ms without a snapshot, ~,1f ms with one"
             events before after)
        (check (< after before) t "replay from a snapshot is faster")
        ;; Compaction: the events before a new snapshot leave the journal.
        (multiple-value-bind (event removed)
            (bbj:snapshot-blackboard board :compact t)
          (declare (ignore event))
          (bb:write-section board :owner "edsger")
          (let ((compacted (replay-milliseconds journal "snapshot"))
                (replayed (bbj:replay-blackboard journal :task-id "snapshot")))
            (out "  :compact t removed ~d events; the journal has ~d: ~{~a~^, ~}"
                 removed (length (board-steps board))
                 (mapcar #'first (board-steps board)))
            (out "  replay of the compacted journal: ~,2f ms, owner ~s"
                 compacted (bb:read-section replayed :owner))
            (check removed (+ events 5) "events removed by :compact")
            (check (mapcar #'first (board-steps board))
                   '("snapshot-blackboard" "write-section")
                   "the compacted journal")
            (check (whole-board replayed) (whole-board board)
                   "replayed compacted board")))))))

;;; 6. A journal compacted by task-protocol, and a board with no journal

(defun demo-compacted ()
  (banner "6. compact-journal keeps the board; no journal, no snapshot")
  (let* ((journal (task:make-in-memory-journal))
         (board (bbj:make-journaled-blackboard :journal journal
                                               :task-id "compacted")))
    (bb:write-section board :a 1)
    (bb:write-section board :b 2)
    (task:compact-journal journal (bbj:board-journal-task board))
    (bb:write-section board :c 3)
    (let ((replayed (bbj:replay-blackboard journal :task-id "compacted")))
      (out "  after task-protocol:compact-journal the journal has ~d events"
           (length (task:journal-events journal
                                        (bbj:board-journal-task board))))
      (out "  replayed: ~s" (sections replayed))
      (check (sections replayed) '((:a . 1) (:b . 2) (:c . 3))
             "replayed compacted journal")))
  (handler-case (bbj:snapshot-blackboard (bb:make-blackboard))
    (bb:blackboard-error (e)
      (out "  a board with no journal: ~a, ~a"
           (type-of e) (bb:blackboard-error-message e))
      (check (type-of e) 'bb:blackboard-error "snapshot without a journal"))))

;;; Driver

(defun run-demos ()
  "Run every section. → T when every check matched."
  (setf *checks* 0
        *mismatches* 0)
  (out "blackboard-journal ~a on blackboard-protocol ~a, task-protocol ~a (~a ~a)"
       (asdf:component-version (asdf:find-system "blackboard-journal"))
       (asdf:component-version (asdf:find-system "blackboard-protocol"))
       (asdf:component-version (asdf:find-system "task-protocol"))
       (lisp-implementation-type) (lisp-implementation-version))
  (demo-writers)
  (demo-update)
  (demo-merge)
  (demo-refused)
  (demo-snapshot)
  (demo-compacted)
  (out "~%~d checks, ~d mismatches" *checks* *mismatches*)
  (zerop *mismatches*))
