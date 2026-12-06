;;;; A tour of sat-protocol 0.5.0's certificates (egao1980/sat-protocol#12) on
;;;; the two real solvers, which log DRAT proofs since sat-backend-cdcl 0.3.0
;;;; (sat-backend-cdcl#5) and sat-backend-dpll 0.2.0 (sat-backend-dpll#2).
;;;;
;;;; Every certificate is checked by sat-protocol/conformance, which is
;;;; written apart from both backends, and every optimum is also compared with
;;;; an oracle written here (brute force or dynamic programming) and with
;;;; python-sat's RC2. A few proofs also go through drat-trim when it is found
;;;; ($SAT_DRAT_TRIM, else drat-trim on PATH). RUN-DEMOS returns NIL when a
;;;; check fails or a section stops on an error.

(in-package #:harness-demos-sat-certificates)

;;; Output and checks ---------------------------------------------------------

(defvar *checks* 0 "Results compared with their expected value.")
(defvar *mismatches* 0 "Results that differed from their expected value.")
(defvar *failed-sections* '() "Titles of sections that stopped on an error.")

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (let ((*print-pretty* nil))
      (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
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

(defun seconds-since (start)
  (/ (float (- (get-internal-real-time) start) 1d0) internal-time-units-per-second))

(defmacro timed (&body body)
  "(values seconds . BODY's values)."
  (let ((start (gensym "START")))
    `(let ((,start (get-internal-real-time)))
       (let ((values (multiple-value-list (progn ,@body))))
         (values-list (cons (seconds-since ,start) values))))))

(defun ms (seconds) (* 1000 seconds))

(defun yes (x) (if x "yes" "NO"))

;;; Backends ------------------------------------------------------------------------

(defparameter *backend-kinds* '(:dpll :cdcl))

(defun make-backend (kind)
  "A fresh backend with default parameters."
  (ecase kind
    (:dpll (make-instance 'dpll:dpll-backend))
    (:cdcl (make-instance 'cdcl:cdcl-backend))))

;;; Instances -----------------------------------------------------------------------

(defstruct (instance (:constructor %make-instance))
  name          ; short name, also the WCNF file name
  title
  formula
  objective     ; plain ((w . literal-formula) ...) or (:lex level ...)
  oracle)       ; the optimum: a number, or a list of numbers for :lex

(defun vertex (i) (sat:sat-var (list :v i)))

(defun vertex-cover (seed n m)
  "A random graph with N vertices and M edges, weights 1..9: (values edges
weights)."
  (let ((rng (conf:make-rng seed)) (edges '()))
    (loop while (< (length edges) m)
          do (let ((a (conf:rng-int rng n)) (b (conf:rng-int rng n)))
               (when (/= a b)
                 (pushnew (list (min a b) (max a b)) edges :test #'equal))))
    (values (nreverse edges)
            (loop repeat n collect (1+ (conf:rng-int rng 9))))))

(defun cover-brute (n edges weights)
  "The least weight of a vertex cover, by enumerating all 2^N subsets."
  (let ((masks (mapcar (lambda (e) (logior (ash 1 (first e)) (ash 1 (second e)))) edges))
        (best nil))
    (dotimes (mask (expt 2 n) best)
      (when (every (lambda (e) (logtest mask e)) masks)
        (let ((w (loop for i below n for wi in weights when (logbitp i mask) sum wi)))
          (when (or (null best) (< w best)) (setf best w)))))))

(defun cover-instance ()
  (multiple-value-bind (edges weights) (vertex-cover 615 20 40)
    (%make-instance
     :name "cover" :title "weighted vertex cover, 20 vertices, 40 edges, weights 1-9"
     :formula (sat:sat-and* (loop for (a b) in edges
                                  collect (sat:sat-or (vertex a) (vertex b))))
     :objective (loop for i from 0 for w in weights collect (cons w (vertex i)))
     :oracle (cover-brute 20 edges weights))))

(defun chain-instance ()
  (let ((chain (first (conf:random-chains 12 1 :positions 10 :max-labels 3 :min-labels 3 :levels 1 :max-cost 4))))
    (%make-instance
     :name "chain" :title "weighted labelling chain, 10 positions, 3 labels"
     :formula (conf:chain-formula chain)
     :objective (conf:chain-objective chain)
     :oracle (first (conf:chain-dp chain)))))

(defun lex-instance (&optional (positions 6))
  (let ((chain (first (conf:random-chains 615 1 :positions positions :max-labels 3 :min-labels 3
                                                 :levels 2 :max-cost 4))))
    (%make-instance
     :name (if (= positions 6) "lex" (format nil "lex~d" positions))
     :title (format nil "two-level (:lex) labelling chain, ~d positions, 3 labels" positions)
     :formula (conf:chain-formula chain)
     :objective (conf:chain-lex-objective chain)
     :oracle (conf:chain-dp chain))))

(defun lex-p (objective) (and (consp objective) (eq (first objective) :lex)))

(defun model-cost (objective model)
  "OBJECTIVE's cost under MODEL (name . value), recomputed here."
  (flet ((level-cost (level)
           (loop for (w . lit) in level
                 for v = (cdr (assoc (sat:literal-name lit) model :test #'equal))
                 when (if (sat:literal-positive-p lit) v (not v)) sum w)))
    (if (lex-p objective)
        (mapcar #'level-cost (rest objective))
        (level-cost objective))))

;;; Certificates: shapes ------------------------------------------------------------

(defun proof-lines (record) (if record (length (sat:proof-record-lines record)) 0))

(defun cert-lines (certificate)
  "The proof length per level, as text."
  (format nil "~{~a~^+~}" (mapcar #'proof-lines (sat:certificate-proofs certificate))))

(defun checked (fn certificate)
  "(values verdict seconds reason detail) of FN on CERTIFICATE."
  (multiple-value-bind (secs ok reason detail) (timed (funcall fn certificate))
    (values ok secs reason detail)))

;;; 1 and 2. Optimum certificates ---------------------------------------------------

(defvar *certificates* '()
  "(name kind strategy certificate), from sections 1 and 2.")

(defun optimum-rows (instance &key (kinds *backend-kinds*))
  (out "~a~%  oracle optimum ~a (~a)~%"
       (instance-title instance) (instance-oracle instance)
       (if (string= (instance-name instance) "cover") "brute force over 2^20 subsets"
           "dynamic programming"))
  (out "  ~5a ~17a ~9a ~4a ~9a ~9a ~9a ~9a ~6a~%"
       "" "strategy" "cost" "opt" "plain ms" "+cert ms" "lines" "check ms" "check")
  (dolist (kind kinds)
    (dolist (strategy conf:*strategies*)
      (let ((f (instance-formula instance)) (o (instance-objective instance)))
        (let ((plain (timed (sat:minimize f o :backend (make-backend kind)
                                              :strategy strategy :timeout 60))))
          (multiple-value-bind (secs model cost optimal-p certificate)
              (timed (sat:minimize f o :backend (make-backend kind) :strategy strategy
                                       :timeout 60 :certificate t))
            (multiple-value-bind (ok check-secs reason detail)
                (if certificate
                    (checked #'conf:check-optimum-certificate certificate)
                    (values nil 0 :no-certificate nil))
              (out "  ~5a ~17s ~9a ~4a ~9,1f ~9,1f ~9a ~9,1f ~a~@[ ~s~]~@[ ~s~]~%"
                   kind strategy (format nil "~a" cost) (yes optimal-p)
                   (ms plain) (ms secs) (if certificate (cert-lines certificate) "-")
                   (ms check-secs) (if ok "T" "REFUSED") reason detail)
              (check cost (instance-oracle instance)
                     (format nil "~a ~a ~a cost" (instance-name instance) kind strategy))
              (check (model-cost o model) cost
                     (format nil "~a ~a ~a cost recomputed" (instance-name instance) kind strategy))
              (check optimal-p t (format nil "~a ~a ~a optimal-p" (instance-name instance) kind strategy))
              (check ok t (format nil "~a ~a ~a certificate" (instance-name instance) kind strategy))
              (when certificate
                (check (sat:certificate-costs certificate)
                       (if (listp cost) cost (list cost))
                       "certificate costs")
                (push (list (instance-name instance) kind strategy certificate)
                      *certificates*)))))))))

(defun demo-optimum ()
  (out "MINIMIZE :CERTIFICATE T returns a fourth value. Each row runs MINIMIZE twice on a
fresh backend, without and with :CERTIFICATE T, then CHECK-OPTIMUM-CERTIFICATE.
lines: DRAT lines of the proof that no model costs less (one search per level of
positive cost, whatever strategy found the optimum).~%~%")
  (optimum-rows (cover-instance))
  (out "~%")
  (optimum-rows (chain-instance))
  (let ((c (fourth (find-if (lambda (e) (and (equal (first e) "cover") (eq (second e) :cdcl)))
                            *certificates*))))
    (out "~%One certificate (cover, CDCL, ~(~s~)):~%  ~a~%" (third (find c *certificates* :key #'fourth)) c)
    (out "  cnf ~d vars / ~d clauses, objective ~d entries, encoding ~s, costs ~s~%"
         (sat:cnf-variable-count (sat:certificate-cnf c)) (sat:cnf-clause-count (sat:certificate-cnf c))
         (length (sat:certificate-objective c)) (sat:certificate-encoding c) (sat:certificate-costs c))
    (let ((r (first (sat:certificate-proofs c))))
      (out "  proof: ~a, status ~s, bound problem ~d clauses (~d more than the CNF)~%"
           r (sat:proof-record-status r) (sat:cnf-clause-count (sat:proof-record-cnf r))
           (- (sat:cnf-clause-count (sat:proof-record-cnf r))
              (sat:cnf-clause-count (sat:certificate-cnf c)))))))

(defun demo-lex ()
  (out "(:lex level1 level2): one proof per level of positive cost. Level 2's bound
problem fixes level 1 at its optimum.~%~%")
  (optimum-rows (lex-instance 6))
  (out "~%")
  (optimum-rows (lex-instance 8) :kinds '(:cdcl))
  (let* ((c (find-certificate "lex8" :cdcl :core-guided))
         (bound (sat:proof-record-cnf (second (sat:certificate-proofs c))))
         (b (make-backend :dpll)))
    (multiple-value-bind (secs model sat) (timed (sat:solve bound :backend b))
      (declare (ignore model))
      (out "~%8 positions on DPLL: no rows. MINIMIZE itself proves (12 22), but the
certificate's level-2 bound problem (~d vars, ~d clauses) is hard for DPLL.
SOLVE on it without a sink: ~a after ~d decisions, ~,1f s. With the
certificate's collector the run exhausts SBCL's 1 GB heap, and :timeout does
not reach the certificate searches: egao1980/sat-protocol#16.~%"
           (sat:cnf-variable-count bound) (sat:cnf-clause-count bound)
           (if sat "SAT" "UNSAT") (getf (dpll:dpll-backend-statistics b) :decisions) secs)
      (check sat nil "lex8 level-2 bound is UNSAT on DPLL"))))

;;; 3. Core certificates -------------------------------------------------------------

(defun core-problem ()
  "The cover graph, eight 'not picked' pins and two named budget rules."
  (multiple-value-bind (edges weights) (vertex-cover 615 20 40)
    (let* ((formula (sat:sat-and* (loop for (a b) in edges
                                        collect (sat:sat-or (vertex a) (vertex b)))))
           (pins (loop for i in '(0 3 5 8 11 13 16 19) collect (sat:sat-not (vertex i))))
           (named (list (cons "at most 11 picked"
                              (sat:sat-at-most-k (loop for i below 20 collect (vertex i)) 11))
                        (cons "weight at most 60"
                              (sat:sat-pb-at-most (loop for i from 0 for w in weights
                                                        collect (cons w (vertex i)))
                                                  60)))))
      (values formula pins named edges))))

(defun core-label (x)
  (if (stringp x) x (format nil "-v~d" (second (sat:literal-name x)))))

(defun core-unsat-p (formula core named kind)
  "True when FORMULA under CORE (pins and rule names) is UNSAT."
  (let ((pins (remove-if #'stringp core))
        (rules (loop for x in core when (stringp x) collect (cdr (assoc x named :test #'string=)))))
    (not (nth-value 1 (sat:solve (sat:sat-and* (cons formula rules))
                                 :assumptions pins :backend (make-backend kind))))))

(defvar *core-certificate* nil)

(defun demo-core ()
  (multiple-value-bind (formula pins named) (core-problem)
    (out "The cover graph of section 1, with eight pins (vertex not picked) as
assumptions and two named rules. UNSAT-CORE :CERTIFICATE T returns a third value;
its CNF holds the selector clauses of the named rules, its inputs are the pins then
the selectors.~%~%")
    (out "  ~5a ~8a ~5a ~6a ~5a ~6a ~7a ~a~%"
         "" "minimal" "size" "inputs" "lines" "ms" "check" "core")
    (dolist (kind *backend-kinds*)
      (dolist (minimal '(t nil))
        (multiple-value-bind (secs core unsat certificate)
            (timed (sat:unsat-core formula :assumptions pins :named named :minimal minimal
                                           :backend (make-backend kind) :certificate t))
          (multiple-value-bind (ok check-secs reason detail)
              (checked #'conf:check-core-certificate certificate)
            (declare (ignore check-secs))
            (out "  ~5a ~8a ~5d ~6d ~5d ~6,1f ~7a ~{~a~^, ~}~@[ ~s~]~@[ ~s~]~%"
                 kind (if minimal "t" "nil") (length core)
                 (length (sat:certificate-inputs certificate))
                 (proof-lines (sat:certificate-proof certificate)) (ms secs)
                 (if ok "T" "REFUSED") (mapcar #'core-label core) reason detail)
            (check unsat t "core: unsat")
            (check ok t (format nil "core certificate ~a minimal ~a" kind minimal))
            (check (length (sat:certificate-core certificate)) (length core) "core length")
            (check (core-unsat-p formula core named kind) t "core is UNSAT on its own")
            (when minimal
              (check (loop for x in core
                           never (core-unsat-p formula (remove x core) named kind))
                     t "dropping any member makes it SAT")
              (when (eq kind :cdcl) (setf *core-certificate* certificate)))))))
    (out "~%Every core is checked here too: UNSAT under the core alone (SOLVE with
those pins and rules), and for :minimal t, SAT once any one member is dropped.~%")))

;;; 4. Damaged certificates ----------------------------------------------------------

(defun copy-optimum (c &rest changes)
  (apply #'make-instance 'sat:optimum-certificate
         (append changes
                 (list :cnf (sat:certificate-cnf c) :assumptions (sat:certificate-assumptions c)
                       :objective (sat:certificate-objective c) :literals (sat:certificate-literals c)
                       :costs (sat:certificate-costs c) :encoding (sat:certificate-encoding c)
                       :proofs (sat:certificate-proofs c)))))

(defun copy-core (c &rest changes)
  (apply #'make-instance 'sat:core-certificate
         (append changes
                 (list :cnf (sat:certificate-cnf c) :inputs (sat:certificate-inputs c)
                       :core (sat:certificate-core c) :proof (sat:certificate-proof c)))))

(defun refused (label fn certificate &rest args)
  (multiple-value-bind (ok reason detail) (apply fn certificate args)
    (let ((*print-pretty* nil) (*print-length* 6))
      (out "  ~60a -> ~:[T~;refused~]~@[ ~s~]~@[ ~s~]~%" label (not ok) reason detail))
    (check ok nil label)))

(defun find-certificate (name kind strategy)
  (fourth (find-if (lambda (e) (and (equal (first e) name) (eq (second e) kind)
                                    (eq (third e) strategy)))
                   *certificates*)))

(defun demo-damaged ()
  (let* ((good (find-certificate "cover" :cdcl :core-guided))
         (lex (find-certificate "lex" :cdcl :core-guided))
         (cost (first (sat:certificate-costs good)))
         (literals (sat:certificate-literals good))
         (objective (sat:certificate-objective good))
         (proof (first (sat:certificate-proofs good)))
         (lines (sat:proof-record-lines proof)))
    (out "The cover certificate of section 1 (CDCL, :core-guided, cost ~d, ~d proof lines)
and the :lex one, changed one way at a time. CHECK-OPTIMUM-CERTIFICATE -> T, or
(values NIL reason detail).~%~%" cost (length lines))
    (out "  ~60a -> ~a~%" "unchanged" (conf:check-optimum-certificate good))
    ;; A model literal flipped: a vertex in the cover dropped, so an edge is open.
    (let* ((picked (find-if (lambda (l) (and (plusp l) (find l objective :key #'cdr))) literals))
           (flipped (substitute (- picked) picked literals)))
      (refused "a picked vertex dropped from the model" #'conf:check-optimum-certificate
               (copy-optimum good :literals flipped)))
    ;; An objective variable left out of the model.
    (refused "an objective variable missing from the model" #'conf:check-optimum-certificate
             (copy-optimum good :literals (remove (cdr (first objective)) literals :key #'abs)))
    (refused (format nil "claimed cost ~d instead of ~d" (1- cost) cost)
             #'conf:check-optimum-certificate (copy-optimum good :costs (list (1- cost))))
    (refused "proof missing (NIL for a level of positive cost)"
             #'conf:check-optimum-certificate (copy-optimum good :proofs (list nil)))
    (refused (format nil "proof cut to its first ~d of ~d lines" (floor (length lines) 2) (length lines))
             #'conf:check-optimum-certificate
             (copy-optimum good :proofs (list (subseq lines 0 (floor (length lines) 2)))))
    (refused "a unit clause (pick v0) added before the proof"
             #'conf:check-optimum-certificate
             (copy-optimum good :proofs (list (cons (list :add (cdr (first objective))) lines))))
    ;; A worse model (one more vertex picked) with the old proof: the old proof
    ;; refutes "cost <= c-1", not "cost <= c'-1".
    (let* ((unpicked (find-if (lambda (l) (and (minusp l) (find (- l) objective :key #'cdr))) literals))
           (worse (substitute (- unpicked) unpicked literals))
           (worse-cost (+ cost (car (find (- unpicked) objective :key #'cdr)))))
      (refused (format nil "a worse model (cost ~d) with the optimum's proof" worse-cost)
               #'conf:check-optimum-certificate
               (copy-optimum good :literals worse :costs (list worse-cost)))
      (out "  ~60a -> ~s~%" "CERTIFY-OPTIMUM on that worse model"
           (sat:certify-optimum (make-backend :cdcl) (sat:certificate-cnf good) objective worse))
      (check (sat:certify-optimum (make-backend :cdcl) (sat:certificate-cnf good) objective worse)
             nil "certify-optimum on a worse model"))
    (refused "encoding changed to :sequential (bound rebuilt differently)"
             #'conf:check-optimum-certificate (copy-optimum good :encoding :sequential))
    (when lex
      (destructuring-bind (p1 p2) (sat:certificate-proofs lex)
        (out "  ~60a -> ~a~%" "lex: unchanged" (conf:check-optimum-certificate lex))
        (when (and p1 p2)
          (refused "lex: the two level proofs swapped"
                   #'conf:check-optimum-certificate (copy-optimum lex :proofs (list p2 p1))))
        (refused "lex: level 2 claimed one lower"
                 #'conf:check-optimum-certificate
                 (copy-optimum lex :costs (list (first (sat:certificate-costs lex))
                                                (1- (second (sat:certificate-costs lex))))))))
    (let* ((core *core-certificate*)
           (members (sat:certificate-core core))
           (inputs (sat:certificate-inputs core)))
      (out "~%The minimal core certificate of section 3 (CDCL), at index level: core ~s,~%inputs ~s (the eight pins, then the two rule selectors).~%~%"
           members inputs)
      (out "  ~60a -> ~a~%" "unchanged" (conf:check-core-certificate core))
      (refused "a member that is not an input (99)"
               #'conf:check-core-certificate (copy-core core :core (cons 99 members)))
      (refused (format nil "checked against inputs without ~d" (first members))
               #'conf:check-core-certificate core :inputs (remove (first members) inputs))
      (refused (format nil "core without ~d, same proof" (first members))
               #'conf:check-core-certificate (copy-core core :core (rest members)))
      ;; Swap each other input in for the first member. The checker judges the
      ;; claim: it must accept exactly the swaps that are UNSAT cores too
      ;; (decided here by a fresh SOLVE on the CNF plus the core as units).
      (let ((cnf (sat:certificate-cnf core)) (accepted '()) (refused-list '()) (agree t))
        (dolist (other (remove-if (lambda (i) (member i members)) inputs))
          (let* ((swapped (cons other (rest members)))
                 (ok (conf:check-core-certificate (copy-core core :core swapped)))
                 (unsat (not (nth-value 1 (sat:solve (conf:clauses->cnf
                                                      (append (sat:cnf-clauses cnf)
                                                              (mapcar #'list swapped))
                                                      (sat:cnf-variable-count cnf))
                                                     :backend (make-backend :cdcl))))))
            (if ok (push other accepted) (push other refused-list))
            (unless (eq (and ok t) unsat) (setf agree nil))
            (check (and ok t) unsat (format nil "swap ~d: verdict against a fresh SOLVE" other))))
        (out "  ~60a -> T for ~s, refused for ~s~%"
             (format nil "each other input swapped in for ~d, same proof" (first members))
             (reverse accepted) (reverse refused-list))
        (out "  ~60a    accepted exactly the swaps a fresh SOLVE finds UNSAT: ~a~%" "" (yes agree)))
      (out "  ~60a -> ~s~%" (format nil "CERTIFY-CORE on the core without ~d" (first members))
           (sat:certify-core (make-backend :cdcl) (sat:certificate-cnf core) inputs (rest members)))
      (check (sat:certify-core (make-backend :cdcl) (sat:certificate-cnf core) inputs (rest members))
             nil "certify-core on a satisfiable core"))))

;;; 5. Conditions -------------------------------------------------------------------

(defun demo-conditions ()
  (let ((instance (cover-instance))
        (plain (make-instance 'conf:reference-backend :propagate t)))
    (out "conf:reference-backend without :proof has features ~s.~%"
         (sat:backend-features plain))
    (handler-case (sat:minimize (instance-formula instance) (instance-objective instance)
                                :backend plain :certificate t)
      (sat:sat-proof-unsupported (c)
        (out "  MINIMIZE :certificate t, unhandled -> ~s~%    ~a~%" (type-of c) c)
        (check (type-of c) 'sat:sat-proof-unsupported "unsupported")))
    (handler-case (sat:unsat-core (sat:sat-and (sat:sat-var :a) (sat:sat-not (sat:sat-var :a)))
                                  :backend plain :certificate t)
      (sat:sat-proof-unsupported (c)
        (out "  UNSAT-CORE :certificate t, unhandled -> ~s, backend ~a~%"
             (type-of c) (type-of (sat:sat-proof-unsupported-backend c)))
        (check (type-of c) 'sat:sat-proof-unsupported "unsupported core")))
    (let ((values (multiple-value-list
                   (handler-bind ((sat:sat-proof-unsupported
                                    (lambda (c)
                                      (out "  handler-bind: ~s, invoking CONTINUE~%" (type-of c))
                                      (invoke-restart 'continue))))
                     (sat:minimize (instance-formula instance) (instance-objective instance)
                                   :backend plain :certificate t :strategy :core-guided)))))
      (out "  MINIMIZE with CONTINUE -> ~d values: cost ~s, optimal-p ~s, certificate ~s~%"
           (length values) (second values) (third values) (fourth values))
      (check (second values) (instance-oracle instance) "continue: cost")
      (check (fourth values) nil "continue: no certificate"))
    (out "~%Front ends with :certificate t on CDCL:~%")
    (let* ((unsat (sat:sat-and (sat:sat-var :a) (sat:sat-not (sat:sat-var :a))))
           (values (multiple-value-list
                    (sat:minimize unsat (list (cons 1 (sat:sat-var :a)))
                                  :backend (make-backend :cdcl) :certificate t))))
      (out "  MINIMIZE of an UNSAT problem -> ~s (still exactly two values)~%" values)
      (check values '(nil nil) "minimize unsat"))
    (let ((values (multiple-value-list
                   (sat:unsat-core (sat:sat-or (sat:sat-var :a) (sat:sat-var :b))
                                   :assumptions (list (sat:sat-not (sat:sat-var :a)))
                                   :backend (make-backend :cdcl) :certificate t))))
      (out "  UNSAT-CORE of a SAT problem -> ~s~%" values)
      (check values '(nil nil) "unsat-core sat"))
    (let ((instance (chain-instance)))
      (multiple-value-bind (model cost optimal-p certificate)
          (sat:minimize (instance-formula instance) (instance-objective instance)
                        :backend (make-backend :dpll) :budget 40 :certificate t)
        (declare (ignore model))
        (out "  MINIMIZE :budget 40 on the chain (DPLL) -> cost ~s, optimal-p ~s, certificate ~s~%"
             cost optimal-p certificate)
        (check (and (not optimal-p) (null certificate)) t "no certificate without a proven optimum")))
    (out "  CERTIFY-OPTIMUM / CERTIFY-CORE on a false claim -> NIL (section 4)~%")))

;;; 6. Proofs of the real solvers ---------------------------------------------------

(defun php-cnf (pigeons holes)
  (multiple-value-bind (clauses n) (conf:pigeonhole pigeons holes)
    (conf:clauses->cnf clauses n)))

(defun random-cnfs (seed n count)
  "COUNT random 3-SAT CNFs at ratio 4.26 over N variables."
  (let ((rng (conf:make-rng seed)))
    (loop repeat count
          collect (conf:clauses->cnf (conf:random-3sat rng n (round (* 4.26 n))) n))))

(defun logged (kind cnf)
  "(values record sat seconds) of SOLVE on CNF with a collector."
  (let ((c (sat:make-proof-collector)))
    (multiple-value-bind (secs model sat) (timed (sat:solve cnf :backend (make-backend kind) :proof c))
      (declare (ignore model))
      (values (first (sat:proof-records c)) sat secs))))

(defun line-counts (record)
  (let ((lines (sat:proof-record-lines record)))
    (values (count :add lines :key #'car) (count :delete lines :key #'car))))

(defparameter *proof-instances*
  (list (list "PHP(5,4)" (lambda () (php-cnf 5 4)))
        (list "PHP(6,5)" (lambda () (php-cnf 6 5)))
        (list "PHP(7,6)" (lambda () (php-cnf 7 6)))
        (list "3-SAT n=40 #1" (lambda () (first (random-cnfs 426 40 4))))
        (list "3-SAT n=40 #2" (lambda () (second (random-cnfs 426 40 4))))
        (list "3-SAT n=40 #3" (lambda () (third (random-cnfs 426 40 4))))
        (list "3-SAT n=40 #4" (lambda () (fourth (random-cnfs 426 40 4))))))

(defvar *solver-proofs* '() "(label kind record) of UNSAT proofs from section 6.")

(defun demo-proofs ()
  (out "SOLVE :proof with a collector on each backend; the record goes to
CHECK-PROOF-RECORD (UNSAT: CHECK-UNSAT-PROOF of its lines, SAT: CHECK-MODEL).
DPLL logs one clause per refuted branch and one RAT clause per pure literal; CDCL
its learnt clauses, the clauses a reduction drops, and the final clause.~%~%")
  (out "  ~14a ~5a ~6a ~8a ~8a ~9a ~9a ~a~%"
       "" "" "answer" "adds" "deletes" "solve ms" "check ms" "check")
  (dolist (entry *proof-instances*)
    (destructuring-bind (label make) entry
      (let ((statuses '()))
        (dolist (kind *backend-kinds*)
          (multiple-value-bind (record sat secs) (logged kind (funcall make))
            (multiple-value-bind (adds deletes) (line-counts record)
              (multiple-value-bind (check-secs ok line why) (timed (conf:check-proof-record record))
                (out "  ~14a ~5a ~6a ~8d ~8d ~9,1f ~9,1f ~:[REFUSED ~s ~s~;T~]~%"
                     label kind (if sat "SAT" "UNSAT") adds deletes (ms secs) (ms check-secs)
                     ok line why)
                (check ok t (format nil "~a ~a proof" label kind))
                (push sat statuses)
                (unless sat (push (list label kind record) *solver-proofs*))))))
        (check (first statuses) (second statuses) (format nil "~a: both backends agree" label)))))
  (setf *solver-proofs* (nreverse *solver-proofs*))
  (out "~%Damaged proofs, PHP(6,5):~%")
  (dolist (kind *backend-kinds*)
    (let* ((record (third (find-if (lambda (e) (and (equal (first e) "PHP(6,5)") (eq (second e) kind)))
                                   *solver-proofs*)))
           (cnf (sat:proof-record-cnf record))
           (lines (sat:proof-record-lines record))
           (bogus (list :add 1 2))
           (half (subseq lines 0 (floor (length lines) 2))))
      (flet ((show (label ok line why)
               (out "  ~5a ~46a -> ~:[refused ~s ~s~;T~]~%" kind label ok line why)
               (check ok nil (format nil "~a ~a" kind label))))
        (multiple-value-call #'show "(1 2) added first: not implied"
          (conf:check-unsat-proof cnf (cons bogus lines)))
        (multiple-value-call #'show (format nil "first ~d of ~d lines" (length half) (length lines))
          (conf:check-unsat-proof cnf half))
        (multiple-value-call #'show "against PHP(6,5) without pigeon 1's clause"
          (conf:check-unsat-proof (rest (sat:cnf-clauses cnf)) lines))
        (multiple-value-call #'show "an :add line with a 0 literal"
          (conf:check-unsat-proof cnf (cons (list :add 1 0) lines)))))))

;;; 7. Timing ----------------------------------------------------------------------

(defun best-of (n thunk)
  (loop repeat n minimize (funcall thunk)))

(defun solve-seconds (kind cnf proof)
  "Best of three SOLVE times on a fresh backend, PROOF: :none, :collector, :text."
  (best-of 3 (lambda ()
               (let ((sink (ecase proof
                             (:none nil)
                             (:collector (sat:make-proof-collector))
                             (:text (sat:make-drat-sink (make-broadcast-stream))))))
                 (timed (if sink
                            (sat:solve cnf :backend (make-backend kind) :proof sink)
                            (sat:solve cnf :backend (make-backend kind))))))))

(defun demo-timing ()
  (out "Best of three SOLVE times, fresh backend each run: no sink, a collector, DRAT
text into a null stream. Then the proof's lines and one CHECK-UNSAT-PROOF.~%~%")
  (out "  ~16a ~5a ~6a ~9a ~9a ~9a ~6a ~8a ~a~%"
       "" "" "answer" "none ms" "coll. ms" "text ms" "ratio" "lines" "check ms")
  (let ((instances
          (append (list (list "PHP(7,6)" (php-cnf 7 6) '(:dpll :cdcl))
                        (list "PHP(8,7)" (php-cnf 8 7) '(:dpll :cdcl))
                        (list "PHP(9,8)" (php-cnf 9 8) '(:dpll)))
                  (loop for cnf in (random-cnfs 4260 100 4) for i from 1
                        collect (list (format nil "3-SAT n=100 #~d" i) cnf '(:dpll :cdcl)))
                  (loop for cnf in (subseq (random-cnfs 4260 150 2) 0 2) for i from 1
                        collect (list (format nil "3-SAT n=150 #~d" i) cnf '(:cdcl))))))
    (loop for (label cnf kinds) in instances
          do (dolist (kind kinds)
               (let ((none (solve-seconds kind cnf :none))
                     (coll (solve-seconds kind cnf :collector))
                     (text (solve-seconds kind cnf :text)))
                 (multiple-value-bind (record sat) (logged kind cnf)
                   (let* ((lines (proof-lines record))
                          (check-secs (when (and (not sat) (<= lines 20000))
                                        (multiple-value-bind (secs ok) (timed (conf:check-proof-record record))
                                          (check ok t (format nil "~a ~a timing proof" label kind))
                                          secs))))
                     (out "  ~16a ~5a ~6a ~9,1f ~9,1f ~9,1f ~6,2f ~8d ~:[-~;~:*~,1f~]~%"
                          label kind (if sat "SAT" "UNSAT") (ms none) (ms coll) (ms text)
                          (if (plusp none) (/ coll none) 0) lines
                          (and check-secs (ms check-secs))))))))
    (out "~%ratio: collector time over no-sink time. check ms: sat-protocol/conformance's
checker (plain Lisp, a full pass over the clause store per propagation step), run
on UNSAT proofs of at most 20,000 lines.~%")))

;;; 8. drat-trim --------------------------------------------------------------------

(defvar *work-dir* nil)

(defun work-file (name)
  (merge-pathnames name *work-dir*))

(defun drat-trim-program ()
  (let ((env (uiop:getenv "SAT_DRAT_TRIM")))
    (if (and env (plusp (length env))) env "drat-trim")))

(defun drat-trim (label problem lines)
  "Run drat-trim on PROBLEM (a CNF) and LINES (a list or a record): its s line."
  (let ((cnf-file (work-file (format nil "~a.cnf" label)))
        (drat-file (work-file (format nil "~a.drat" label))))
    (with-open-file (s cnf-file :direction :output :if-exists :supersede)
      (sat:write-dimacs problem s))
    (with-open-file (s drat-file :direction :output :if-exists :supersede)
      (sat:write-drat lines s))
    (multiple-value-bind (code output)
        (stack-process:run (list (drat-trim-program) (namestring cnf-file) (namestring drat-file))
                           :timeout 120 :output :string :error-output nil)
      (declare (ignore code))
      (let ((line (find-if (lambda (l) (and (> (length l) 2) (string= "s " l :end2 2)))
                           (uiop:split-string output :separator '(#\Newline #\Return)))))
        (or line "(no s line)")))))

(defun drat-trim-available-p ()
  (handler-case (progn (stack-process:run (list (drat-trim-program) "--help") :timeout 10 :output nil :error-output nil) t)
    (error () nil)))

(defun demo-drat-trim ()
  (unless (drat-trim-available-p)
    (out "drat-trim not found ($SAT_DRAT_TRIM, PATH): section skipped.~%")
    (return-from demo-drat-trim))
  (out "drat-trim (backward checking, written in C, apart from sat-protocol). Each proof
is written with WRITE-DRAT next to PROOF-RECORD-PROBLEM (the record's CNF plus its
assumptions as units) in DIMACS.~%~%")
  (flet ((row (label problem lines expected)
           (let ((verdict (drat-trim label problem lines)))
             (out "  ~48a ~a~%" label verdict)
             (check verdict expected label))))
    (loop for (label kind record) in *solver-proofs*
          do (row (format nil "~a ~(~a~) solver proof" label kind)
                  (sat:proof-record-problem record) record "s VERIFIED"))
    (loop for name in '("cover" "chain" "lex")
          do (dolist (kind *backend-kinds*)
               (let ((c (find-certificate name kind :core-guided)))
                 (loop for proof in (sat:certificate-proofs c) for level from 1
                       when proof
                         do (row (format nil "~a ~(~a~) :core-guided cert. level ~d" name kind level)
                                 (sat:proof-record-problem proof) proof "s VERIFIED")))))
    (let ((core-proof (sat:certificate-proof *core-certificate*)))
      (row "minimal core certificate (cdcl)" (sat:proof-record-problem core-proof) core-proof
           "s VERIFIED"))
    (let* ((record (third (find-if (lambda (e) (and (equal (first e) "PHP(6,5)") (eq (second e) :cdcl)))
                                   *solver-proofs*)))
           (cnf (sat:proof-record-problem record))
           (weak (sat:make-cnf)))
      (loop for i from 1 to (sat:cnf-variable-count cnf) do (sat:cnf-ensure-variable weak i))
      (dolist (c (rest (sat:cnf-clauses cnf))) (sat:cnf-add-clause weak c))
      (row "PHP(6,5) cdcl proof, pigeon 1's clause dropped" weak record "s NOT VERIFIED"))))

;;; 9. python-sat RC2 ----------------------------------------------------------------

(defun write-wcnf (path certificate)
  "The certificate's CNF and assumptions as hard clauses, its objective as soft
unit clauses. A :lex objective becomes one weighted sum, level 1 weighted by
1 + the most level 2 can cost. Returns that multiplier (1 for a plain one)."
  (let* ((objective (sat:certificate-objective certificate))
         (levels (if (lex-p objective) (rest objective) (list objective)))
         (multipliers (let ((m 1) (ms '()))
                        (dolist (level (reverse levels) ms)
                          (push m ms)
                          (setf m (* m (1+ (reduce #'+ level :key #'car)))))))
         (softs (loop for level in levels for m in multipliers
                      nconc (loop for (w . lit) in level collect (cons (* w m) (- lit)))))
         (hard (append (sat:cnf-clauses (sat:certificate-cnf certificate))
                       (mapcar #'list (sat:certificate-assumptions certificate))))
         (top (1+ (reduce #'+ softs :key #'car))))
    (with-open-file (s path :direction :output :if-exists :supersede)
      (format s "p wcnf ~d ~d ~d~%" (sat:cnf-variable-count (sat:certificate-cnf certificate))
              (+ (length hard) (length softs)) top)
      (dolist (c hard) (format s "~d ~{~d ~}0~%" top c))
      (dolist (soft softs) (format s "~d ~d 0~%" (car soft) (cdr soft))))
    (first multipliers)))

(defun decode-cost (cost multiplier lexp)
  (if lexp (multiple-value-list (floor cost multiplier)) cost))

(defun demo-rc2 ()
  (let ((files '()) (expected '()))
    (dolist (name '("cover" "chain" "lex" "lex8"))
      (let* ((c (find-certificate name :cdcl :core-guided))
             (file (work-file (format nil "~a.wcnf" name)))
             (m (write-wcnf file c)))
        (push (namestring file) files)
        (push (list name m (lex-p (sat:certificate-objective c))
                    (let ((costs (sat:certificate-costs c)))
                      (if (rest costs) costs (first costs))))
              expected)))
    (setf files (nreverse files) expected (nreverse expected))
    (out "Each optimum's CNF (the certificate's, after TO-CNF) goes to a WCNF file: the
CNF and assumptions as hard clauses, each objective entry (w . l) as the soft
clause -l with weight w. The :lex objective becomes one sum, level 1 times
(1 + level 2's total), decoded after. RC2 (python-sat) runs on the files:
uv run --with python-sat python python/rc2.py ...~%~%")
    (multiple-value-bind (code output error)
        (handler-case
            (stack-process:run (list* "uv" "run" "--quiet" "--with" "python-sat" "python"
                                      (namestring (asdf:system-relative-pathname
                                                   "harness-demos-sat-certificates" "python/rc2.py"))
                                      files)
                               :timeout 300 :output :string :error-output :string)
          (error (e) (values -1 "" (princ-to-string e))))
      (unless (eql code 0)
        (out "RC2 run failed (exit ~a): ~a~%" code error)
        (return-from demo-rc2))
      (let ((lines (remove "" (uiop:split-string output :separator '(#\Newline)) :test #'string=)))
        (out "  ~6a ~14a ~14a ~14a ~a~%" "" "RC2 raw cost" "RC2 decoded" "sat-protocol" "agree")
        (loop for (name m lexp ours) in expected
              for line = (find-if (lambda (l) (uiop:string-prefix-p (format nil "~a.wcnf " name) l))
                                  lines)
              do (destructuring-bind (file cost recomputed) (uiop:split-string line :separator " ")
                   (declare (ignore file))
                   (let* ((raw (parse-integer cost))
                          (decoded (decode-cost raw m lexp)))
                     (check (parse-integer recomputed) raw (format nil "~a RC2 model cost" name))
                     (out "  ~6a ~14d ~14a ~14a ~a~%" name raw (format nil "~a" decoded)
                          (format nil "~a" ours) (yes (equal decoded ours)))
                     (check decoded ours (format nil "~a against RC2" name)))))))))

;;; run-demos -------------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*certificates* '()) (*solver-proofs* '()) (*core-certificate* nil)
        (*print-right-margin* 120)
        (*work-dir* (uiop:ensure-directory-pathname
                     (merge-pathnames (format nil "harness-sat-certificates-~36r/" (random (expt 36 6)
                                                                                         (make-random-state t)))
                                      (uiop:temporary-directory))))
        ;; No default backend: every call below names its own.
        (sat:*sat-backend* nil))
    (ensure-directories-exist *work-dir*)
    (format t "~&sat-protocol ~a, sat-backend-dpll ~a, sat-backend-cdcl ~a (~a ~a)~%"
            (asdf:component-version (asdf:find-system "sat-protocol"))
            (asdf:component-version (asdf:find-system "sat-backend-dpll"))
            (asdf:component-version (asdf:find-system "sat-backend-cdcl"))
            (lisp-implementation-type) (lisp-implementation-version))
    (format t "Backend features: dpll ~s, cdcl ~s~%"
            (sat:backend-features (make-backend :dpll)) (sat:backend-features (make-backend :cdcl)))
    (unwind-protect
         (progn
           (section "1. Optimum certificates: every strategy, both backends" (demo-optimum))
           (section "2. :lex optimum certificates" (demo-lex))
           (section "3. Core certificates: UNSAT-CORE :certificate t" (demo-core))
           (section "4. Damaged certificates are refused" (demo-damaged))
           (section "5. Conditions: SAT-PROOF-UNSUPPORTED, CONTINUE, no optimum" (demo-conditions))
           (section "6. DRAT proofs of the real solvers, checked" (demo-proofs))
           (section "7. Solve time with and without a proof" (demo-timing))
           (section "8. Cross-check: drat-trim" (demo-drat-trim))
           (section "9. Cross-check: python-sat RC2" (demo-rc2)))
      (uiop:delete-directory-tree *work-dir* :validate t :if-does-not-exist :ignore))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
