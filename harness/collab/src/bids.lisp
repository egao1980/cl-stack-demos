;;;; Section 7: a task that goes to the best bid (collab-protocol 0.7.0,
;;;; collab-protocol#23), and needs that are ranges and lists (#22). On a
;;;; SQLite file, reopened in the middle.

(in-package #:harness-demos-collab)

(defun show-bids (task)
  (dolist (bid (c:task-bids task))
    (out "    ~12a cost ~a, ready at ~a, offers ~(~s~)~%" (c:bid-lane bid) (c:bid-cost bid)
         (c:bid-ready-at bid) (c:bid-offers bid))))

(defun why-not (store id lane)
  "Print why LANE did not get task ID. → the plist."
  (let* ((why (c:explain-task store id lane))
         (unmet (getf why :unmet)))
    (if unmet
        (out "    why not ~a: ~{~(~s~) ~s~^, ~}~%" lane (first unmet))
        (out "    why not ~a: ~a is better on ~(~a~)~%" lane (getf why :lost-to) (getf why :on)))
    why))

(defun demo-bids ()
  (section "7. Bids: a rule awards the task"
    (let ((file (demo-file "bids")))
      (setf *now* 1000)
      (unwind-protect
           (let ((store (sql-store-on file)))
             (c:call-for-bids store "Render the film." "editor" :by '(:cost :ready) :within 60
                              :needs '(:cores (:at-least 8) :os (:one-of ("linux" "macos"))))
             (c:place-bid store 1 "laptop" :offers '(:os "linux" :cores 4) :cost 1 :within 900)
             (c:place-bid store 1 "studio-mac" :offers '(:os "macos" :cores 12) :cost 4 :within 600)
             (c:place-bid store 1 "farm" :offers '(:os "linux" :cores 64) :cost 4 :within 300)
             (out "  task 1 is ~(~a~), its bids:~%" (c:task-state (c:find-task store 1)))
             (show-bids (c:find-task store 1))
             (out "  the first taker gets ~s~%"
                  (check (c:take-task store "quick" :offers '(:os "linux" :cores 32)) nil
                         "not for the first taker"))
             ;; Failure path: the task by its id, and the restart.
             (c:post-task store "Rename the files." "editor")
             (let ((task (handler-bind ((c:task-wants-bids
                                          (lambda (e)
                                            (out "  asked for by id: ~a~%" (condition-text e))
                                            (c:take-next-task e))))
                           (c:take-task store "quick" :id 1))))
               (out "  ... with the restart take-next-task => #~d ~s~%"
                    (check (c:task-id task) 2 "restart") (c:task-what task)))
             (handler-case (c:award-task store 1 "farm")
               (c:bids-open (e)
                 (check (c:bids-open-until e) 1060 "deadline")
                 (out "  farm asks for the award: ~a~%" (condition-text e))))
             (s:close-store store)
             (let ((store (sql-store-on file)))
               (out "  the file is opened again, the asker asks: ~a~%"
                    (check (c:task-taker (c:award-task store 1 "editor")) "farm"
                           "a tie on cost, the earlier result"))
               (check (getf (first (getf (why-not store 1 "laptop") :unmet)) :key) :cores "unmet")
               (check (getf (why-not store 1 "studio-mac") :on) :ready "lost on time")
               (c:release-task store 1 "farm")
               (setf *now* 1060)
               (out "  farm gives it back; after the deadline laptop asks: ~a~%"
                    (check (c:task-taker (c:award-task store 1 "laptop")) "studio-mac"
                           "the next bid, not who asks"))
               (s:close-store store))
             (let ((bids (loop for (lane cost) in '(("m" 2) ("k" 2) ("z" 3))
                               collect (c:make-bid lane 1000 :cost cost))))
               (out "  equal bids, in any order: ~{~a~^ ~}~%"
                    (check (loop for order in (list bids (reverse bids)
                                                    (append (rest bids) (list (first bids))))
                                 collect (c:bid-lane (c:choose-bid '() order :by '(:cost))))
                           '("k" "k" "k") "the same bids, the same award"))))
        (dolist (suffix '("" "-journal"))
          (uiop:delete-file-if-exists (concatenate 'string file suffix)))))))
