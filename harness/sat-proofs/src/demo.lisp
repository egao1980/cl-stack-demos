;;;; A tour of sat-protocol 0.4.0's proof logging (egao1980/sat-protocol#11).
;;;;
;;;; The logging backend is sat-protocol/conformance's REFERENCE-BACKEND with
;;;; :PROOF T (a naive search with unit propagation that writes one DRAT lemma
;;;; per refuted decision path). The published sat-backend-cdcl 0.2.0 and
;;;; sat-backend-dpll 0.1.0 do not log yet: section 8 shows what a :PROOF
;;;; argument does on them. Every proof is checked with the conformance
;;;; checkers CHECK-UNSAT-PROOF and CHECK-MODEL, written apart from every
;;;; backend. Section 9 checks a proof made by Glucose (python-sat) with the
;;;; same checker. RUN-DEMOS returns NIL when a check fails or a section stops
;;;; on an error.

(in-package #:harness-demos-sat-proofs)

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

(defmacro timed-list (&body body)
  "(values seconds BODY's-values-as-a-list)."
  (let ((start (gensym "START")))
    `(let ((,start (get-internal-real-time)))
       (let ((values (multiple-value-list (progn ,@body))))
         (values (seconds-since ,start) values)))))

(defun drat-line (line)
  "One proof line as DRAT text, without the newline."
  (string-right-trim '(#\Newline) (sat:write-drat (list line))))

(defun check-result (proof-check-values)
  "The values of CHECK-UNSAT-PROOF / CHECK-MODEL as a short string."
  (destructuring-bind (ok &optional where reason) proof-check-values
    (cond (ok "T")
          (reason (format nil "NIL, line ~d, ~(~a~)" where reason))
          (t (let ((*print-pretty* nil)) (format nil "NIL ~s" where))))))

(defun count-lines (lines kind)
  (count kind lines :key #'car))

(defun record-summary (record)
  "status, CNF clauses, assumptions, adds, deletes, check-proof-record."
  (let ((lines (sat:proof-record-lines record)))
    (list (sat:proof-record-status record)
          (sat:cnf-clause-count (sat:proof-record-cnf record))
          (sat:proof-record-assumptions record)
          (count-lines lines :add) (count-lines lines :delete)
          (multiple-value-list (conf:check-proof-record record)))))

(defun print-records (collector &key (indent "  "))
  "One row per record; every record is checked. Returns the record count."
  (let ((records (sat:proof-records collector)))
    (out "~arec  status  clauses  assumptions        adds  dels  check-proof-record~%" indent)
    (loop for r in records for i from 1
          do (destructuring-bind (status clauses assumptions adds dels result) (record-summary r)
               (let ((*print-pretty* nil))
                 (out "~a~3d  ~7a ~7d  ~18a ~4d  ~4d  ~a~%" indent i (string-downcase status)
                      clauses (if assumptions (format nil "~{~d~^ ~}" assumptions) "-")
                      adds dels (check-result result)))
               (check (first result) t (format nil "record ~d checks" i))))
    (length records)))

;;; Instances ---------------------------------------------------------------

(defvar *ref* nil "REFERENCE-BACKEND :PROPAGATE T :PROOF T: the logging backend.")

(defun php-cnf (pigeons holes)
  "PHP(PIGEONS, HOLES) as a CNF over variables named 1..N."
  (multiple-value-bind (clauses n) (conf:pigeonhole pigeons holes)
    (conf:clauses->cnf clauses n)))

(defun lits (&rest ints)
  "Integer literals as literal formulas (variables named by their index)."
  (mapcar #'conf:lit-formula ints))

(defun names (model)
  "The true names of a model alist, as a string."
  (format nil "~{~a~^ ~}" (conf:true-names model)))

(defun demo-file (name)
  (asdf:system-relative-pathname "harness-demos-sat-proofs" name))

(defvar *tmp* nil "This run's temporary directory.")

(defun tmp-file (name)
  (merge-pathnames name *tmp*))

(defun last-record (collector)
  (car (last (sat:proof-records collector))))

(defvar *php54-record* nil "The UNSAT record of PHP(5,4) from section 1.")

;;; 1. Pigeonhole ----------------------------------------------------------

(defun demo-pigeonhole ()
  (out "The logging backend: REFERENCE-BACKEND :PROPAGATE T :PROOF T from sat-protocol/conformance.~%")
  (out "  (backend-features ref) -> ~s~%" (sat:backend-features *ref*))
  (check (sat:backend-features *ref*) '(:proof) "reference features")
  (out "~%PHP(n+1,n): n+1 pigeons, n holes, every pigeon in a hole, no hole shared. UNSAT.~%")
  (out "(solve cnf :backend ref :proof collector), then CHECK-UNSAT-PROOF on the record.~%~%")
  (out "instance   vars clauses  answer  records  lemmas  solve s   check s  check-unsat-proof~%")
  (loop for n from 2 to 5
        do (let* ((cnf (php-cnf (1+ n) n))
                  (c (sat:make-proof-collector)))
             (multiple-value-bind (solve-s model sat-p) (timed (sat:solve cnf :backend *ref* :proof c))
               (declare (ignore model))
               (let* ((r (last-record c))
                      (lines (sat:proof-record-lines r)))
                 (multiple-value-bind (check-s result)
                     (timed-list (conf:check-unsat-proof (sat:proof-record-cnf r) lines))
                   (out "PHP(~d,~d)  ~5d ~7d  ~6a  ~7d  ~6d  ~7,3f  ~7,3f  ~a~%"
                        (1+ n) n (sat:cnf-variable-count cnf) (sat:cnf-clause-count cnf)
                        (if sat-p "SAT" "UNSAT") (length (sat:proof-records c)) (length lines)
                        solve-s check-s (check-result result))
                   (check sat-p nil "PHP is UNSAT")
                   (check (first result) t "PHP proof checks")
                   (when (= n 4) (setf *php54-record* r)))))))
  (let* ((r *php54-record*)
         (text (sat:write-drat r))
         (rows (with-input-from-string (in text)
                 (loop for l = (read-line in nil) while l collect l))))
    (out "~%PHP(5,4): ~s~%" r)
    (out "  status ~(~a~), assumptions ~s, ~d DRAT lines from WRITE-DRAT; the first 5 and the last 3:~%"
         (sat:proof-record-status r) (sat:proof-record-assumptions r) (length rows))
    (dolist (l (subseq rows 0 5)) (out "    ~a~%" l))
    (out "    ...~%")
    (dolist (l (last rows 3)) (out "    ~a~%" l))
    (out "  Each lemma is the negation of a refuted decision path (variable 4(i-1)+j: pigeon i in hole j).~%")
    (out "  The final \"0\" is the empty clause, logged by the backend (WRITE-DRAT adds one when it is missing).~%")
    (let ((result (multiple-value-list (conf:check-proof-record r))))
      (out "  (check-proof-record record) -> ~a~%" (check-result result))
      (check (first result) t "check-proof-record PHP(5,4)"))
    (let ((result (multiple-value-list
                   (conf:check-unsat-proof (sat:proof-record-cnf r) (sat:read-drat text)))))
      (out "  (check-unsat-proof cnf (read-drat (write-drat record))) -> ~a~%" (check-result result))
      (check (first result) t "check after a text round trip"))))

;;; 2. DIMACS and DRAT files, and a stream sink ---------------------------

(defun file-string (path)
  (with-open-file (in path :direction :input)
    (let ((s (make-string (file-length in))))
      (subseq s 0 (read-sequence s in)))))

(defun demo-files ()
  (let* ((r *php54-record*)
         (cnf (php-cnf 5 4))
         (cnf-path (tmp-file "php-5-4.cnf"))
         (drat-path (tmp-file "php-5-4.drat")))
    (with-open-file (o cnf-path :direction :output :if-exists :supersede)
      (sat:write-dimacs cnf o))
    (with-open-file (o drat-path :direction :output :if-exists :supersede)
      (sat:write-drat r o))
    (out "WRITE-DIMACS -> <tmp>/php-5-4.cnf (~d bytes), WRITE-DRAT -> <tmp>/php-5-4.drat (~d bytes)~%"
         (length (file-string cnf-path)) (length (file-string drat-path)))
    (let ((head (with-input-from-string (in (file-string cnf-path))
                  (loop repeat 3 for l = (read-line in nil) while l collect l))))
      (out "  php-5-4.cnf starts:~{ ~s~}~%" head))
    (let ((same (string= (file-string cnf-path) (file-string (demo-file "data/php-5-4.cnf")))))
      (out "  byte-identical to the committed data/php-5-4.cnf (python-sat reads that one): ~a~%"
           (if same "yes" "NO"))
      (check same t "committed DIMACS"))
    (let ((back (sat:read-dimacs cnf-path))
          (lines (sat:read-drat drat-path))
          (expected (let ((l (sat:proof-record-lines r)))
                      (if (equal (car (last l)) '(:add)) l (append l (list (list :add)))))))
      (out "  READ-DIMACS: ~d variables, ~d clauses, clauses equal: ~a~%"
           (sat:cnf-variable-count back) (sat:cnf-clause-count back)
           (if (equal (sat:cnf-clauses back) (sat:cnf-clauses cnf)) "yes" "NO"))
      (check (sat:cnf-clauses back) (sat:cnf-clauses cnf) "DIMACS round trip")
      (out "  READ-DRAT: ~d lines, equal to the record's lines: ~a~%"
           (length lines) (if (equal lines expected) "yes" "NO"))
      (check lines expected "DRAT round trip"))
    (let ((result (multiple-value-list (conf:check-unsat-proof cnf-path drat-path))))
      (out "  (check-unsat-proof #p\"<tmp>/php-5-4.cnf\" #p\"<tmp>/php-5-4.drat\") -> ~a~%"
           (check-result result))
      (check (first result) t "check from files")))
  (out "~%:PROOF given an output stream: a DRAT-SINK on it. PHP(3,2), solve:~%")
  (let ((text (with-output-to-string (s)
                (sat:solve (php-cnf 3 2) :backend *ref* :proof s))))
    (with-input-from-string (in text)
      (loop for l = (read-line in nil) while l do (out "    ~a~%" l)))
    (let ((result (multiple-value-list (conf:check-unsat-proof (php-cnf 3 2) text))))
      (out "  check-unsat-proof on that text (comment lines skipped) -> ~a~%" (check-result result))
      (check (first result) t "stream sink text checks")))
  (out "~%MAKE-DRAT-SINK on a stream, given to UNSAT-CORE :MINIMAL NIL (one search, assumptions):~%")
  (let ((text (with-output-to-string (s)
                (sat:unsat-core (conf:clauses->cnf '((-1 2) (-2 3)) 3) :backend *ref*
                                :assumptions (lits 1 -3) :minimal nil
                                :proof (sat:make-drat-sink s)))))
    (with-input-from-string (in text)
      (loop for l = (read-line in nil) while l do (out "    ~a~%" l)))))

;;; 3. Damaged proofs -------------------------------------------------------

(defun show-refusal (label cnf lines)
  (let ((result (multiple-value-list (conf:check-unsat-proof cnf lines))))
    (destructuring-bind (ok &optional n reason) result
      (out "  ~a~%    -> ~a~%" label (check-result result))
      (when (and (not ok) (integerp n) (<= 1 n (length lines)))
        (let ((*print-pretty* nil))
          (out "       failing line ~d: ~s   i.e. ~s~%" n (nth (1- n) lines)
               (handler-case (drat-line (nth (1- n) lines))
                 (error () "(not writable as DRAT)")))))
      (check ok nil label)
      (values n reason))))

(defun demo-damaged ()
  (let* ((cnf (php-cnf 5 4))
         (good (sat:proof-record-lines *php54-record*))
         (n (length good)))
    (out "The PHP(5,4) proof has ~d lines; the intact one checks (section 1). Now damaged:~%~%" n)
    ;; a. drop lemmas. RUP is strong: a lemma whose sibling (the same path, the
    ;; last decision flipped) is still there can be re-derived through it.
    (let ((caught (loop for i below n
                        unless (conf:check-unsat-proof cnf (append (subseq good 0 i) (nthcdr (1+ i) good)))
                          collect (1+ i))))
      (out "  a. one lemma removed, each of the ~d in turn: ~d of the damaged proofs are refused.~%"
           n (length caught))
      (out "     Each lemma negates a decision path, and the proof is very redundant: with one lemma~%")
      (out "     gone, unit propagation still gets every later lemma (e.g. through the sibling lemma,~%")
      (out "     same path with the last decision flipped). So the damage must be bigger:~%")
      (check (length caught) 0 "a. single removals"))
    (let* ((half (remove-if (lambda (line) (eql (car (last line)) -1)) good))
           (lost (- n (length half))))
      (multiple-value-bind (line reason)
          (show-refusal (format nil "   the x1-true half removed: the ~d lemmas ending in -1, \"... -1 0\"" lost)
                        cnf half)
        (check (list line reason) (list (length half) :not-implied) "a. half removed")
        (out "       (the empty clause: \"1 0\" is there, but nothing refutes x1 any more)~%")))
    (let ((result (multiple-value-list (conf:check-unsat-proof cnf (list (list :add))))))
      (out "  a'. the empty clause alone, \"0\"~%    -> ~a (unit propagation alone does not refute PHP)~%"
           (check-result result))
      (check (multiple-value-list (conf:check-unsat-proof cnf (list (list :add))))
             '(nil 1 :not-implied) "a'. empty clause alone"))
    ;; b. a first lemma that does not follow: pigeon 1 sits in hole 1.
    (multiple-value-bind (line reason)
        (show-refusal "b. a unit lemma \"1 0\" (pigeon 1 in hole 1) put first" cnf (cons (list :add 1) good))
      (check (list line reason) '(1 :not-implied) "b. line and reason"))
    ;; c. truncated: no conflict at the end.
    (let ((half (subseq good 0 (floor n 2))))
      (multiple-value-bind (line reason)
          (show-refusal (format nil "c. truncated to its first ~d lines" (length half)) cnf half)
        (check (list line reason) (list (1+ (length half)) :no-conflict) "c. line and reason")))
    ;; d. a malformed line in the middle.
    (let ((bad (append (subseq good 0 10) (list (list :add 3 0 2)) (subseq good 10))))
      (multiple-value-bind (line reason)
          (show-refusal "d. a line (:ADD 3 0 2) inserted as line 11" cnf bad)
        (check (list line reason) '(11 :malformed) "d. line and reason")))
    ;; e. an intact proof against a weaker CNF: pigeon 5 may stay out of every hole.
    (let ((weaker (conf:clauses->cnf (remove '(17 18 19 20) (sat:cnf-clauses cnf) :test #'equal) 20)))
      (out "  e. the intact proof against PHP(5,4) without pigeon 5's clause (17 18 19 20), which is SAT:~%")
      (multiple-value-bind (model sat-p) (sat:solve weaker :backend *ref*)
        (declare (ignore model))
        (out "     (solve weaker) says ~a~%" (if sat-p "SAT" "UNSAT"))
        (check sat-p t "e. weaker CNF is SAT"))
      (show-refusal "   (check-unsat-proof weaker intact-proof)" weaker good))
    ;; f. DRAT text with a bad token: SAT-DIMACS-ERROR and SKIP-LINE.
    (out "~%  f. DRAT text with \"x7\" for a literal on its third line. READ-DRAT signals SAT-DIMACS-ERROR;~%")
    (out "     a HANDLER-BIND invokes SKIP-LINE, and the line is dropped:~%")
    (let* ((rows (with-input-from-string (in (sat:write-drat *php54-record*))
                   (loop for l = (read-line in nil) while l collect l)))
           (text (format nil "~{~a~%~}"
                         (loop for row in rows for i from 1
                               collect (if (= i 3)
                                           (let ((sp (position #\Space row)))
                                             (concatenate 'string "x7" (subseq row sp)))
                                           row))))
           (seen '())
           (lines (handler-bind ((sat:sat-dimacs-error
                                   (lambda (c)
                                     (push (list (sat:sat-dimacs-error-line-number c)
                                                 (sat:sat-dimacs-error-line c)
                                                 (princ-to-string c))
                                           seen)
                                     (invoke-restart 'sat:skip-line))))
                    (sat:read-drat text))))
      (dolist (s (reverse seen))
        (out "     signalled on line ~d ~s: ~a~%" (first s) (second s) (third s)))
      (check (length seen) 1 "f. one signal")
      (out "     ~d lines read (the text had ~d)~%" (length lines) (length rows))
      (check (length lines) (1- (length rows)) "f. one line skipped")
      (let ((result (multiple-value-list (conf:check-unsat-proof cnf lines))))
        (out "     check-unsat-proof on what was read -> ~a (one lost lemma is recovered, as in a.)~%"
             (check-result result))
        (check (first result) t "f. one skipped line is recovered")))))

;;; 4. Assumptions ------------------------------------------------------------

(defun demo-assumptions ()
  (let ((cnf (conf:clauses->cnf '((-1 2) (-2 3) (4 5)) 5)))
    (out "CNF (-1 2) (-2 3) (4 5): x1 -> x2 -> x3. Satisfiable on its own.~%~%")
    (out "UNSAT under the assumptions x1, -x3:~%")
    (let ((c (sat:make-proof-collector)))
      (multiple-value-bind (model sat-p) (sat:solve cnf :backend *ref* :assumptions (lits 1 -3) :proof c)
        (declare (ignore model))
        (check sat-p nil "UNSAT under x1 -x3")
        (let* ((r (last-record c))
               (lines (sat:proof-record-lines r)))
          (out "  (solve cnf :assumptions (x1 -x3) :proof c) -> ~a; ~d record~:p~%"
               (if sat-p "SAT" "UNSAT") (length (sat:proof-records c)))
          (out "  record assumptions ~s, lines ~{~s~^ ~}~%" (sat:proof-record-assumptions r)
               (mapcar #'drat-line lines))
          (out "  The last lemma ~s is a clause over the negated assumptions: \"x1 implies x3\".~%"
               (drat-line (car (last lines))))
          (let ((with (multiple-value-list
                       (conf:check-unsat-proof (sat:proof-record-cnf r) lines :assumptions '(1 -3))))
                (without (multiple-value-list
                          (conf:check-unsat-proof (sat:proof-record-cnf r) lines)))
                (problem (multiple-value-list
                          (conf:check-unsat-proof (sat:proof-record-problem r)
                                                  (append lines (list (list :add)))))))
            (out "  check-unsat-proof :assumptions (1 -3)          -> ~a~%" (check-result with))
            (out "  check-unsat-proof, no assumptions              -> ~a (the CNF alone is SAT)~%"
                 (check-result without))
            (out "  PROOF-RECORD-PROBLEM (CNF + units 1, -3), proof + \"0\", no assumptions -> ~a~%"
                 (check-result problem))
            (out "    problem clauses: ~s~%" (sat:cnf-clauses (sat:proof-record-problem r)))
            (check (first with) t "with assumptions")
            (check (first without) nil "without assumptions")
            (check (first problem) t "record problem")))))
    (out "~%SAT under x1 (CHECK-MODEL):~%")
    (let ((c (sat:make-proof-collector)))
      (multiple-value-bind (model sat-p) (sat:solve cnf :backend *ref* :assumptions (lits 1) :proof c)
        (let* ((r (last-record c))
               (literals (sort (copy-list (sat:proof-record-literals r)) #'< :key #'abs)))
          (out "  (solve cnf :assumptions (x1) :proof c) -> ~a, true: ~a~%"
               (if sat-p "SAT" "UNSAT") (names model))
          (out "  record status ~(~a~), literals ~s~%" (sat:proof-record-status r) literals)
          (flet ((show (label lits &rest keys)
                   (let ((result (multiple-value-list
                                  (apply #'conf:check-model (sat:proof-record-cnf r) lits keys))))
                     (out "  ~48a -> ~a~%" label (check-result result))
                     (first result))))
            (check (show "check-model literals :assumptions (1)" literals :assumptions '(1)) t "model")
            (check (show "check-model with x3 flipped to -3"
                         (substitute -3 3 literals) :assumptions '(1))
                   nil "flipped model")
            (check (show "check-model literals :assumptions (1 -4)" literals :assumptions '(1 -4))
                   nil "missing assumption")
            (check (show "check-model literals plus -1 (a clash)" (cons -1 literals))
                   nil "clash")))))))

;;; 5. MINIMIZE -------------------------------------------------------------

(defparameter *cover-edges*
  '((1 2) (2 3) (3 4) (4 5) (5 6) (6 1) (1 4) (2 7) (7 5))
  "A graph on 7 vertices.")

(defparameter *cover-weights* '(3 2 4 1 3 2 2) "Vertex weights.")

(defun brute-cover ()
  "The least weight of a vertex cover, by trying all 128 subsets."
  (loop for bits below 128
        when (every (lambda (e) (or (logbitp (1- (first e)) bits) (logbitp (1- (second e)) bits)))
                    *cover-edges*)
          minimize (loop for v from 1 to 7 when (logbitp (1- v) bits) sum (nth (1- v) *cover-weights*))))

(defun demo-minimize ()
  (let ((cnf (conf:clauses->cnf *cover-edges* 7))
        (objective (loop for v from 1 to 7 for w in *cover-weights*
                         collect (cons w (sat:sat-var v))))
        (oracle (brute-cover)))
    (out "Minimum-weight vertex cover: 7 vertices, 9 edges (one clause each), weights ~{~d~^ ~}.~%"
         *cover-weights*)
    (out "Brute force over all 128 subsets: least weight ~d.~%" oracle)
    (out "Every search MINIMIZE runs is one record: its CNF includes that step's bound clauses.~%")
    (dolist (strategy '(:linear-bdd :linear-totalizer :stratified :core-guided))
      (let ((c (sat:make-proof-collector)))
        (multiple-value-bind (model cost optimal-p)
            (sat:minimize cnf objective :backend *ref* :strategy strategy :proof c)
          (out "~%~s: cost ~d, optimal-p ~a, cover ~a~%" strategy cost optimal-p (names model))
          (check cost oracle (format nil "~s cost" strategy))
          (check optimal-p t (format nil "~s optimal-p" strategy))
          (print-records c :indent "  "))))))

;;; 6. UNSAT-CORE -----------------------------------------------------------

(defun demo-core ()
  (let ((cnf (conf:clauses->cnf '((-1 2) (-2 3) (-4 5) (6 7)) 7))
        (pins (lits 6 1 4 -3 -7 -5)))
    (out "CNF (-1 2) (-2 3) (-4 5) (6 7); assumptions 6 1 4 -3 -7 -5.~%")
    (out "Two conflicts: {1, -3} (x1 -> x3) and {4, -5} (x4 -> x5).~%")
    (let ((c (sat:make-proof-collector)))
      (let ((core (sat:unsat-core cnf :backend *ref* :assumptions pins :minimal nil :proof c)))
        (out "~%:MINIMAL NIL: core ~s from one final-conflict search~%" (mapcar #'sat:formula->sexp core))
        (check (length (sat:proof-records c)) 1 "one record")
        (print-records c)))
    (let ((c (sat:make-proof-collector)))
      (let ((core (sat:unsat-core cnf :backend *ref* :assumptions pins :proof c)))
        (out "~%:MINIMAL T (deletion): core ~s; every deletion step is a record~%"
             (mapcar #'sat:formula->sexp core))
        (check (length core) 2 "minimal core size")
        (print-records c)
        (let ((c2 (sat:make-proof-collector)))
          (multiple-value-bind (m sat-p) (sat:solve cnf :backend *ref* :assumptions core :proof c2)
            (declare (ignore m))
            (let ((result (multiple-value-list (conf:check-proof-record (last-record c2)))))
              (out "  The core alone: solve -> ~a, its proof -> ~a~%"
                   (if sat-p "SAT" "UNSAT") (check-result result))
              (check (list sat-p (first result)) '(nil t) "core alone"))))))))

;;; 7. Sessions -------------------------------------------------------------

(defun session-script (session)
  "PHP(3,2) behind selector 7, then calls; prints each answer."
  (sat:session-add-variables session 7)
  (multiple-value-bind (clauses) (conf:pigeonhole 3 2)
    (sat:session-add-clauses session (mapcar (lambda (cl) (cons -7 cl)) clauses)))
  (flet ((show (label model sat-p)
           (out "    ~38a -> ~a~@[ ~s~]~%" label (if sat-p "SAT" "UNSAT") model)))
    (multiple-value-bind (m s) (sat:session-solve session)
      (show "session-solve" m s) (check s t "session SAT"))
    (multiple-value-bind (m s) (sat:session-solve session :assumptions '(7))
      (show "session-solve :assumptions (7)" m s) (check s nil "session UNSAT under 7"))
    (out "    ~38a -> ~s~%" "session-unsat-core" (sat:session-unsat-core session))
    (sat:session-add-clauses session '((-1) (-3)))
    (multiple-value-bind (m s) (sat:session-solve session :assumptions '(-7))
      (show "add (-1) (-3); solve :assumptions (-7)" m s) (check s t "session SAT under -7"))
    (multiple-value-bind (m cost opt)
        (sat:session-minimize session '((1 . 2) (1 . 4) (1 . 6) (5 . -7)))
      (out "    ~38a -> cost ~s optimal-p ~a, model ~s~%"
           "session-minimize x2+x4+x6+5*(-x7)" cost opt m)
      (check (list cost opt) '(5 t) "session-minimize"))))

(defun demo-sessions ()
  (out "Script: 7 variables; PHP(3,2) with every clause guarded by -7 (selector 7 switches it on);~%")
  (out "solve, solve under 7 (UNSAT), the core, two more clauses, solve under -7, minimize.~%")
  (out "~%a. Stateless session (REFERENCE-BACKEND has no native session): each call re-solves~%")
  (out "   SESSION-CNF, and every search is an ordinary record.~%")
  (let ((c (sat:make-proof-collector)))
    (sat:with-sat-session (s :backend *ref* :proof c)
      (out "   session-backend-state ~s~%" (sat:session-backend-state s))
      (session-script s))
    (print-records c))
  (out "~%b. Stateful session (REFERENCE-SESSION-BACKEND :PROOF T keeps its clauses): a record is~%")
  (out "   cumulative, every clause given to the backend so far and every line it logged so far.~%")
  (let ((c (sat:make-proof-collector)))
    (sat:with-sat-session (s :backend (make-instance 'conf:reference-session-backend :proof t) :proof c)
      (out "   session-backend-state ~a~%" (type-of (sat:session-backend-state s)))
      (session-script s))
    (print-records c)))

;;; 8. Backends that cannot log -------------------------------------------

(defun demo-unsupported ()
  (let ((php (php-cnf 5 4))
        (backends (list (cons "sat-backend-cdcl 0.2.0" (make-instance 'cdcl:cdcl-backend))
                        (cons "sat-backend-dpll 0.1.0" (make-instance 'dpll:dpll-backend))
                        (cons "reference, no :proof" (make-instance 'conf:reference-backend
                                                                    :propagate t)))))
    (out "The published CDCL and DPLL backends do not log proofs yet: BACKEND-FEATURES is empty,~%")
    (out "so a :PROOF argument signals SAT-PROOF-UNSUPPORTED before any search.~%~%")
    (loop for (label . b) in backends
          do (out "~a: (backend-features b) -> ~s~%" label (sat:backend-features b))
             (check (sat:backend-features b) nil "no :proof feature")
             ;; unhandled: an error
             (handler-case (progn (sat:solve php :backend b :proof (sat:make-proof-collector))
                                  (out "  !! no condition~%")
                                  (check :none :signalled "unsupported signalled"))
               (sat:sat-proof-unsupported (e)
                 (out "  no handler:  ~s~%               ~a~%" (type-of e) e)
                 (check (sat:sat-proof-unsupported-backend e) b "condition backend")))
             ;; CONTINUE: search without a proof
             (let ((c (sat:make-proof-collector)) (signals 0))
               (multiple-value-bind (model sat-p)
                   (handler-bind ((sat:sat-proof-unsupported
                                    (lambda (e) (incf signals) (continue e))))
                     (sat:solve php :backend b :proof c))
                 (declare (ignore model))
                 (out "  CONTINUE:    solve PHP(5,4) -> ~a, ~d signal, ~d records (no certificate)~%"
                      (if sat-p "SAT" "UNSAT") signals (length (sat:proof-records c)))
                 (check (list sat-p signals (length (sat:proof-records c))) '(nil 1 0) "continue"))))
    (let ((b (cdar backends)))
      (out "~%The other front ends on sat-backend-cdcl, each with a CONTINUE handler:~%")
      (flet ((run (label thunk)
               (let ((signals 0))
                 (let ((values (handler-bind ((sat:sat-proof-unsupported
                                                (lambda (e) (incf signals) (continue e))))
                                 (multiple-value-list (funcall thunk)))))
                   (let ((*print-pretty* nil))
                     (out "  ~38a ~d signal -> ~s~%" label signals
                          (mapcar (lambda (v) (if (typep v 'sat:sat-session) (type-of v) v)) values)))
                   (check signals 1 label)
                   values))))
        (run "minimize cover :proof c" (lambda ()
                                          (multiple-value-bind (m cost opt)
                                              (sat:minimize (conf:clauses->cnf *cover-edges* 7)
                                                            (loop for v from 1 to 7 for w in *cover-weights*
                                                                  collect (cons w (sat:sat-var v)))
                                                            :backend b :proof (sat:make-proof-collector))
                                            (declare (ignore m))
                                            (values cost opt))))
        (run "unsat-core :proof c" (lambda ()
                                     (mapcar #'sat:formula->sexp
                                             (sat:unsat-core (conf:clauses->cnf '((-1 2) (-2 3)) 3)
                                                             :backend b :assumptions (lits 1 -3)
                                                             :proof (sat:make-proof-collector)))))
        (let ((session (first (run "make-sat-session :proof c"
                                   (lambda () (sat:make-sat-session :backend b
                                                                    :proof (sat:make-proof-collector)))))))
          (out "    the session opened without a proof; session-open-p ~a~%" (sat:session-open-p session))
          (sat:close-session session))))
    (out "~%A :PROOF that is not NIL, a PROOF-SINK or a stream: TYPE-ERROR.~%")
    (handler-case (progn (sat:solve php :backend *ref* :proof 42) (check :none :type-error "type-error"))
      (type-error (e)
        (out "  (solve php :proof 42) -> ~s: datum ~s, expected ~s~%"
             (type-of e) (type-error-datum e) (type-error-expected-type e))))))

;;; 9. Cross-check with python-sat ------------------------------------------

;;; "model [1, 2, -3]" in TEXT after KEY -> (1 2 -3).
(defun python-list (text key)
  (let* ((start (+ (search key text) (length key)))
         (end (position #\] text :start start)))
    (read-from-string (format nil "(~a)" (substitute #\Space #\, (subseq text start end))))))

(defun demo-python ()
  (let ((report (demo-file "python/pysat-output.txt"))
        (glucose (demo-file "python/glucose-php-5-4.drat")))
    (out "python/cross_check.py (run with uv, README) reads data/php-5-4.cnf and data/assume.cnf,~%")
    (out "solves them with python-sat and writes Glucose 3's DRAT proof of PHP(5,4). Its report:~%")
    (with-open-file (in report)
      (loop for l = (read-line in nil) while l do (out "  | ~a~%" l)))
    (let* ((cnf (sat:read-dimacs (demo-file "data/php-5-4.cnf")))
           (lines (sat:read-drat glucose)))
      (out "~%Glucose's proof, read with READ-DRAT: ~d lines, ~d additions, ~d deletions.~%"
           (length lines) (count-lines lines :add) (count-lines lines :delete))
      (multiple-value-bind (secs result) (timed-list (conf:check-unsat-proof cnf lines))
        (out "  (check-unsat-proof php-5-4.cnf glucose-proof) -> ~a  (~,3f s)~%" (check-result result) secs)
        (check (first result) t "Glucose proof checks"))
      (let ((no-end (remove '(:add) lines :test #'equal)))
        (multiple-value-bind (secs result) (timed-list (conf:check-unsat-proof cnf no-end))
          (declare (ignore secs))
          (out "  the same without its final \"0\" -> ~a (the empty clause is RUP after the last lemma)~%"
               (check-result result))))
      (let ((half (subseq lines 0 (floor (length lines) 2))))
        (let ((result (multiple-value-list (conf:check-unsat-proof cnf half))))
          (out "  its first half only -> ~a~%" (check-result result))
          (check (first result) nil "half Glucose proof"))))
    (let* ((cnf (sat:read-dimacs (demo-file "data/assume.cnf")))
           (core (sat:unsat-core cnf :backend *ref* :assumptions (lits 1 -3) :minimal t)))
      (out "~%data/assume.cnf under 1, -3 here: unsat-core -> ~s (MiniSat's core: [1, -3])~%"
           (mapcar #'sat:formula->sexp core))
      (check (mapcar #'sat:formula->sexp core) '(1 (:not 3)) "core vs MiniSat")
      ;; MiniSat's model under [1], taken from the report, through CHECK-MODEL.
      (let* ((model (python-list (file-string report) "model ["))
             (result (multiple-value-list (conf:check-model cnf model :assumptions '(1)))))
        (out "MiniSat's model ~s under [1], through check-model :assumptions (1) -> ~a~%"
             model (check-result result))
        (check (first result) t "MiniSat model checks")))
    (let* ((cnf (php-cnf 5 4)) (b (make-instance 'cdcl:cdcl-backend)))
      (out "PHP(5,4) on sat-backend-cdcl (no proof): ~a; on the logging reference backend: UNSAT, proof checked.~%"
           (if (nth-value 1 (sat:solve cnf :backend b)) "SAT" "UNSAT")))))

;;; Run ------------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let* ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
         (*print-right-margin* 120)
         (*ref* (make-instance 'conf:reference-backend :propagate t :proof t))
         (*tmp* (uiop:ensure-directory-pathname
                 (merge-pathnames (format nil "sat-proofs-~36r/" (random (expt 36 6) (make-random-state t)))
                                  (uiop:temporary-directory))))
         ;; No default backend: every call below names its own.
         (sat:*sat-backend* nil))
    (ensure-directories-exist *tmp*)
    (format t "~&sat-protocol ~a, sat-backend-cdcl ~a, sat-backend-dpll ~a (~a ~a)~%"
            (asdf:component-version (asdf:find-system "sat-protocol"))
            (asdf:component-version (asdf:find-system "sat-backend-cdcl"))
            (asdf:component-version (asdf:find-system "sat-backend-dpll"))
            (lisp-implementation-type) (lisp-implementation-version))
    (unwind-protect
         (progn
           (section "1. Pigeonhole: logged UNSAT proofs, checked" (demo-pigeonhole))
           (section "2. DIMACS and DRAT files, and a stream sink" (demo-files))
           (section "3. A damaged proof is refused at its failing line" (demo-damaged))
           (section "4. Assumptions: UNSAT proofs and SAT models under assumptions" (demo-assumptions))
           (section "5. MINIMIZE :PROOF: one record per search, every strategy" (demo-minimize))
           (section "6. UNSAT-CORE :PROOF: final conflict and deletion" (demo-core))
           (section "7. Sessions with :PROOF: stateless and stateful" (demo-sessions))
           (section "8. Backends that cannot log: SAT-PROOF-UNSUPPORTED and CONTINUE" (demo-unsupported))
           (section "9. Cross-check with python-sat (Glucose 3, MiniSat 2.2)" (demo-python)))
      (uiop:delete-directory-tree *tmp* :validate t :if-does-not-exist :ignore))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
