;;;; Section 10: an image written to a file and started again, and what an
;;;; evaluation wrote before it stopped (repl-protocol 0.18.0).

(in-package harness-demos-repl)

(defsection 10 "Save an image and start it again"
  (let* ((backend (repl-backend-swank:make-swank-backend))
         (conn (repl-spawn backend))
         (file (merge-pathnames "orders.image" *workdir*))
         (command nil))
    (unwind-protect
         (progn
           (scene "An image with something in it"
             (show (repl-eval conn "(defvar *orders* (make-hash-table :test 'equal))"))
             (show (repl-eval conn "(defun order (name price) (setf (gethash name *orders*) price))"))
             (show (repl-eval conn "(progn (order \"tea\" 4) (order \"cake\" 6) (hash-table-count *orders*))")))
           (scene "A stopped image is not saved"
             (show (repl-eval conn "(progn (princ \"half the work\") (error \"no tea left\"))"))
             (check (equal (show (debugger-state-output (repl-debugger-state conn))) "half the work")
                    "the stop has the output before it")
             (check (show-refusal (repl-save-image conn file) repl-save-error) "refused in the debugger")
             (abort-stop conn))
           (scene "Save it"
             (note "The image writes the file and ends. The value is the command that starts it again.")
             (setf command (show (repl-save-image conn file)))
             (check (null (show (repl-connected-p conn))) "the connection is closed")
             (check (probe-file file) "the file is there"))
           (scene "Start it again"
             (setf conn (show (repl-spawn backend :command command)))
             (check (equal (values-of (show (repl-eval conn "(gethash \"cake\" *orders*)"))) '("6" "T"))
                    "the table is as it was")
             (check (equal (values-of (show (repl-eval conn "(progn (order \"milk\" 2) (hash-table-count *orders*))")))
                           '("3"))
                    "the function too")))
      (repl-disconnect conn :kill t))))
