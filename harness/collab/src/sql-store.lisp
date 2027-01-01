;;;; Section 5: the same records in a SQLite file (collab-backend-sql 0.1.0,
;;;; egao1980/collab-backend-sql#1). A store closed and opened again keeps
;;;; everything; two store objects on one file share lanes, reservations,
;;;; the board and the queue; a long-poll wait wakes for a post made through
;;;; the other object. The store keeps tasks and never runs one.

(in-package #:harness-demos-collab)

(defun demo-file (name)
  "→ a fresh database file name in the temporary directory."
  (let ((file (namestring (merge-pathnames (format nil "harness-demos-collab-~a-~36r.db"
                                                   name (random (expt 36 6)
                                                                (make-random-state t)))
                                           (uiop:temporary-directory)))))
    (uiop:delete-file-if-exists file)
    file))

(defun sql-store-on (file)
  "A SQL store on FILE, on the hand-driven clock, lease 300 s."
  (s:make-sql-store :database-name file :clock (lambda () *now*) :lease 300
                    :poll-interval 1/10))

(defun demo-sql-store ()
  (section "5. The same records in SQLite: restart, two store objects, one file"
    (let ((file (demo-file "shared"))
          (newer (demo-file "newer")))
      (unwind-protect
           (progn
             (setf *now* 1000)
             ;; First process: a lane on the Mac records its work, then exits.
             (let ((a (sql-store-on file)))
               (c:register-host a "mac" :os "darwin" :offers '(:os "darwin"))
               (c:register-host a "linux" :os "linux" :offers '(:os "linux"))
               (c:announce a "lane-a" "mac" :repo "json-protocol" :path "/w/lane-json"
                                            :pids '(4101))
               (c:reserve-version a "json-protocol" "0.5.0" "lane-a")
               (c:post-task a "run cl-repo test on linux" "lane-a" :host "mac"
                                                                 :needs '(:os "linux"))
               (c:post-message a '(:repo "json-protocol") :notice "0.5.0 is mine"
                               :author "lane-a")
               (out "  store A writes two hosts, lane-a, a reservation, a task and a message, then closes~%")
               (s:close-store a))
             ;; Second process on the same file: everything is still there.
             (let ((b (sql-store-on file))
                   (c (sql-store-on file)))
               (unwind-protect
                    (progn
                      (out "  store B opens the file: lanes ~{~a~^, ~}, reservations ~{~a~^, ~}, open tasks ~{#~d~^, ~}, cursor ~d~%"
                           (check (lanes (c:list-announcements b)) '("lane-a") "lanes after reopen")
                           (check (mapcar #'c:reservation-version (c:list-reservations b))
                                  '("0.5.0") "reservations after reopen")
                           (check (mapcar #'c:task-id (c:list-tasks b :state :open)) '(1)
                                  "tasks after reopen")
                           (check (c:board-cursor b) 1 "cursor after reopen"))
                      (out "  schema version ~d (ensure-schema again => ~d)~%"
                           (s:schema-version (s:sql-store-connection b))
                           (check (s:ensure-schema (s:sql-store-connection b)) s:+schema-version+
                                  "ensure-schema"))
                      ;; Store C is the Linux box on the same file.
                      (let ((task (c:take-task c "lane-l" :host "linux")))
                        (out "  store C (linux) takes #~d; store B sees it ~(~a~) by ~a~%"
                             (c:task-id task)
                             (check (c:task-state (c:find-task b 1)) :taken "taken via B")
                             (c:task-taker (c:find-task b 1))))
                      ;; Failure path: lane-l wants the version lane-a holds.
                      (handler-case (c:reserve-version c "json-protocol" "0.5.0" "lane-l")
                        (c:version-held (e)
                          (check (c:version-held-holder e) "lane-a" "held across stores")
                          (out "  lane-l on C asks for 0.5.0: ~a~%" (condition-text e))))
                      (let ((r (handler-bind ((c:version-held #'c:take-next-version))
                                 (c:reserve-version c "json-protocol" "0.5.0" "lane-l"))))
                        (out "  ... with take-next-version => ~a~%"
                             (check (c:reservation-version r) "0.6.0" "next across stores")))
                      ;; A waiter on store B wakes for the report made through C.
                      (let* ((after (c:board-cursor b))
                             (start (get-internal-real-time))
                             (waiter (conc:make-thread
                                      (lambda ()
                                        (c:wait-messages b :after after
                                                           :topics '((:lane "lane-a"))
                                                           :timeout 10))
                                      :name "sql waiter")))
                        (sleep 0.2)
                        (c:report-result c 1 "lane-l" :pass :log "66 of 66 pass")
                        (let ((got (conc:join-thread waiter))
                              (seconds (/ (- (get-internal-real-time) start)
                                          internal-time-units-per-second)))
                          (out "  lane-a's waiter on B wakes for C's report: ~s~%"
                               (check (mapcar #'c:message-data got)
                                      '((:event :task-done :task 1 :outcome :pass))
                                      "wait across stores"))
                          (out "  ... well inside its 10 s timeout: ~a~%"
                               (check (< seconds 5) t "woke early")))))
                 (s:close-store b)
                 (s:close-store c)))
             ;; Failure path: a file written by a newer collab-backend-sql.
             (sql:with-connection (db :driver :sqlite3 :database-name newer)
               (s:ensure-schema db)
               (sql:close-result (sql:execute db "UPDATE collab_schema SET version = 99")))
             (handler-case (s:close-store (sql-store-on newer))
               (s:schema-version-mismatch (e)
                 (check (s:schema-version-mismatch-found e) 99 "newer schema")
                 (out "  a file with schema 99: ~a~%" (condition-text e)))))
        (dolist (f (list file newer))
          (dolist (suffix '("" "-journal"))
            (uiop:delete-file-if-exists (concatenate 'string f suffix))))))))
