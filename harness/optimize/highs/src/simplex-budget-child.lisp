;;;; Run by section 4 of the tour in a child Lisp, never loaded by the system:
;;;; the exact simplex backend on the large transportation problem, with a
;;;; step budget. In a child because the parent can stop a child at a time
;;;; limit, and cannot stop the simplex inside its own image. The parent passes
;;;; the problem's seed and size and the budget in the environment, and reads
;;;; one plist from standard output.

(require :asdf)

(let ((*standard-output* (make-broadcast-stream)))
  (asdf:load-system "harness-demos-optimize-highs"))

(in-package #:harness-demos-optimize-highs)

(flet ((parameter (name) (parse-integer (uiop:getenv name))))
  (let* ((problem (transportation-problem (parameter "HIGHS_DEMO_SEED")
                                          (parameter "HIGHS_DEMO_SOURCES")
                                          (parameter "HIGHS_DEMO_SINKS")))
         (backend (simplex)))
    (multiple-value-bind (seconds solution)
        (timed (solve problem :backend backend :budget (parameter "HIGHS_DEMO_BUDGET")))
      (with-standard-io-syntax
        (let ((*package* (find-package '#:keyword)))
          (prin1 (list :status (solution-status solution)
                       :objective (solution-objective solution)
                       :seconds (float seconds 1d0)
                       :statistics (simplex:simplex-backend-statistics backend)))))
      (terpri)
      (finish-output))))

(uiop:quit 0)
