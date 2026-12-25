;;;; Heuristic optimization (slice OP8): optimize-protocol 0.7.1 (anytime runs,
;;;; black-box objectives, moves, seeds, acceptance as the stop condition) on
;;;; optimize-backend-local-search 0.1.1, with optimize-backend-simplex 0.3.0
;;;; for the exact bounds.
;;;;
;;;; Rules of this file: only exported symbols of the published packages; every
;;;; number printed comes from the run; a condition is shown by its type and
;;;; its readers, never by its report text (a report prints object addresses);
;;;; no sleeps. Only section 8 (times) differs from one run to the next.

(in-package #:harness-demos-optimize-heuristic)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (out "~&~%=== ~a ===~%~%" title))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "~&!! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defmacro timed (&body body)
  "(values seconds . BODY's values)."
  (let ((start (gensym "START")) (values (gensym "VALUES")))
    `(let* ((,start (get-internal-real-time))
            (,values (multiple-value-list (progn ,@body))))
       (apply #'values
              (/ (- (get-internal-real-time) ,start) internal-time-units-per-second)
              ,values))))

(defun data (object)
  "Print OBJECT as the data it is, in lower case, four spaces in."
  (out "    ~(~s~)~%" object))

(defun indented (text)
  "Print TEXT, each line four spaces in."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil) while line do (out "    ~a~%" line))))

(defun local-search (&rest options)
  (apply #'search:make-local-search-backend options))

(defun simplex ()
  (make-instance 'simplex:simplex-backend))

(defun restart-there-p (name condition)
  "True when the restart NAME is available for CONDITION."
  (and (find-restart name condition) t))

;;; The two problems of the tour ----------------------------------------------

(defparameter *stops*
  '((depot 0 0) (mill 2 5) (quay 6 1) (forge 5 6) (school 1 3) (market 4 3) (tower 7 4))
  "(NAME X Y): the stops of a delivery round on a street grid.")

(defparameter *positions* '(p1 p2 p3 p4 p5 p6 p7)
  "The variables of the round: P1 holds the number of the stop visited first.")

(defvar *calls* 0 "Calls of ROUND-LENGTH.")

(defun leg (a b)
  "Blocks walked between the stops A and B."
  (+ (abs (- (second a) (second b))) (abs (- (third a) (third b)))))

(defun round-length (&rest order)
  "The black box: the blocks of the closed round that visits the stops in
ORDER, numbers from 1. Not linear, not convex, not an expression at all."
  (incf *calls*)
  (let ((stops (mapcar (lambda (number) (nth (1- number) *stops*)) order)))
    (loop for (a b) on stops sum (leg a (or b (first stops))))))

(defun round-problem ()
  (optimize:make-problem
   :variables (loop for position in *positions*
                    collect (list position :kind :integer :lower 1 :upper (length *stops*)))
   :objective `(:minimize (:function round-length ,*positions*))))

(defun listed-order ()
  "The stops in the order they are listed: the hint, a permutation."
  (loop for position in *positions* for number from 1 collect (cons position number)))

(defun stop-names (values)
  (loop for (nil . number) in values collect (first (nth (1- number) *stops*))))

(defun shortest-round ()
  "(values blocks orders): the shortest round, by trying every order."
  (let ((best nil) (tried 0))
    (labels ((try (chosen rest)
               (if (null rest)
                   (let ((blocks (apply #'round-length chosen)))
                     (incf tried)
                     (when (or (null best) (< blocks best))
                       (setf best blocks)))
                   (dolist (next rest)
                     (try (cons next chosen) (remove next rest))))))
      (try '() (loop for number from 1 to (length *stops*) collect number)))
    (values best tried)))

(defparameter *cargo*
  '((anvil 9 14) (barrel 7 11) (crate 6 10) (drum 5 8) (engine 8 13)
    (flask 2 3) (gear 4 6) (hoist 6 9) (ingot 3 5) (jack 4 7))
  "(NAME WEIGHT WORTH): things a cart may carry, each taken or not.")

(defun cart-problem (&key relaxed)
  "What to put on a cart that carries 30: ten things, taken or not, and up to
six sacks of weight 2 and worth 5/2 each; at most two of the four bulky
things. RELAXED: the same rows with every variable real."
  (optimize:make-problem
   :variables (append (loop for (name) in *cargo*
                            collect (if relaxed
                                        (list name :lower 0 :upper 1)
                                        (list name :kind :boolean)))
                      (list (if relaxed
                                '(sacks :lower 0 :upper 6)
                                '(sacks :kind :integer :lower 0 :upper 6))))
   :constraints `((:constraint weight
                   (<= (+ ,@(loop for (name weight) in *cargo* collect `(* ,weight ,name))
                          (* 2 sacks))
                       30))
                  (:constraint bulky (<= (+ anvil barrel engine hoist) 2)))
   :objective `(:maximize (+ ,@(loop for (name nil worth) in *cargo*
                                     collect `(* ,worth ,name))
                             (* 5/2 sacks)))))

