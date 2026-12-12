;;;; Restart values in cl-stack-micro (#15), with a scripted model: a restart
;;;; picked by number gets its value in the model's next reply.

(in-package #:harness-demos-micro)

(defparameter +parse+
  "(defun parse (x)
  (restart-case (parse-integer x)
    (use-value (v) :report \"Return a value instead\" v)
    (skip () :report \"Return NIL\" nil)))"
  "A restart-case USE-VALUE: one required argument, no :interactive reader.")

(defparameter +parse-interactive+
  "(defun parse-interactive (x)
  (restart-case (parse-integer x)
    (use-value (v) :report \"Return a value instead\"
      :interactive (lambda ()
                     (format *query-io* \"Value for ~s: \" x) (finish-output *query-io*)
                     (list (eval (read *query-io*))))
      v)))"
  "The same USE-VALUE with its own :interactive reader.")

(defparameter +ask+
  "(defun ask-for-number ()
  (block done
    (restart-bind ((ask-me (lambda ()
                             (format *query-io* \"Number please: \") (finish-output *query-io*)
                             (return-from done (list (eval (read *query-io*)) :asked)))
                           :report-function (lambda (s) (write-string \"Ask for a number\" s))))
      (error \"no number yet\"))))"
  "A restart that takes no arguments and reads its value from *QUERY-IO*.")

(defparameter *restart-replies*
  (list
   (format nil ";; 1. USE-VALUE from restart-case: no :interactive reader~%~a~%(list (parse \"abc\") :resumed)" +parse+)
   "0"
   "(+ 40 2)"
   (format nil ";; 2. USE-VALUE with an :interactive reader: its own prompt~%~a~%(list (parse-interactive \"xyz\") :resumed)"
           +parse-interactive+)
   "0"
   "(* 6 7)"
   (format nil ";; 3. a restart that reads its value itself: its own prompt~%~a~%(ask-for-number)" +ask+)
   "0"
   "(expt 2 10)"
   ";; 4. failure path: the value form signals an error
(list (parse \"oops\") :resumed)"
   "0"
   "(error \"no value for ~s\" \"oops\")"
   ";; one level deeper; USE-VALUE of level 1 is still there
1"
   "(length \"oops\")"
   ";; 5. an ABORT back to level 1, then the value given there
(list (parse \"twice\") :resumed)"
   "0"
   "(error \"not this one either\")"
   ";; level 2: ABORT returns to level 1
0"
   "0"
   "(length \"twice\")"
   ";; 6. an empty reply leaves the restart
(list (parse \"nope\") :resumed)"
   "0"
   ""
   ";; 7. the level kept its restarts: SKIP takes no value
1")
  "The scripted model's replies, one per step. The empty one leaves USE-VALUE
and ends turn 1 in the debugger; turn 2 picks SKIP.")

(defun restart-view (session)
  "The innermost level's restarts as repl-protocol 0.10.0 classifies them."
  (let ((state (first (repl-protocol:repl-debugger-states (micro:session-connection session)))))
    (when state
      (format t "~%repl-protocol view, level ~d:~%" (repl-protocol:debugger-state-level state))
      (dolist (r (repl-protocol:debugger-state-restarts state))
        (format t "  ~d ~a  restart-info-arguments => ~s  restart-info-interactive-p => ~s~%"
                (repl-protocol:restart-info-index r) (repl-protocol:restart-info-name r)
                (repl-protocol:restart-info-arguments r)
                (repl-protocol:restart-info-interactive-p r))))))

(defun run-restarts (&key (directory (merge-pathnames (format nil "micro-restarts-~36r/" (random (expt 36 6) (make-random-state t)))
                                                      (uiop:temporary-directory))))
  "Run two scripted turns: the screen first, then the model's side."
  (format t "cl-stack-micro ~a, repl-protocol ~a on ~a ~a~%"
          (asdf:component-version (asdf:find-system "cl-stack-micro"))
          (asdf:component-version (asdf:find-system "repl-protocol"))
          (lisp-implementation-type) (lisp-implementation-version))
  (banner "The user's screen")
  (unwind-protect
       (micro:with-session (s :model (micro:make-scripted-model *restart-replies*)
                              :directory directory
                              :output-hook (gutter-writer *standard-output*)
                              :display-hook (screen-writer *standard-output*)
                              :input-hook (lambda (prompt)
                                            (format t "~&[the user was asked: ~s]~%" prompt)
                                            nil))
         (format t "~%run-prompt => ~s~%" (micro:run-prompt s "show restart values"))
         (restart-view s)
         (format t "~%run-prompt => ~s~%" (micro:run-prompt s "carry on"))
         (format t "debugger depth => ~d~%" (micro:session-debug-depth s))
         (banner "What the model got back")
         (model-view s))
    (uiop:delete-directory-tree (uiop:ensure-directory-pathname directory)
                                :validate t :if-does-not-exist :ignore)))
