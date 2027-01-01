;;;; Section 6: records as plain data (collab-protocol 0.6.0). They leave a
;;;; SQLite file with STORE-RECORDS and go into a store that keeps them in a log of
;;;; its own: a subclass of MEMORY-STORE with a method on COMMIT-RECORDS.

(in-package #:harness-demos-collab)

(define-condition log-full (error)
  ()
  (:report "the log is full"))

(defclass log-store (c:memory-store)
  ((entries :initform '() :accessor entries :documentation "Newest first: the changes of each op.")
   (free :initarg :free :accessor free :documentation "How many more entries fit."))
  (:documentation "Every op is one entry of a log, or it did not happen."))

(defmethod c:commit-records ((store log-store) changes)
  (loop until (plusp (free store))
        do (restart-case (error 'log-full)
             (make-room (entries)
               :report "Give the log more room and write the entry."
               (setf (free store) entries))))
  (decf (free store))
  (push changes (entries store)))

(defun replay (rows entries)
  "ROWS after the changes of ENTRIES, oldest first."
  (let ((table (make-hash-table :test #'equal)))
    (dolist (changes (cons rows entries))
      (loop for (kind key value) in changes
            do (if value
                   (setf (gethash (list kind key) table) value)
                   (remhash (list kind key) table))))
    (loop for (kind key) being the hash-keys of table using (hash-value value)
          collect (list kind key value))))

(defun log-store (rows)
  (c:load-records (make-instance 'log-store :free 100 :clock (lambda () *now*) :lease 300) rows))

(defun demo-records ()
  (section "6. Records as plain data: out of SQLite, into a store with a log"
    (let ((file (demo-file "old")))
      (setf *now* 1000)
      (unwind-protect
           (let* ((old (sql-store-on file))
                  (rows (progn
                          (c:post-message old '(:lane "lane-a") :question "who owns #12?"
                                          :author "lane-b" :host "linux")
                          (c:read-inbox old "lane-a" "mac")
                          (c:post-message old :everyone :notice "main moved"
                                          :author "lane-b" :host "linux")
                          (c:mark-published old "json-protocol" "0.5.0")
                          (c:store-records old)))
                  (store (log-store rows)))
             (s:close-store old)
             (out "  the file holds ~d rows, for example~%    ~s~%"
                  (check (length rows) 8 "rows: 3 messages, a reading and its reader, a version, 2 counters")
                  (find :published rows :key #'first))
             (out "  lane-a has read the question there; here it gets ~s~%"
                  (check (mapcar #'c:message-text
                                 (c:inbox-messages (c:read-inbox store "lane-a" "mac")))
                         '("main moved") "read marks moved"))
             (out "  the next message is #~d~%"
                  (check (c:message-cursor
                          (c:post-message store '(:lane "lane-b") :answer "lane-a" :reply-to 1
                                                                  :author "lane-a" :host "mac"))
                         4 "cursor goes on"))
             (out "  that answer is one entry of the log: ~{~{~(~s~) ~s~}~^, ~}~%"
                  (check (mapcar (lambda (row) (subseq row 0 2)) (first (entries store)))
                         '((:counter :message) (:message 1) (:message 4)) "one entry"))
             ;; Failure path: no room for the entry, so the op did not happen.
             (setf (free store) 0)
             (handler-case (c:mark-published store "json-protocol" "0.6.0")
               (log-full (e)
                 (out "  mark-published, the log has no room: ~a~%" (condition-text e))))
             (out "  ... 0.6.0 published: ~a, cursor ~d~%"
                  (check (c:version-published-p store "json-protocol" "0.6.0") nil "undone")
                  (check (c:board-cursor store) 4 "no message"))
             (let ((message (handler-bind ((log-full (lambda (e)
                                                       (declare (ignore e))
                                                       (invoke-restart 'make-room 10))))
                              (c:mark-published store "json-protocol" "0.6.0"))))
               (out "  ... with the restart make-room => #~d ~s~%"
                    (check (c:message-cursor message) 5 "restart") (c:message-text message)))
             (let ((again (log-store (replay rows (reverse (entries store))))))
               (out "  a store made from the rows and the log has the same records: ~a~%"
                    (check (null (set-exclusive-or (c:store-records store) (c:store-records again)
                                                   :test #'equal))
                           t "replayed"))))
        (dolist (suffix '("" "-journal"))
          (uiop:delete-file-if-exists (concatenate 'string file suffix)))))))