(defun lex-cart-problem ()
  "The cart with two objectives: the most worth, then the fewest things to load."
  (let ((cart (cart-problem)))
    (optimize:make-problem
     :variables (optimize:problem-variables cart)
     :constraints (optimize:problem-constraints cart)
     :objective `(:lex ,(optimize:problem-objective cart)
                       (:minimize (+ ,@(mapcar #'first *cargo*) sacks))))))

(defun carried (values)
  "The cargo of VALUES as words: the things taken and the sacks."
  (format nil "~:[nothing~;~:*~{~(~a~)~^, ~}~]; ~d sack~:p"
          (loop for (name . number) in values
                when (and (not (eq name 'sacks)) (= number 1)) collect name)
          (cdr (assoc 'sacks values))))

;;; 1. A black-box objective ---------------------------------------------------

(defun demo-black-box ()
  (let* ((problem (round-problem))
         (keys (list :seed 1 :budget 400 :moves '(:swap) :hint (listed-order))))
    (out "A delivery round over ~d stops on a street grid. Its length is a Lisp~%" (length *stops*))
    (out "function of the order, ROUND-LENGTH: the blocks walked, back to the first stop.~%~%")
    (loop for (name x y) in *stops* for number from 1
          do (out "    ~d  ~(~8a~) at (~d, ~d)~%" number name x y))
    (out "~%P1 to P7 each hold the number of a stop, and the objective is the~%")
    (out "function, whole:~%~%")
    (data (optimize:problem-objective problem))
    (out "~%  problem-requirements           ~(~s~)~%" (optimize:problem-requirements problem))
    (out "  the stops in the listed order  ~d blocks (problem-objective-value)~%"
         (optimize:problem-objective-value problem (listed-order)))
    (out "~%The search starts from the listed order (:hint) and its only moves swap two~%")
    (out "positions (:moves (:swap)), so every point it looks at is a round.~%")
    (out "~%The exact simplex backend is asked first:~%~%")
    (let ((refused (handler-case (apply #'optimize:solve problem :backend (simplex) keys)
                     (optimize:optimize-unsupported (c) c))))
      (check (typep refused 'optimize:optimize-unsupported) t "the simplex backend refuses")
      (out "    ~(~a~), missing ~(~s~)~%"
           (type-of refused) (optimize:optimize-unsupported-missing refused)))
    (out "~%The same call under a handler that takes the restart USE-BACKEND to local~%")
    (out "search:~%~%")
    (let* ((offered nil)
           (*calls* 0)
           (solution (handler-bind ((optimize:optimize-unsupported
                                      (lambda (c)
                                        (setf offered (restart-there-p 'optimize:use-backend c))
                                        (optimize:use-backend (local-search) c))))
                       (apply #'optimize:solve problem :backend (simplex) keys)))
           (calls *calls*)
           (certificate (optimize:solution-certificate solution)))
      (check offered t "use-backend is offered")
      (out "    restart use-backend offered  ~:[no~;yes~]~%" offered)
      (out "    solution-status              ~(~s~)~%"
           (check (optimize:solution-status solution) :feasible "status of a heuristic answer"))
      (out "    solution-proven-p            ~(~s~)~%"
           (check (optimize:solution-proven-p solution) nil "a heuristic answer is not proven"))
      (out "    solution-objective           ~d blocks~%" (optimize:solution-objective solution))
      (out "    the round                    ~{~(~a~)~^, ~}~%"
           (stop-names (optimize:solution-values solution)))
      (let ((run (round-run))
            (*calls* 0))
        (optimize:advance run :budget (getf keys :budget))
        (check *calls* calls "a run of the same keys calls the function as often")
        (check calls (+ (optimize:run-steps run) (optimize:run-improvements run))
               "one call a step and one more per incumbent")
        (out "    ROUND-LENGTH was called      ~d times: once in each of the ~d steps and once more~%"
             calls (optimize:run-steps run))
        (out "                                 for each of the ~d incumbents (counted on a run of~%"
             (optimize:run-improvements run))
        (out "                                 the same keys)~%"))
      (out "~%Its certificate claims a point and nothing more:~%~%")
      (data certificate)
      (out "~%    check-certificate  ~(~s~)~%"
           (check (optimize:check-certificate problem certificate) t "the certificate"))
      (multiple-value-bind (shortest orders) (shortest-round)
        (let ((found (optimize:solution-objective solution)))
          (check (>= found shortest) t "no round is shorter than the shortest")
          (out "~%The demo tries all ~d orders: the shortest round is ~d blocks. The search~%"
               orders shortest)
          (out "found ~:[one ~d block~:p longer~;one of that length~*~] and cannot say so: nothing it has proves it.~%"
               (= found shortest) (- found shortest)))))))

;;; 2. An anytime run watched ---------------------------------------------------

(defun demo-watch ()
  (let* ((problem (cart-problem))
         (reported 0)
         (run nil))
    (out "What to put on a cart that carries 30: ten things, each taken or not, and up~%")
    (out "to six sacks (weight 2, worth 5/2 each); at most two of the bulky things.~%~%")
    (out "    ~{~(~a~)~^ ~}~%" (mapcar #'first *cargo*))
    (out "    weight ~{~d~^ ~}~%    worth  ~{~d~^ ~}~%"
         (mapcar #'second *cargo*) (mapcar #'third *cargo*))
    (out "~%  problem-requirements  ~(~s~)~%" (optimize:problem-requirements problem))
    (out "  default-moves         ~(~s~)~%" (optimize:default-moves problem))
    (setf run (optimize:make-run
               problem :backend (local-search) :seed 1
               :on-improve (lambda (solution)
                             (incf reported)
                             (out "    step ~4d  worth ~6a ~a~%"
                                  (optimize:run-steps run)
                                  (optimize:solution-objective solution)
                                  (carried (optimize:solution-values solution))))))
    (out "~%make-run searches nothing:~%~%")
    (out "    run-steps ~d, run-improvements ~d, the answer's status ~(~s~), run-reason ~(~s~)~%"
         (check (optimize:run-steps run) 0 "steps of a new run")
         (optimize:run-improvements run)
         (optimize:solution-status (optimize:run-solution run))
         (optimize:run-reason run))
    (out "~%(advance run :budget 150), with ON-IMPROVE printing each incumbent:~%~%")
    (multiple-value-bind (solution reason) (optimize:advance run :budget 150)
      (out "~%    reason ~(~s~), run-steps ~d, run-improvements ~d, worth ~a~%"
           reason (check (optimize:run-steps run) 150 "steps after the first advance")
           (optimize:run-improvements run) (optimize:solution-objective solution)))
    (out "~%(advance run :budget 250): the same run goes on.~%~%")
    (let ((before reported))
      (multiple-value-bind (solution reason) (optimize:advance run :budget 250)
        (when (= reported before)
          (out "    no new incumbent in these steps~%"))
        (out "~%    reason ~(~s~), run-steps ~d, run-improvements ~d, worth ~a~%"
             reason (check (optimize:run-steps run) 400 "steps after the second advance")
             (optimize:run-improvements run) (optimize:solution-objective solution))
        (check (optimize:run-improvements run) reported "one ON-IMPROVE call per incumbent")
        (check (optimize:solution-status solution) :feasible "status of the watched run")))
    (out "~%    local-search-statistics  ~(~s~)~%" (search:local-search-statistics run))
    (out "~%Steps are points looked at; accepted, the moves after which the search stood~%")
    (out "at the candidate; restarts, the kicks of hill climbing out of a place where~%")
    (out "nothing better was found for ~d steps.~%"
         (search:local-search-patience (optimize:run-backend run)))))

;;; 3. Stopped by acceptance criteria, then resumed ------------------------------

(defun round-run ()
  "A new run of the round: seed 1, swaps, from the listed order."
  (optimize:make-run (round-problem) :backend (local-search) :seed 1
                                     :moves '(:swap) :hint (listed-order)))

(defun advance-for (run limit budget)
  "Advance RUN until its round is at most LIMIT blocks or BUDGET steps are
spent. Prints the outcome; returns the judgement and the reason."
  (let ((before (optimize:run-steps run)))
    (multiple-value-bind (solution judgement reason)
        (acceptance:advance-until-accepted run :budget budget
                                               :facts `((:at-most :objective 0 ,limit)))
      (out "    reason ~(~s~); run-steps ~d -> ~d; the round is ~d blocks; accepted: ~:[no~;yes~]~%"
           reason before (optimize:run-steps run) (optimize:solution-objective solution)
           (acceptance:judgement-accepted-p judgement))
      (values judgement reason))))

