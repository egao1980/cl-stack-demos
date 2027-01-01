(in-package #:web-worker-repl/tests)

;;; The evaluator on its thread; its events are taken here one by one.

(defvar *evaluator*)
(defvar *next-event*)                   ; a function

(defvar *stop*)                         ; the last :STOPPED event

(defun event-queue ()
  "Two functions: one takes an event, the other waits for the next one."
  (let ((lock (conc:make-lock)) (arrived (conc:make-semaphore)) (events '()))
    (values (lambda (event)
              (conc:with-lock (lock) (setf events (append events (list event))))
              (conc:signal-semaphore arrived))
            (lambda ()
              (unless (conc:wait-on-semaphore arrived :timeout 20)
                (error "No event came."))
              (conc:with-lock (lock) (pop events))))))

(defmacro with-evaluator (() &body body)
  `(multiple-value-bind (report *next-event*) (event-queue)
     (let ((*evaluator* (start-evaluator report)))
       (unwind-protect (progn ,@body)
         (stop-evaluator *evaluator*)))))

(defun events-until (&rest kinds)
  (loop for event = (funcall *next-event*)
        collect event
        until (member (first event) kinds)))

(defun evaluated (text &optional (id 1))
  "What was reported of TEXT until it ended or stopped, without the :BEGIN."
  (ask *evaluator* :evaluate id text)
  (rest (events-until :done :aborted :unfinished :stopped)))

(defun chosen (level name &optional (value "") (stop *stop*))
  "Choose the restart NAME of STOP; what was reported until the evaluation ended or stopped."
  (ask *evaluator* :restart level (position name (sixth stop) :key #'first :test #'string=) value)
  (events-until :done :aborted :stopped))

(defun stopped (text &optional (id 1))
  "The :STOPPED event of TEXT."
  (setf *stop* (first (last (evaluated text id))))
  (assert (eq (first *stop*) :stopped))
  *stop*)

(deftest values-and-output
  (with-evaluator ()
    (ok (equal (evaluated "(+ 1 2)") '((:values 1 ("3")) (:done 1 "CL-USER"))))
    (ok (equal (evaluated "(progn (princ :hello) (values 1 2))" 2)
               '((:output 2 "HELLO") (:values 2 ("1" "2")) (:done 2 "CL-USER"))))
    (ok (equal (evaluated "(values)") '((:values 1 ()) (:done 1 "CL-USER"))))
    (ok (equal (evaluated " ; nothing") '((:done 1 "CL-USER"))))))

(deftest the-world-is-kept
  (with-evaluator ()
    (evaluated "(defvar *kept* 41) (defun kept () (incf *kept*))")
    (ok (equal (first (evaluated "(kept)")) '(:values 1 ("42"))))
    (ok (equal (first (evaluated "(list * (first /) +)")) '(:values 1 ("(42 42 (KEPT))"))))
    (testing "the package too"
      (ok (equal (evaluated "(defpackage :repl-test-shop (:use :cl)) (in-package :repl-test-shop) 'tea")
                 '((:values 1 ("#<PACKAGE \"REPL-TEST-SHOP\">"))
                   (:values 1 ("#<PACKAGE \"REPL-TEST-SHOP\">"))
                   (:values 1 ("TEA"))
                   (:done 1 "REPL-TEST-SHOP")))))))

(deftest the-session-for-another-image
  (let (session)
    (with-evaluator ()
      (evaluated "(setf *print-length* 7) (defpackage :repl-test-saved (:use :cl)) (in-package :repl-test-saved) (list 1 2)")
      (loop until (evaluator-idle-p *evaluator*) do (conc:thread-yield))
      (setf session (evaluator-session *evaluator*)))
    (multiple-value-bind (report *next-event*) (event-queue)
      (let ((*evaluator* (start-evaluator report session)))
        (unwind-protect
             (ok (equal (evaluated "(list (package-name *package*) *print-length* * (first +))")
                        '((:values 1 ("(\"REPL-TEST-SAVED\" 7 (1 2) LIST)"))
                          (:done 1 "REPL-TEST-SAVED"))))
          (stop-evaluator *evaluator*))))))

(deftest idle-only-at-the-prompt
  (with-evaluator ()
    (ok (evaluator-idle-p *evaluator*))
    (stopped "(error \"x\")")
    (ng (evaluator-idle-p *evaluator*))
    (evaluated "1" 2)
    (ng (evaluator-idle-p *evaluator*) "a form during the stop does not end it")
    (chosen 1 "ABORT")
    (loop repeat 1000 until (evaluator-idle-p *evaluator*) do (conc:thread-sleep 1/100))
    (ok (evaluator-idle-p *evaluator*))))

(deftest a-form-over-several-lines
  (with-evaluator ()
    (ok (equal (evaluated "1 (list 1") '((:values 1 ("1")) (:unfinished 1 "(list 1"))))
    (ok (equal (evaluated (format nil "(list 1~%2)")) '((:values 1 ("(1 2)")) (:done 1 "CL-USER"))))))

(deftest a-stop-and-its-restarts
  (with-evaluator ()
    (destructuring-bind (id level condition report restarts) (rest (stopped "(progn (princ :before) (error \"No ~a.\" :tea))"))
      (ok (equal (list id level condition report) '(1 1 "SIMPLE-ERROR" "No TEA.")))
      (ok (equal (mapcar #'first restarts) '("ABORT")) "none of the thread's own"))
    (ok (equal (chosen 1 "ABORT")
               '((:resumed 1 0) (:left 1) (:aborted 1 "CL-USER"))))))

(deftest a-restart-with-a-value
  (with-evaluator ()
    (stopped "(+ 1 (restart-case (error \"No price.\") (use-value (price) price)))")
    (ok (third (first (sixth *stop*))) "it needs one")
    (ok (equal (chosen 1 "USE-VALUE" "(* 2 21)")
               '((:resumed 1 0) (:left 1) (:values 1 ("43")) (:done 1 "CL-USER"))))))

(deftest forms-during-a-stop
  (with-evaluator ()
    (stopped "(defun shop (x) (if (boundp '*price*) (* x (symbol-value '*price*)) (restart-case (error \"No price.\") (try-again () (shop x))))) (shop 2)")
    (ok (equal (evaluated "(setf (symbol-value '*price*) 21)" 2)
               '((:values 2 ("21")) (:done 2 "CL-USER"))))
    (ok (equal (chosen 1 "TRY-AGAIN")
               '((:resumed 1 0) (:left 1) (:values 1 ("42")) (:done 1 "CL-USER"))))))

(deftest a-stop-within-a-stop
  (with-evaluator ()
    (let ((outer (stopped "(error \"outer\")")))
      (let ((inner (stopped "(error \"inner\")" 2)))
        (ok (equal (list (third inner) (fifth inner)) '(2 "inner")))
        (ok (equal (mapcar #'first (sixth inner)) '("ABORT" "ABORT")))
        (testing "a click on the outer one does nothing"
          (ask *evaluator* :restart 1 0 "")
          (ok (equal (chosen 2 "ABORT")
                     '((:resumed 2 0) (:left 2) (:aborted 2 "CL-USER")))))
        (ok (equal (chosen 1 "ABORT" "" outer)
                   '((:resumed 1 0) (:left 1) (:aborted 1 "CL-USER"))))))))

(deftest a-value-that-fails
  (with-evaluator ()
    (let ((outer (stopped "(restart-case (error \"No price.\") (use-value (price) price))")))
      (let ((inner (first (last (chosen 1 "USE-VALUE" "(car 1)")))))
        (ok (eql (third inner) 2))
        (ok (search "return to debugger level 1" (second (first (remove "ABORT" (sixth inner) :key #'first :test-not #'string=)))))
        (setf *stop* inner)
        (ask *evaluator* :restart 2 (position "ABORT" (sixth inner) :key #'first :test #'string=) "")
        (ok (eq (first (first (last (events-until :left)))) :left)))
      (ok (equal (third (chosen 1 "USE-VALUE" "7" outer)) '(:values 1 ("7")))))))

(deftest unusual-values
  (with-evaluator ()
    (testing "an object whose print method fails"
      (evaluated "(defclass mute () ()) (defmethod print-object ((m mute) s) (error \"no\"))")
      (ok (search "cannot be printed" (first (third (first (evaluated "(make-instance 'mute)")))))))
    (testing "a circular list, and a long text"
      (ok (equal (first (evaluated "(let ((l (list 1))) (setf (cdr l) l))")) '(:values 1 ("#1=(1 . #1#)"))))
      (ok (< (length (first (third (first (evaluated "(make-string 100000 :initial-element #\\a)"))))) 21000)))
    (testing "a read from the terminal finds its end"
      (ok (equal (fourth (stopped "(read-line)")) "END-OF-FILE"))
      (chosen 1 "ABORT"))))

(deftest a-break
  (with-evaluator ()
    (stopped "(progn (break \"Look.\") :on)")
    (ok (equal (third (chosen 1 "CONTINUE")) '(:values 1 (":ON"))))))
