;;;; optimize-protocol 0.12.0: SESSION-SOLUTION. A layout session shows one of
;;;; several equally good answers; the acceptance criteria judge that one.

(in-package #:harness-demos-optimize-session-answer)

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun check (actual expected label)
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (equal actual expected)
    (incf *mismatches*)
    (out "~&!! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defun section (title)
  (out "~&~%=== ~a ===~2%" title))

(defun indented (text)
  "Print TEXT, each line four spaces in."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil) while line do (out "    ~a~%" line))))

(defun panels ()
  "Two panels fill a window of 100. No wish says how: every split is as good."
  (make-problem :variables '((left :lower 0) (right :lower 0))
                :constraints '((:constraint window (= (+ left right) 100)))))

(defun wide-enough (solution)
  "Whether the right panel of SOLUTION is at least 30 wide, with the reason printed."
  (let ((judgement (acceptance:judge solution :facts '((:at-least :value right 30)))))
    (indented (acceptance:judgement-explanation judgement))
    (acceptance:judgement-accepted-p judgement)))

(defun demo-same-answer (session)
  (section "1. The answer on the screen, judged")
  (out "The user drags the divider and lets go. Where the session settles depends on~%~
      what happened before:~%")
    (add-edit-variable session 'left)
    (suggest-value session 'left 60)
    (update session)
    (remove-edit-variable session 'left)
    (update session)
  (out "  on the screen:                 ~s~%"
       (check (session-values session) '((left . 0) (right . 100)) "the screen"))
  (let ((again (solve (session-problem session) :backend (session-backend session)))
        (shown (session-solution session)))
    (out "  the same problem solved again: ~s~2%"
         (check (solution-values again) '((left . 100) (right . 0)) "another answer, just as good"))
    (out "Is the right panel at least 30 wide? Judging the second solve answers for a~%~
          layout nobody sees:~%")
    (check (wide-enough again) nil "the second solve")
    (out "~%SESSION-SOLUTION is the answer of the session, without a solve:~%")
    (check (solution-values shown) (session-values session) "the session's own answer")
    (check (wide-enough shown) t "the screen is wide enough")))

(defun demo-changes (session)
  (section "2. A change: no answer until the next update")
  (add-constraint session '(:constraint half (= left 50)))
  (out "  after ADD-CONSTRAINT: ~s~%"
       (check (session-solution session) nil "after a change"))
  (update session)
  (out "  after UPDATE:         ~s~%"
       (check (solution-values (session-solution session)) '((left . 50) (right . 50))
              "after the update")))

(defun demo-infeasible ()
  (section "3. An impossible layout: a certificate anyone can check")
  (let ((session (make-session (panels) :backend (make-instance 'optimize-backend-simplex:simplex-backend))))
    (add-constraint session '(:constraint wide-left (>= left 70)))
    (add-constraint session '(:constraint wide-right (>= right 70)))
    (update session)
    (let ((solution (session-solution session)))
      (out "  status:      ~s~%" (check (solution-status solution) :infeasible "status"))
      (out "  certificate: ~s~%" (solution-certificate solution))
      (out "  checked:     ~s~%"
           (check (check-certificate (session-problem session) (solution-certificate solution))
                  t "certificate")))))

(defun run-demos ()
  "Print the demo. Returns T when every check matched."
  (let ((*checks* 0)
        (*mismatches* 0)
        (*package* (find-package '#:harness-demos-optimize-session-answer))
        (session (make-session (panels)
                               :backend (make-instance 'optimize-backend-cassowary:cassowary-backend))))
    (out "~&optimize-protocol ~a, optimize-backend-cassowary ~a, optimize-backend-simplex ~a (~a ~a)~%"
         (asdf:component-version (asdf:find-system "optimize-protocol"))
         (asdf:component-version (asdf:find-system "optimize-backend-cassowary"))
         (asdf:component-version (asdf:find-system "optimize-backend-simplex"))
         (lisp-implementation-type) (lisp-implementation-version))
    (demo-same-answer session)
    (demo-changes session)
    (demo-infeasible)
    (out "~%~d results checked against their expected values: ~d mismatched.~%"
         *checks* *mismatches*)
    (finish-output)
    (zerop *mismatches*)))