(defun demo-accept ()
  (let* ((run (round-run))
         (shortest (shortest-round))
         (loose (+ shortest 6))
         (stopped-at nil))
    (out "The round of section 1. What the answer is for is stated as a fact for the~%")
    (out "acceptance checker, and that is the stop condition of the run: no tolerance,~%")
    (out "no option of the backend.~%")
    (let ((plain (round-run)))
      (multiple-value-bind (solution judgement) (acceptance:advance-until-accepted plain :budget 1000)
        (check (acceptance:judgement-accepted-p judgement) t "the default accepts a feasible answer")
        (check (optimize:run-improvements plain) 1 "and it is the first one")
        (out "With no such fact the default criteria accept the first feasible answer, here~%")
        (out "~d blocks at step ~d; the fact asks for more.~%"
             (optimize:solution-objective solution) (optimize:run-steps plain))))
    (out "~%A first purpose, a round of at most ~d blocks:~%~%" loose)
    (data `(acceptance:advance-until-accepted run :budget 1000
                                                  :facts ((:at-most :objective 0 ,loose))))
    (out "~%")
    (multiple-value-bind (judgement reason) (advance-for run loose 1000)
      (check reason :accepted "the first purpose is met")
      (setf stopped-at (optimize:run-steps run))
      (out "~%")
      (indented (acceptance:judgement-explanation judgement)))
    (out "~%A stricter purpose, at most ~d blocks (the shortest there is, which the demo~%" shortest)
    (out "knows by trying every order). The same run, advanced again:~%~%")
    (multiple-value-bind (judgement reason) (advance-for run shortest 2000)
      (check (> (optimize:run-steps run) stopped-at) t "the run went on")
      (unless (acceptance:judgement-accepted-p judgement)
        (out "~%")
        (indented (acceptance:judgement-explanation judgement)))
      ;; The resume law: stopped and continued is the run that was not stopped.
      (let ((fresh (round-run)))
        (out "~%A new run asked the stricter purpose at once:~%~%")
        (multiple-value-bind (fresh-judgement fresh-reason) (advance-for fresh shortest 3000)
          (declare (ignore fresh-judgement))
          (when (and (eq reason :accepted) (eq fresh-reason :accepted))
            (check (optimize:run-steps fresh) (optimize:run-steps run)
                   "resumed and not stopped end at the same step")
            (check (optimize:solution-values (optimize:run-solution fresh))
                   (optimize:solution-values (optimize:run-solution run))
                   "resumed and not stopped end at the same round")
            (out "~%The same step and the same round: the run that was stopped at step ~d and~%"
                 stopped-at)
            (out "resumed is the run that was never stopped. Nothing was searched twice.~%")))))
    (out "~%A purpose no round meets, at most ~d blocks. The same run again:~%~%" (1- shortest))
    (multiple-value-bind (judgement reason) (advance-for run (1- shortest) 2000)
      (check reason :budget "an impossible purpose ends on the budget")
      (check (acceptance:judgement-accepted-p judgement) nil "and is not accepted")
      (out "~%The judgement says what is missing:~%~%")
      (indented (acceptance:judgement-explanation judgement)))
    (out "~%The run cannot tell \"no such round\" from \"not found yet\": it ended on its~%")
    (out "budget, with its best round as the answer.~%")))

;;; 4. A seeded run repeated ----------------------------------------------------

(defun trail (seed &rest budgets)
  "A run of the cart with SEED, advanced once per budget of BUDGETS. A list:
the answer's values, its objective, the incumbents as (step objective), and
the statistics."
  (let* ((seen '())
         (run nil))
    (setf run (optimize:make-run
               (cart-problem) :backend (local-search) :seed seed
               :on-improve (lambda (solution)
                             (push (list (optimize:run-steps run)
                                         (optimize:solution-objective solution))
                                   seen))))
    (dolist (budget budgets)
      (optimize:advance run :budget budget))
    (let ((solution (optimize:run-solution run)))
      (list (optimize:solution-values solution) (optimize:solution-objective solution)
            (reverse seen) (search:local-search-statistics run)))))

(defun show-trail (trail)
  (destructuring-bind (values objective incumbents statistics) trail
    (out "    incumbents (step worth)  ~{~{~d ~a~}~^, ~}~%" incumbents)
    (out "    answer                   worth ~a: ~a~%" objective (carried values))
    (out "    statistics               ~(~s~)~%" statistics)))

(defun demo-seed ()
  (let ((first (trail 7 300))
        (again (trail 7 300))
        (split (trail 7 120 180))
        (other (trail 8 300)))
    (out "The cart of section 2, hill climbing with restarts. Every random choice of a~%")
    (out "run is a draw from one generator made from its seed (SplitMix64 in exact~%")
    (out "integers; no cl:random).~%")
    (out "~%Seed 7, one advance of 300 steps:~%~%")
    (show-trail first)
    (out "~%Seed 7 again, a new run:~%~%")
    (show-trail again)
    (out "~%    equal values, objective, incumbents and statistics: ~:[no~;yes~]~%"
         (check (equal first again) t "the same seed gives the same run"))
    (out "~%Seed 7, the budget split in two advances, 120 and then 180 steps:~%~%")
    (show-trail split)
    (out "~%    equal to the single advance of 300: ~:[no~;yes~]~%"
         (check (equal first split) t "two advances are one longer advance"))
    (out "~%Seed 8:~%~%")
    (show-trail other)
    (out "~%    the same run as seed 7: ~:[no~;yes~]; the same answer: ~:[no~;yes~]~%"
         (equal first other) (equal (first first) (first other)))
    (out "~%No seed is the seed 0: (run-seed (make-run problem ...)) is ~d.~%"
         (optimize:run-seed (optimize:make-run (cart-problem) :backend (local-search))))))

;;; 5. A heuristic answer judged against an exact bound ---------------------------

(defun gap-facts (solution)
  "The facts of SOLUTION that speak of its bound and gaps."
  (remove-if-not (lambda (fact)
                   (and (eq (first fact) :measured)
                        (member (second fact) '(:objective :bound :gap :relative-gap))))
                 (acceptance:answer-facts solution)))

(defun within (fraction)
  "The purpose 'the gap to the bound is at most FRACTION of the answer's
objective', as a fact."
  `((:at-most :relative-gap 0 ,fraction)))

(defun show-judgement (label judgement)
  (out "    ~a: ~:[not accepted~;accepted~]~%" label (acceptance:judgement-accepted-p judgement)))

(defun show-proven (exact bare)
  "What the bounded criteria say of EXACT, the proven answer to the cart, of a
proven answer without a gap, and of BARE, a heuristic answer without a bound."
  (let* ((problem (lex-cart-problem))
         (lex (optimize:solve problem :backend (simplex)))
         (judgements '()))
    (out "~%A proven answer passes the bounded criteria, with a gap or without one. The~%")
    (out "second problem has two objectives, (:lex ...): the most worth, then the fewest~%")
    (out "things to load. Such an answer has no gap; it is taken for its status. No facts~%")
    (out "are given, only *bounded-criteria*:~%~%")
    (out "    ~30a ~10a ~9a ~5a ~a~%" "answer" "status" "objective" "gap" "judgement")
    (loop for (label solution expected) in `(("simplex, the cart" ,exact t)
                                             ("simplex, the cart, :lex" ,lex t)
                                             ("local search, no bound" ,bare nil))
          for judgement = (acceptance:judge solution :criteria acceptance:*bounded-criteria*)
          do (push judgement judgements)
             (out "    ~30a ~10a ~9a ~5a ~:[not accepted~;accepted~]~%"
                  label (format nil "~(~s~)" (optimize:solution-status solution))
                  (optimize:solution-objective solution)
                  (format nil "~(~s~)" (optimize:solution-gap solution))
                  (check (acceptance:judgement-accepted-p judgement) expected label)))
    (check (optimize:solution-gap exact) 0 "the proven answer has a measured gap of 0")
    (check (find :gap (gap-facts lex) :key #'second) nil "the :lex answer has no gap fact")
    (check (first (optimize:solution-objective lex)) (optimize:solution-objective exact)
           "the first objective of the :lex answer is the optimum of the cart")
    (out "~%  the gap fact of the first: ~(~s~); of the second: ~(~s~)~%"
         (find :gap (gap-facts exact) :key #'second)
         (find :gap (gap-facts lex) :key #'second))
    (out "  the :lex answer: ~a~%~%" (carried (optimize:solution-values lex)))
    (indented (acceptance:judgement-explanation (second judgements)))))

(defun demo-bound ()
  (let* ((problem (cart-problem))
         (exact (optimize:solve problem :backend (simplex)))
         (optimum (optimize:solution-objective exact))
         (objective (second (optimize:problem-objective problem)))
         (relaxed (optimize:solve (cart-problem :relaxed t) :backend (simplex))))
    (out "How far an answer is from the optimum is a fact only when someone has a~%")
    (out "bound. The cart is small enough for branch and bound, so the exact simplex~%")
    (out "backend proves its optimum:~%~%")
    (out "    solution-status ~(~s~), solution-proven-p ~(~s~), worth ~a: ~a~%"
         (check (optimize:solution-status exact) :optimal "the exact answer")
         (optimize:solution-proven-p exact) optimum
         (carried (optimize:solution-values exact)))
    (out "    check-certificate ~(~s~)~%"
         (check (optimize:check-certificate problem (optimize:solution-certificate exact))
                t "the exact certificate"))
    (out "~%A cheaper bound, for a problem too large for that: implied-bounds of the~%")
    (out "objective on the same backend. It is a bound of the rows without the~%")
    (out "integrality, the relaxation:~%~%")
    (multiple-value-bind (lower upper) (optimize:implied-bounds problem objective :backend (simplex))
      (out "    implied-bounds of the objective       ~a to ~a~%" lower upper)
      (out "    the optimum with every variable real  ~a (~(~s~))~%"
           (optimize:solution-objective relaxed) (optimize:solution-status relaxed))
      (check upper (optimize:solution-objective relaxed) "implied-bounds is the relaxation" :test #'=)
      (check (>= upper optimum) t "the relaxation bounds the optimum"))
    (out "~%This run is given the proven optimum, ~a, as its :bound. The purpose: the gap to~%" optimum)
    (out "the bound is at most a tenth of the answer's worth, the fact~%")
    (out "~(~s~), judged by *bounded-criteria*:~%~%" (first (within 1/10)))
    (let ((run (optimize:make-run problem :backend (local-search) :seed 1 :bound optimum))
          (steps nil) (answer nil))
      (multiple-value-bind (solution judgement reason)
          (acceptance:advance-until-accepted run :criteria acceptance:*bounded-criteria*
                                                 :budget 3000 :facts (within 1/10))
        (setf steps (optimize:run-steps run) answer solution)
        (check reason :accepted "a relative gap of 1/10 is reached")
        (out "    reason ~(~s~) at step ~d; solution-status ~(~s~), solution-proven-p ~(~s~)~%"
             reason steps (optimize:solution-status solution) (optimize:solution-proven-p solution))
        (out "    worth ~a: ~a~%" (optimize:solution-objective solution)
             (carried (optimize:solution-values solution)))
        (out "    solution-bound ~a, solution-gap ~a~%~%"
             (optimize:solution-bound solution) (optimize:solution-gap solution))
        (out "  its facts of the objective, the bound and the gaps (answer-facts):~%~%")
        (dolist (fact (gap-facts solution)) (data fact))
        (check (fourth (find :relative-gap (gap-facts solution) :key #'second))
               (/ (optimize:solution-gap solution) (optimize:solution-objective solution))
               "the relative gap is the gap over the answer's objective" :test #'=)
        (out "~%  The relative gap is the gap over the answer's own worth: ~a / ~a.~%~%"
             (optimize:solution-gap solution) (optimize:solution-objective solution))
        (show-judgement "relative gap at most 1/10 " judgement))
      (let ((strict (acceptance:judge answer :criteria acceptance:*bounded-criteria*
                                             :facts (within 1/100))))
        (show-judgement "relative gap at most 1/100" strict)
        (check (acceptance:judgement-accepted-p strict) nil "a relative gap of 1/100 is refused")
        (out "~%")
        (indented (acceptance:judgement-explanation strict)))
      (out "~%The same answer without a bound: a new run of the same seed, advanced the~%")
      (out "same ~d steps, with no :bound.~%~%" steps)
      (let* ((bare-run (optimize:make-run problem :backend (local-search) :seed 1))
             (bare (optimize:advance bare-run :budget steps))
             (by-default (acceptance:judge bare :facts (within 1/100)))
             (bounded (acceptance:judge bare :criteria acceptance:*bounded-criteria*
                                             :facts (within 1/100))))
        (check (optimize:solution-values bare) (optimize:solution-values answer)
               "the same answer without a bound")
        (out "    worth ~a, solution-bound ~(~s~), solution-gap ~(~s~)~%"
             (optimize:solution-objective bare) (optimize:solution-bound bare)
             (optimize:solution-gap bare))
        (out "    its facts: ~{~(~s~)~^ ~}~%~%" (gap-facts bare))
        (show-judgement "relative gap at most 1/100, *default-criteria*" by-default)
        (show-judgement "relative gap at most 1/100, *bounded-criteria*" bounded)
        (check (acceptance:judgement-accepted-p by-default) t "nothing measured contradicts the limit")
        (check (acceptance:judgement-accepted-p bounded) nil "no gap was measured")
        (out "~%The default criteria accept it, though it is ~a from the optimum: no gap was~%"
             (optimize:solution-gap answer))
        (out "measured, so a limit on the gap contradicts nothing. The bounded criteria ask~%")
        (out "for the measurement or for a proof, and name both as missing:~%~%")
        (let ((explanation (acceptance:judgement-explanation bounded)))
          (check (and (search "no (:measured :gap 0 ?lo ?hi)" explanation)
                      (search "no (:status :optimal)" explanation)
                      t)
                 t "the explanation names the gap and the proof")
          (indented explanation)
          (show-proven exact bare)))
      (out "~%The run with the bound, advanced again for the stricter purpose:~%~%")
      (multiple-value-bind (solution judgement reason)
          (acceptance:advance-until-accepted run :criteria acceptance:*bounded-criteria*
                                                 :budget 3000 :facts (within 1/100))
        (out "    reason ~(~s~); run-steps ~d -> ~d; worth ~a, gap ~a; status ~(~s~), proven ~(~s~)~%"
             reason steps (optimize:run-steps run) (optimize:solution-objective solution)
             (optimize:solution-gap solution) (optimize:solution-status solution)
             (optimize:solution-proven-p solution))
        (show-judgement "relative gap at most 1/100" judgement)
        (cond ((acceptance:judgement-accepted-p judgement)
               (when (eql (optimize:solution-gap solution) 0)
                 (out "~%Its worth equals the proven optimum, and the answer is still :feasible: the~%")
                 (out "proof is the simplex backend's, the search has none.~%")))
              (t
               (out "~%The budget ended first. The answer is better and still not good enough for~%")
               (out "this purpose, and the judgement says by how much:~%~%")
               (indented (acceptance:judgement-explanation judgement))))))))

;;; 6. The three strategies ------------------------------------------------------

(defparameter *heights* #(900 700 500 400 600 800 500 200 0 300 700 1000)
  "A path over a ridge: the height at each of twelve places.")

(defun height (x)
  (svref *heights* x))

(defun ridge-problem ()
  (optimize:make-problem
   :variables `((x :kind :integer :lower 0 :upper ,(1- (length *heights*))))
   :objective '(:minimize (:function height (x)))))

(defun hollows ()
  "The places lower than both neighbours."
  (loop for x from 1 below (1- (length *heights*))
        when (and (< (height x) (height (1- x))) (< (height x) (height (1+ x))))
          collect x))

(defparameter *strategies*
  '(("hill climbing, no restarts" :patience nil)
    ("hill climbing (the defaults)")
    ("annealing, temperature 1" :strategy :annealing)
    ("annealing, temperature 300" :strategy :annealing :temperature 300)
    ("late acceptance, history 20" :strategy :late-acceptance)
    ("late acceptance, history 100" :strategy :late-acceptance :history 100))
  "(LABEL . options of the backend).")

(defun demo-strategies ()
  (let* ((problem (ridge-problem))
         (lowest (reduce #'min *heights*))
         (budget 600) (seed 5) (seeds 20))
    (out "A black box with a place to get stuck: the height along a path, an integer~%")
    (out "x, moves of one place (default-moves: ~(~s~)), the start at x = 0.~%~%"
         (optimize:default-moves problem))
    (out "    x       ~{~5d~}~%" (loop for x below (length *heights*) collect x))
    (out "    height  ~{~5d~}~%" (coerce *heights* 'list))
    (out "~%Hollows at x = ~{~d~^ and ~}; the lowest place is ~d. Between them the path~%"
         (hollows) lowest)
    (out "rises by ~d.~%"
         (- (loop for x from (first (hollows)) to (second (hollows)) maximize (height x))
            (height (first (hollows)))))
    (out "~%Seed ~d, ~d steps each; the last column counts the seeds 0 to ~d that reach~%"
         seed budget (1- seeds))
    (out "the lowest place in ~d steps.~%~%" budget)
    (out "    ~30a ~6@a ~3@a ~9@a ~8@a ~9@a ~6@a~%"
         "strategy" "height" "x" "accepted" "improved" "restarts" "seeds")
    (let ((reached '()))
      (loop for (label . options) in *strategies*
            do (let* ((run (optimize:make-run problem :backend (apply #'local-search options)
                                                      :seed seed))
                      (solution (optimize:advance run :budget budget))
                      (statistics (search:local-search-statistics run))
                      (count (loop for other below seeds
                                   count (= lowest
                                            (optimize:solution-objective
                                             (optimize:solve problem
                                                             :backend (apply #'local-search options)
                                                             :seed other :budget budget))))))
                 (push (cons label count) reached)
                 (check (optimize:solution-status solution) :feasible label)
                 (out "    ~30a ~6d ~3d ~9d ~8d ~9d ~6d~%"
                      label (optimize:solution-objective solution)
                      (cdr (first (optimize:solution-values solution)))
                      (getf statistics :accepted) (getf statistics :improvements)
                      (getf statistics :restarts) count)))
      (flet ((seeds-of (label) (cdr (assoc label reached :test #'string=)))
             (chance (temperature rise) (/ temperature (+ temperature rise))))
        (let* ((hollow (first (hollows)))
               (rise (- (height (1+ hollow)) (height hollow)))
               (cold (search:local-search-temperature (local-search :strategy :annealing)))
               (warm 300))
          (check (seeds-of "hill climbing, no restarts") 0 "no restarts: stuck in the first hollow")
          (out "~%Hill climbing takes nothing worse, so without restarts it stays in the first~%")
          (out "hollow. Annealing takes a step worse by D with the chance T / (T + D), T falling~%")
          (out "as the run goes on. The first step out of the hollow rises by ~d: at the default~%" rise)
          (out "temperature, ~d, its chance is at most ~a, and annealing reached the lowest place~%"
               cold (chance cold rise))
          (out "for ~d of ~d seeds; at ~d, a temperature of the size of the rises, at most ~a,~%"
               (seeds-of "annealing, temperature 1") seeds warm (chance warm rise))
          (out "and ~d of ~d. Hill climbing with restarts has no units to choose. Late acceptance~%"
               (seeds-of "annealing, temperature 300") seeds)
          (out "compares with the score it had HISTORY steps ago, and a longer memory carried~%")
          (out "it over the ridge: ~d seeds with 20, ~d with 100.~%"
               (seeds-of "late acceptance, history 20") (seeds-of "late acceptance, history 100")))))))

;;; 7. Failure paths --------------------------------------------------------------

(defun crowded-problem ()
  "No point: two integers up to 5 that must sum to 12."
  (optimize:make-problem
   :variables '((x :kind :integer :lower 0 :upper 5) (y :kind :integer :lower 0 :upper 5))
   :constraints '((:constraint enough (>= (+ x y) 12))
                  (:constraint apart (<= (- x y) 1)))
   :objective '(:minimize (+ x y))))

(defun demo-refuted-answer (cart)
  "The bound given to an answer in hand, SOLUTION-WITH-BOUND, when it is wrong."
  (let* ((answer (optimize:advance (optimize:make-run cart :backend (local-search) :seed 1)
                                   :budget 300))
         (exact (optimize:solve cart :backend (simplex)))
         (optimum (optimize:solution-objective exact))
         (signals 0))
    (flet ((bounded (solution bound recover)
             (handler-bind ((optimize:optimize-refuted-bound
                              (lambda (c)
                                (incf signals)
                                (out "    ~(~a~): bound ~a, objective ~a, run ~(~s~)~%"
                                     (type-of c) (optimize:optimize-refuted-bound-bound c)
                                     (optimize:optimize-refuted-bound-objective c)
                                     (check (optimize:optimize-refuted-bound-run c) nil
                                            "no run in the condition"))
                                (funcall recover c))))
               (optimize:solution-with-bound solution bound))))
      (out "    the answer: ~(~s~), worth ~a, solution-bound ~(~s~)~%~%"
           (optimize:solution-status answer) (optimize:solution-objective answer)
           (optimize:solution-bound answer))
      (let ((dropped (bounded answer 20 #'continue)))
        (check signals 1 "a refuted bound signals")
        (out "    continue:       worth ~a, solution-bound ~(~s~), solution-gap ~(~s~)~%~%"
             (optimize:solution-objective dropped)
             (check (optimize:solution-bound dropped) nil "continue leaves no bound")
             (optimize:solution-gap dropped)))
      (let ((mended (bounded answer 20 (lambda (c) (use-value optimum c)))))
        (check signals 2 "the true bound is not refuted")
        (out "    use-value ~a:   worth ~a, solution-bound ~a, solution-gap ~a~%~%"
             optimum (optimize:solution-objective mended)
             (check (optimize:solution-bound mended) optimum "use-value gives the other bound")
             (check (optimize:solution-gap mended)
                    (- optimum (optimize:solution-objective answer))
                    "the gap to the true bound")))
      (let ((same (bounded exact 20 #'continue)))
        (out "    the proven answer, worth ~a, given the same bound of 20:~%" optimum)
        (out "    signalled: ~:[no~;yes~]; the same object returned: ~:[no~;yes~]; solution-bound ~a, its optimum~%"
             (check (> signals 2) nil "a proven answer signals nothing")
             (check (eq same exact) t "a proven answer is returned as it is")
             (check (optimize:solution-bound same) optimum "its bound is its optimum"))))))

(defun demo-failures ()
  (let ((cart (cart-problem)))
    ;; a. no point
    (out "a. A problem without a point: x and y up to 5, x + y >= 12.~%~%")
    (let* ((problem (crowded-problem))
           (run (optimize:make-run problem :backend (local-search) :seed 1)))
      (multiple-value-bind (solution reason) (optimize:advance run :budget 500)
        (out "    local search, 500 steps: reason ~(~s~), solution-status ~(~s~), values ~(~s~)~%"
             reason
             (check (optimize:solution-status solution) :budget "no point: the status is :budget")
             (optimize:solution-values solution))
        (check (optimize:solution-proven-p solution) nil "and nothing is proven"))
      (multiple-value-bind (nearest broken) (optimize:run-nearest run)
        (out "    run-nearest: ~(~s~), breaking the row~p ~{~(~a~)~^, ~}~%"
             nearest (length broken) broken)
        (check broken '(enough) "the broken row"))
      (out "    the simplex backend: solution-status ~(~s~), solution-proven-p ~(~s~)~%"
           (optimize:solution-status (optimize:solve problem :backend (simplex)))
           (optimize:solution-proven-p (optimize:solve problem :backend (simplex))))
      (out "~%  The search says \"none found\"; only a prover says \"there is none\".~%"))
    ;; b. no end
    (out "~%b. An advance that nothing would end: no budget, timeout, UNTIL or ON-IMPROVE.~%~%")
    (let ((run (optimize:make-run cart :backend (local-search) :seed 1)))
      (multiple-value-bind (solution reason)
          (handler-bind ((optimize:optimize-unlimited-run
                           (lambda (c)
                             (out "    ~(~a~); restart store-value offered: ~:[no~;yes~]~%"
                                  (type-of c) (restart-there-p 'store-value c))
                             (out "    the handler stores a budget of 300~%")
                             (store-value 300 c))))
            (optimize:advance run))
        (out "    reason ~(~s~), run-steps ~d, worth ~a~%"
             reason (check (optimize:run-steps run) 300 "the stored budget")
             (optimize:solution-objective solution))))
    ;; c. an observer stops
    (out "~%c. An observer stops the run: ON-IMPROVE invokes STOP-RUN at the first cart~%")
    (out "   worth 30 or more.~%~%")
    (let* ((stopped nil)
           (run (optimize:make-run cart :backend (local-search) :seed 1
                                        :on-improve (lambda (solution)
                                                      (when (and (not stopped)
                                                                 (>= (optimize:solution-objective solution) 30))
                                                        (setf stopped t)
                                                        (optimize:stop-run))))))
      (multiple-value-bind (solution reason) (optimize:advance run :budget 400)
        (check reason :stopped "the reason of a stopped advance")
        (out "    (advance run :budget 400): reason ~(~s~), run-steps ~d, worth ~a~%"
             reason (optimize:run-steps run) (optimize:solution-objective solution)))
      (let ((before (optimize:run-steps run)))
        (multiple-value-bind (solution reason) (optimize:advance run :budget 400)
          (check (optimize:run-steps run) (+ before 400) "the stopped run goes on")
          (out "    (advance run :budget 400): reason ~(~s~), run-steps ~d, worth ~a~%"
               reason (optimize:run-steps run) (optimize:solution-objective solution)))))
    ;; d. a wrong bound
    (out "~%d. A bound the caller got wrong: the cart cannot be worth more than 20.~%~%")
    (let ((run (optimize:make-run cart :backend (local-search) :seed 1 :bound 20)))
      (out "    run-bound before: ~a~%" (optimize:run-bound run))
      (multiple-value-bind (solution reason)
          (handler-bind ((optimize:optimize-refuted-bound
                           (lambda (c)
                             (out "    ~(~a~): bound ~a, objective ~a, at step ~d~%"
                                  (type-of c) (optimize:optimize-refuted-bound-bound c)
                                  (optimize:optimize-refuted-bound-objective c)
                                  (optimize:run-steps (optimize:optimize-refuted-bound-run c)))
                             (out "    restarts offered: continue ~:[no~;yes~], use-value ~:[no~;yes~]; the handler continues~%"
                                  (restart-there-p 'continue c) (restart-there-p 'use-value c))
                             (continue c))))
            (optimize:advance run :budget 300))
        (out "    reason ~(~s~), run-steps ~d, worth ~a, run-bound after: ~(~s~), solution-gap ~(~s~)~%"
             reason (optimize:run-steps run) (optimize:solution-objective solution)
             (check (optimize:run-bound run) nil "a refuted bound is dropped")
             (optimize:solution-gap solution))
        (show-judgement "relative gap at most 1/10, *bounded-criteria*"
                        (acceptance:judge solution :criteria acceptance:*bounded-criteria*
                                                   :facts (within 1/10)))))
    ;; e. a question for a prover
    (out "~%e. A question that needs a proof: how many sacks can a loaded cart have?~%~%")
    (multiple-value-bind (lower upper)
        (handler-bind ((optimize:optimize-unsupported
                         (lambda (c)
                           (out "    implied-bounds on local search: ~(~a~), missing ~(~s~)~%"
                                (type-of c)
                                (check (optimize:optimize-unsupported-missing c) '(:exact)
                                       "what the heuristic backend lacks"))
                           (out "    restart use-backend offered: ~:[no~;yes~]; the handler takes it to the simplex backend~%"
                                (restart-there-p 'optimize:use-backend c))
                           (optimize:use-backend (simplex) c))))
          (optimize:implied-bounds cart 'sacks :backend (local-search)))
      (out "    sacks: ~a to ~a~%" lower upper))
    ;; f. the same bound on an answer
    (out "~%f. The wrong bound of d on an answer in hand: (solution-with-bound answer 20).~%~%")
      (demo-refuted-answer cart)))

;;; 8. Times ----------------------------------------------------------------------

(defun packing-problem (size)
  "A knapsack of SIZE Boolean variables, its numbers drawn from the
protocol's generator with the seed SIZE: the same problem in every run."
  (let* ((random (optimize:make-random-source size))
         (names (loop for index below size
                      collect (intern (format nil "B~4,'0d" index)
                                      '#:harness-demos-optimize-heuristic)))
         (weights (loop repeat size collect (1+ (optimize:random-integer random 20))))
         (worths (loop repeat size collect (1+ (optimize:random-integer random 30)))))
    (optimize:make-problem
     :variables (loop for name in names collect (list name :kind :boolean))
     :constraints `((:constraint hold
                     (<= (+ ,@(loop for name in names for weight in weights
                                    collect `(* ,weight ,name)))
                         ,(floor (reduce #'+ weights) 3))))
     :objective `(:maximize (+ ,@(loop for name in names for worth in worths
                                       collect `(* ,worth ,name)))))))

(defun demo-times ()
  (out "The two columns under \"measured\" are wall-clock times of this run: they differ~%")
  (out "from run to run and from machine to machine. The other columns do not: the~%")
  (out "steps are the budget and the answers are those of the seed.~%~%")
  (out "    ~34a ~6@a ~7@a ~8@a | ~10@a ~12@a~%"
       "" "" "" "" "measured" "measured")
  (out "    ~34a ~6@a ~7@a ~8@a | ~10@a ~12@a~%"
       "problem" "steps" "answer" "improved" "seconds" "steps/second")
  (flet ((row (label problem steps &rest keys)
           (let ((run (apply #'optimize:make-run problem :backend (local-search) :seed 1 keys)))
             (multiple-value-bind (seconds solution) (timed (optimize:advance run :budget steps))
               (check (optimize:run-steps run) steps label)
               (out "    ~34a ~6d ~7a ~8d | ~10,3f ~12@a~%"
                    label steps (optimize:solution-objective solution)
                    (optimize:run-improvements run) seconds
                    (if (plusp seconds) (round steps seconds) "too fast"))))))
    (row "the round, 7 stops, a black box" (round-problem) 20000
         :moves '(:swap) :hint (listed-order))
    (row "the cart, 11 variables, 2 rows" (cart-problem) 20000)
    (dolist (size '(10 100 1000))
      (row (format nil "a knapsack, ~d Booleans, 1 row" size) (packing-problem size)
           (if (> size 100) 2000 20000))))
  (out "~%A step costs in proportion to the variables and the terms of the rows, and a~%")
  (out "new incumbent costs more, because the protocol checks it exactly.~%"))

;;; run-demos ---------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 120)
        (*print-pretty* nil)
        ;; Symbols of the problems print without a package prefix.
        (*package* (find-package '#:harness-demos-optimize-heuristic))
        ;; No default backend: every call names its own.
        (optimize:*optimize-backend* nil))
    (flet ((version (system) (asdf:component-version (asdf:find-system system))))
      (out "~&optimize-protocol ~a, optimize-backend-local-search ~a, optimize-backend-simplex ~a (~a ~a)~%"
           (version "optimize-protocol") (version "optimize-backend-local-search")
           (version "optimize-backend-simplex")
           (lisp-implementation-type) (lisp-implementation-version)))
    (section "1. A black-box objective: refused by the exact backend, solved by local search"
      (demo-black-box))
    (section "2. An anytime run watched: incumbents as they come, steps, statistics"
      (demo-watch))
    (section "3. Stopped by acceptance criteria, then resumed for a stricter purpose"
      (demo-accept))
    (section "4. The same seed, the same run; one budget in two advances"
      (demo-seed))
    (section "5. A heuristic answer judged against an exact bound, and without one"
      (demo-bound))
    (section "6. The three strategies on one landscape"
      (demo-strategies))
    (section "7. Failure paths: conditions and restarts"
      (demo-failures))
    (section "8. Times: steps per second (measured)"
      (demo-times))
    (banner "Summary")
    (out "~d results checked against their expected values: ~d mismatched.~%"
         *checks* *mismatches*)
    (out "~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
         (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
