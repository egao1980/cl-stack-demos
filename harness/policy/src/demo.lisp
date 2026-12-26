(in-package #:harness-demos-policy)

;;; Three settings layers, as text (what a settings file holds). Outer first:
;;; an inner layer can only tighten. Rule ids name the layer.

(defparameter *user-text* "
(defpolicy user (:combining :last-match :default :ask)
  (ask    :id \"user-bash\"      :action \"Bash\" :feedback \"Shell commands need a confirmation.\")
  (permit :id \"user-git\"       :action \"Bash\" :resource \"git *\")
  (ask    :id \"user-git-push\"  :action \"Bash\" :resource \"git push *\" :feedback \"Pushing needs a confirmation.\")
  (permit :id \"user-make\"      :action \"Bash\" :resource \"make *\")
  (permit :id \"user-read\"      :action \"Read\")
  (permit :id \"user-edit\"      :action \"Edit\")
  (permit :id \"user-github\"    :action \"WebFetch\" :resource (:host \"github.com\")))")

(defparameter *project-text* "
(defpolicy project (:combining :forbid-overrides)
  (permit :id \"proj-src\"       :action \"Read\" :resource (:path \"src\"))
  (forbid :id \"proj-secrets\"   :action \"Read\" :resource \".env*\" :feedback \"Secrets stay out of the context.\")
  (forbid :id \"proj-rm\"        :action \"Bash\" :resource \"rm -rf *\")
  (permit :id \"proj-typo\"      :action \"Bash\" :resource 42)
  (forbid :id \"proj-plan-edit\" :action \"Edit\" :when (and (mode :plan) (not (approved :plan)))
          :feedback \"Plan mode: propose the change, do not edit.\"))")

(defparameter *session-text* "
(defpolicy session (:combining :last-match)
  (ask    :id \"sess-make\"          :action \"Bash\" :resource \"make *\"
          :feedback \"No sandbox: tests would run unconfined.\")
  (permit :id \"sess-make-confined\" :action \"Bash\" :resource \"make *\"
          :when (sandbox :confined) :obligation (:run :confined)))")

(defparameter *requests*
  ;; (action resource context)
  '(("Read"     "src/main.lisp"          ())
    ("Read"     ".env"                   ())
    ("Bash"     "git status"             ())
    ("Bash"     "git push origin main"   ())
    ("Bash"     "ls -la"                 ())
    ("Bash"     "rm -rf build"           ())
    ("Edit"     "src/main.lisp"          ())
    ("Edit"     "src/main.lisp"          ((mode :plan)))
    ("WebFetch" "api.github.com"         ())
    ("WebFetch" "evil.example"           ())
    ("Bash"     "make test"              ((sandbox :confined)))
    ("Bash"     "make test"              ())))

(defun banner (title)
  (format t "~&~%~72,,,'=a~%== ~a~%~72,,,'=a~%" "" title ""))

(defun req (spec)
  (destructuring-bind (action resource context) spec
    (pol:make-policy-request :action action :resources (list resource) :context context)))

(defun call-text (spec)
  (format nil "~a(~a)~@[ ~{~(~a~)~^ ~}~]" (first spec) (second spec)
          (mapcar (lambda (f) (format nil "~(~{~a~^:~}~)" f)) (third spec))))

(defun load-layers ()
  "Load the three layers; a malformed rule is reported and skipped."
  (handler-bind ((pol:policy-syntax-error
                   (lambda (c)
                     (format t "  policy-syntax-error: ~a~%  -> invoking SKIP-RULE~%" c)
                     (pol:skip-rule c))))
    (mapcar #'pol:load-policy (list *user-text* *project-text* *session-text*))))

(defun print-indented (text n)
  (with-input-from-string (s text)
    (loop for line = (read-line s nil) while line
          do (format t "~a~a~%" (make-string n :initial-element #\Space) line))))

(defun print-proof (proof &optional (depth 0))
  (format t "~&    ~a~s~:[~; (base fact)~]~:[~; (truncated)~]~%"
          (make-string (* 2 depth) :initial-element #\Space)
          (logic:proof-fact proof) (logic:proof-base-p proof) (logic:proof-truncated-p proof))
  (dolist (p (logic:proof-premises proof)) (print-proof p (1+ depth)))
  (dolist (n (logic:proof-negated proof))
    (format t "    ~a  not ~s~%" (make-string (* 2 depth) :initial-element #\Space) n)))

(defun run-demos ()
  (let ((*print-right-margin* 110) (*package* (find-package :harness-demos-policy)))
    (format t "~{~a~^, ~}~%" (mapcar (lambda (s) (format nil "~a ~a" s (asdf:component-version (asdf:find-system s))))
                                    (quote ("policy-protocol" "logic-protocol" "logic-backend-datalog" "bordeaux-threads"))))
    (banner "1. A layered agent-permission policy, loaded from text")
    (format t "Loading user / project / session text (project has a rule with :resource 42):~%")
    (let* ((layers (load-layers))
           (policy (apply #'pol:make-layered-policy layers))
           (decisions '()))
      (dolist (p layers)
        (format t "  ~a: ~(~s~)~@[, default ~(~a~)~], rules ~{~a~^ ~}~%"
                (pol:policy-name p) (pol:policy-combining p) (pol:policy-default p)
                (mapcar #'pol:policy-rule-id (pol:policy-rules p))))
      (let* ((user (first layers))
             (git (req '("Bash" "git status" ())))
             (fo (pol:make-policy :name "user-fo" :combining :forbid-overrides
                                  :rules (pol:policy-rules user))))
        (format t "~%Combining modes, user rules on Bash(git status):~%")
        (dolist (p (list user fo))
          (let ((d (pol:evaluate-policy p git)))
            (format t "  ~18a -> ~(~a~) by ~a~%" (pol:policy-combining p) (pol:decision-effect d)
                    (pol:policy-rule-id (pol:decision-rule d))))))

      (banner "2. Decisions (layered: user > project > session; inner layers only tighten)")
      (format t "~32a ~8a ~8a ~19a ~a~%" "request" "effect" "layer" "deciding rule" "feedback / obligations")
      (dolist (spec *requests*)
        (let ((d (pol:evaluate-policy policy (req spec))))
          (push (cons spec d) decisions)
          (format t "~32a ~8a ~8a ~19a ~@[~a~]~@[ obligations ~s~]~%"
                  (call-text spec) (string-downcase (pol:decision-effect d))
                  (if (pol:decision-layer d) (pol:policy-name (pol:decision-layer d)) "-")
                  (cond ((pol:decision-rule d) (pol:policy-rule-id (pol:decision-rule d)))
                        ((pol:decision-default-p d) "(layer default)")
                        (t "-"))
                  (pol:decision-feedback d) (pol:decision-obligations d))))
      (setf decisions (nreverse decisions))

      (banner "3. Proof of a permit, why-not for a deny")
      (let ((d (cdr (nth 10 decisions))))
        (format t "Bash(make test) sandbox:confined~%~a" (pol:policy-explain d))
        (format t "  per-layer trace:~%")
        (dolist (tr (pol:decision-trace d))
          (format t "    ~8a ~(~a~)~@[ by ~a~]~%" (pol:policy-name (pol:trace-policy tr))
                  (pol:trace-effect tr) (and (pol:trace-rule tr) (pol:policy-rule-id (pol:trace-rule tr)))))
        (format t "  policy-proof-text (0.2.0: rule ids and request values, no internal relations):~%")
        (print-indented (pol:policy-proof-text d) 4)
        (format t "  the raw logic-protocol proof behind it, root and first premises:~%")
        (print-proof (logic:truncate-proof (pol:decision-proof d) 1)))
      (flet ((why-not (n rule-id)
               (let* ((e (nth n decisions))
                      (w (pol:decision-why-not (cdr e) rule-id)))
                 (format t "~&~a is ~(~a~); why not ~a? -> ~:[NIL: it decided its own layer (an inner layer tightened)~;~:*~s~@[, literal ~s~]~]~%"
                         (call-text (car e)) (pol:decision-effect (cdr e)) rule-id
                         (and w (pol:policy-why-not-reason w)) (and w (pol:policy-why-not-literal w))))))
        (format t "~%Read(.env):~%~a~%" (pol:policy-explain (cdr (nth 1 decisions))))
        (why-not 1 "proj-src")
        (why-not 6 "proj-plan-edit")
        (why-not 2 "user-bash")
        (why-not 7 "user-edit"))

      (banner "4. Conditions and restarts: the malformed rule")
      (format t "Section 1 loaded the layers inside (LOAD-LAYERS):~%~{  ~a~%~}"
              '("(handler-bind ((pol:policy-syntax-error"
                "                 (lambda (c)"
                "                   (format t \"  policy-syntax-error: ~a~%  -> invoking SKIP-RULE~%\" c)"
                "                   (pol:skip-rule c))))"
                "  (mapcar #'pol:load-policy (list *user-text* *project-text* *session-text*)))"))
      (format t "SKIP-RULE left proj-typo out; the other ~d project rules stand.~%"
              (length (pol:policy-rules (second layers))))
      (format t "Restarts visible to that handler, innermost first: ~{~(~a~)~^, ~}~%"
              (block nil
                (handler-bind ((pol:policy-syntax-error
                                 (lambda (c) (return (mapcar #'restart-name (compute-restarts c))))))
                  (pol:load-policy *project-text*))))

      (banner "5. A budget: 4 logic steps per request (CONTINUE grants 4 more each time)")
      (let* ((signals 0)
             (d (handler-bind ((logic:logic-budget-exceeded
                                 (lambda (c)
                                   (when (zerop signals)
                                     (format t "  signalled ~s:~%    ~a~%" (type-of c) c))
                                   (incf signals)
                                   (continue c))))
                  (pol:evaluate-policy policy (req (nth 10 *requests*)) :budget 4))))
        (format t "  handler invoked CONTINUE ~d times~%" signals)
        (format t "  finished: ~(~a~) by ~a, obligations ~s (same as the unbudgeted decision)~%"
                (pol:decision-effect d) (pol:policy-rule-id (pol:decision-rule d))
                (pol:decision-obligations d)))


      (banner "6. Under the hood")
      (format t "~{~a~%~}Backend: ~(~a~) (logic-backend-datalog)~%Compiled programs (rules per layer): ~{~d~^ / ~}.~%"
              '("Every layer compiles once to a logic-protocol program (stratified Datalog with"
                "glob, prefix, =, /=, < built-ins); each request is evaluated with :assume on it.")
              (logic:backend-name logic:*logic-backend*)
              (mapcar (lambda (p) (length (logic:program-rules (pol:policy-program p)))) layers))
      (section-threads)
      (section-exact)
      (section-named-default)
      (section-thresholds)
      (section-loading)
      (section-logic)
      (section-scoped-defaults)
      (finish-output)
      t)))

;;; ---------------------------------------------------------------------------
;;; 7. Threads (policy-protocol 0.3.0, logic-protocol 0.3.0+, datalog 0.3.0+)

(defparameter *shared-text* "
(defpolicy shared (:combining :forbid-overrides)
  (permit :id \"s-read\"  :action \"Read\")
  (forbid :id \"s-env\"   :action \"Read\" :resource \".env*\" :feedback \"Secrets stay out.\")
  (ask    :id \"s-bash\"  :action \"Bash\" :feedback \"Shell commands need a confirmation.\")
  (permit :id \"s-make\"  :action \"Make\" :when (sandbox :confined) :obligation (:run :confined))
  (forbid :id \"s-busy\"  :action \"Task\" :when (>= (in-progress client) 3)
          :feedback \"Three tasks are running already.\"))")

(defparameter *shared-requests*
  ;; Mixed effects for the plain policy: permit, forbid, ask, no-decision.
  '(("Read" "src/a.lisp" ())
    ("Read" ".env.local" ())
    ("Bash" "ls" ())
    ("Make" "test" ((sandbox :confined)))
    ("Make" "test" ())
    ("Task" "review" ((in-progress client 4)))
    ("Task" "review" ((in-progress client 1)))
    ("WebFetch" "example.org" ())
    ("Read" "docs/x.md" ((mode :plan)))
    ("Task" "fix" ((in-progress client 3)))))

(defun summary (d)
  (list (pol:decision-effect d)
        (and (pol:decision-rule d) (pol:policy-rule-id (pol:decision-rule d)))
        (pol:decision-obligations d) (pol:decision-feedback d)
        (pol:decision-default-p d)))

(defun ms-since (start)
  (/ (- (get-internal-real-time) start) (/ internal-time-units-per-second 1000.0)))

(defun hammer (label build specs &key (threads 8) (calls 200))
  "Evaluate SPECS from THREADS threads, CALLS each, on one fresh policy from
BUILD, against answers computed on one thread on another copy first. The
shared policy is unused before the threads start: its first compile races too."
  (let* ((policy (funcall build))
         (reference (funcall build))
         (expected (map 'vector (lambda (s) (summary (pol:evaluate-policy reference (req s)))) specs))
         (n (length specs))
         (ready nil)
         (programs (make-array threads))
         (results (make-array threads))
         (start nil))
    (let ((workers
            (loop for k below threads
                  collect (let ((k k))
                            (bt:make-thread
                             (lambda ()
                               (loop until ready)
                               (let ((wrong 0) (errors 0) (effects '()))
                                 (dotimes (i calls)
                                   (let ((j (mod (+ (* k 3) i) n)))
                                     (handler-case
                                         (let ((s (summary (pol:evaluate-policy policy (req (nth j specs))))))
                                           (pushnew (first s) effects)
                                           (unless (equal s (aref expected j)) (incf wrong)))
                                       (error () (incf errors)))))
                                 (setf (aref programs k)
                                       (if (typep policy 'pol:layered-policy)
                                           (mapcar #'pol:policy-program (pol:layered-policy-layers policy))
                                           (pol:policy-program policy)))
                                 (setf (aref results k) (list wrong errors effects))))
                             :name (format nil "policy-~d" k))))))
      (setf start (get-internal-real-time) ready t)
      (mapc #'bt:join-thread workers))
    (let ((elapsed (ms-since start))
          (wrong (reduce #'+ results :key #'first))
          (errors (reduce #'+ results :key #'second))
          (effects (remove-duplicates (reduce #'append results :key #'third))))
      (format t "  ~a: ~d threads x ~d requests = ~d evaluations in ~,1f ms~%"
              (if (eq label :plain) "plain policy  " "layered policy") threads calls
              (* threads calls) elapsed)
      (format t "    wrong answers ~d, errors ~d; effects seen: ~{~(~a~)~^, ~}~%" wrong errors
              (sort (copy-list effects) #'string< :key #'symbol-name))
      (format t "    every thread saw the same compiled program~p: ~:[NO~;yes~]~%"
              (if (eq label :plain) 1 2)
              (every (lambda (p) (if (listp p)
                                     (every #'eq p (aref programs 0))
                                     (eq p (aref programs 0))))
                     programs)))))

(defparameter *chain*
  '((edge start n1) (edge n1 n2) (edge n2 n3) (edge n3 n4) (edge n4 n5)
    (node x0) (node x1) (node x2) (node x3) (node x4)
    (node x5) (node x6) (node x7) (node x8) (node x9)))

(defparameter *chain-rules*
  '((rule (reach ?x ?y) :- (edge ?x ?y))
    (rule (reach ?x ?z) :- (reach ?x ?y) (edge ?y ?z))
    (rule (cut-off ?x) :- (node ?x) (not (reach start ?x)))))

(defun section-threads ()
  (banner "7. Threads: one shared policy, 8 threads x 200 requests")
  (format t "Each thread runs the same requests in a different order; every answer~%~
             (effect, rule, obligations, feedback, default-p) is compared with the~%~
             one computed on a single thread first. The policies are fresh, so the~%~
             first compile races too.~%")
  (format t "Plain requests (forbid-overrides, no default):~%")
  (let ((p (pol:load-policy *shared-text*)))
    (dolist (s *shared-requests*)
      (let ((d (pol:evaluate-policy p (req s))))
        (format t "    ~34a ~(~12a~) ~@[~a~]~%" (call-text s) (pol:decision-effect d)
                (and (pol:decision-rule d) (pol:policy-rule-id (pol:decision-rule d)))))))
  (hammer :plain (lambda () (pol:load-policy *shared-text*)) *shared-requests*)
  ;; The layered one: user / project / session from section 1, fresh copies.
  (hammer :layered
          (lambda ()
            (apply #'pol:make-layered-policy
                   (handler-bind ((pol:policy-syntax-error #'pol:skip-rule))
                     (mapcar #'pol:load-policy (list *user-text* *project-text* *session-text*)))))
          *requests*)
  ;; logic-protocol: concurrent :assume on one program.
  (format t "~%logic-protocol: one program, 8 threads x 200 QUERY calls with :assume~%")
  (let* ((p (logic:make-program :rules *chain-rules* :facts *chain*))
         (base-before (logic:program-base-facts p))
         (model-before (logic:program-facts p))
         (xs '(x0 x1 x2 x3 x4 x5 x6 x7 x8 x9))
         (ready nil) (wrong 0) (errors 0) (lock (bt:make-lock)) start)
    (format t "  rules: reach = transitive edge; cut-off(x) :- node(x), not reach(start, x)~%")
    (format t "  base: start -> n1 -> ... -> n5, nodes x0..x9 (all cut off)~%")
    (format t "  call: :assume ((edge n5 xJ)) -> expect 9 cut-off nodes, xJ not among them~%")
    (flet ((check (x)
             ;; NIL when right, else what came back.
             (let* ((assume (list (list 'edge 'n5 x)))
                    (cut (mapcar (lambda (b) (cdr (first b)))
                                 (logic:query p '(cut-off ?x) :assume assume)))
                    (reach (logic:holds-p p (list 'reach 'start x) :assume assume)))
               (unless (and (= 9 (length cut)) (not (member x cut)) reach)
                 (format nil "~(~a~): cut-off ~(~a~), reach ~a" x cut reach)))))
      (format t "  one thread first, each xJ once: ~d wrong~%"
              (count-if-not #'null (mapcar #'check xs)))
      (let* ((samples '())
             (workers
              (loop for k below 8
                    collect (let ((k k))
                              (bt:make-thread
                               (lambda ()
                                 (loop until ready)
                                 (let ((w 0) (e 0) (mine '()))
                                   (dotimes (i 200)
                                     (let ((x (nth (mod (+ k i) 10) xs)))
                                       (handler-case
                                           (let ((bad (check x)))
                                             (when bad
                                               (incf w)
                                               (when (< (length mine) 2)
                                                 (push (format nil "thread ~d call ~d ~a" k i bad) mine))))
                                         (error (c)
                                           (incf e)
                                           (when (< (length mine) 2)
                                             (push (format nil "thread ~d call ~d ~a: ~a" k i (type-of c) c) mine))))))
                                   (bt:with-lock-held (lock)
                                     (incf wrong w) (incf errors e)
                                     (setf samples (append samples (reverse mine))))))
                               :name (format nil "logic-~d" k))))))
        (setf start (get-internal-real-time) ready t)
        (mapc #'bt:join-thread workers)
        (format t "  8 threads x 200 calls (a QUERY and a HOLDS-P each) in ~,1f ms: wrong ~d, errors ~d~%"
                (ms-since start) wrong errors)
        (loop for s in samples repeat 6 do (format t "    e.g. ~a~%" s))
        (format t "  one thread again, each xJ once: ~d wrong~%"
                (count-if-not #'null (mapcar #'check xs)))))
    (format t "  afterwards: base facts unchanged ~:[NO~;yes~] (~d), model unchanged ~:[NO~;yes~] (~d facts)~%"
            (equal base-before (logic:program-base-facts p)) (length base-before)
            (equal model-before (logic:program-facts p)) (length model-before))
    (format t "  leaked request facts (edge n5 ?x) in the program: ~d; cut-off still ~d~%"
            (length (logic:query p '(edge n5 ?x)))
            (length (logic:query p '(cut-off ?x))))))

;;; ---------------------------------------------------------------------------
;;; 8. (:exact ...) against a glob

(defun section-exact ()
  (banner "8. (:exact \"X-*\") against the glob \"X-*\"")
  (let ((exact (pol:load-policy "(defpolicy exact () (permit :id \"exact\" :action \"Header\" :resource (:exact \"X-*\")))"))
        (glob  (pol:load-policy "(defpolicy glob () (permit :id \"glob\" :action \"Header\" :resource \"X-*\"))")))
    (format t "Rule forms: ~s~%            ~s~%"
            (pol:policy-rule-form (first (pol:policy-rules exact)))
            (pol:policy-rule-form (first (pol:policy-rules glob))))
    (format t "~16a ~14a ~14a~%" "resource" "(:exact \"X-*\")" "glob \"X-*\"")
    (dolist (r '("X-*" "X-Trace" "X-" "X-?" "X-a/b" "X-*/?" "x-*" "X-\\*" "Y-*"))
      (flet ((e (p) (string-downcase (pol:decision-effect
                                      (pol:evaluate-policy p (pol:make-policy-request
                                                              :action "Header" :resources (list r)))))))
        (format t "~16s ~14a ~14a~%" r (e exact) (e glob))))))

;;; ---------------------------------------------------------------------------
;;; 9. Named default

(defparameter *cors-text* "
(defpolicy origins (:combining :forbid-overrides
                    :default (forbid :id \"origin-not-allowed\"
                                     :feedback \"This origin is not on the allow list.\"))
  (permit :id \"allow-app\" :action \"Origin\" :resource (:host \"app.example\")))")

(defun section-named-default ()
  (banner "9. A named default: :default (forbid :id ... :feedback ...)")
  (let* ((p (pol:load-policy *cors-text*))
         (dr (pol:policy-default-rule p))
         (evil (pol:evaluate-policy p (pol:make-policy-request :action "Origin" :resources '("evil.example"))))
         (app (pol:evaluate-policy p (pol:make-policy-request :action "Origin" :resources '("api.app.example")))))
    (format t "policy-default ~(~s~), policy-default-rule ~a (~(~a~)), not in policy-rules: ~:[NO~;yes~]~%"
            (pol:policy-default p) (pol:policy-rule-id dr) (pol:policy-rule-effect dr)
            (not (member dr (pol:policy-rules p))))
    (dolist (pair (list (cons "Origin(evil.example)" evil) (cons "Origin(api.app.example)" app)))
      (let ((d (cdr pair)))
        (format t "~%~a~%  decision-effect ~(~a~), decision-rule ~a, decision-default-p ~a~%  decision-feedback ~s~%"
                (car pair) (pol:decision-effect d)
                (and (pol:decision-rule d) (pol:policy-rule-id (pol:decision-rule d)))
                (pol:decision-default-p d) (pol:decision-feedback d))
        (format t "  policy-explain:~%")
        (print-indented (pol:policy-explain d) 4)
        (dolist (id '("origin-not-allowed" "allow-app"))
          (let ((w (pol:decision-why-not d id)))
            (format t "  why not ~a? -> ~:[NIL (it decided)~;~:*~s~]~@[, literal ~s~]~%"
                    id (and w (pol:policy-why-not-reason w)) (and w (pol:policy-why-not-literal w)))))))
    (format t "~%policy-proof-text of the default decision:~%")
    (print-indented (pol:policy-proof-text evil) 4)))

;;; ---------------------------------------------------------------------------
;;; 10. Numeric thresholds

(defparameter *tasks-text* "
(defpolicy tasks (:combining :last-match)
  (permit :id \"spawn\" :action \"Task\")
  (ask    :id \"busy\"  :action \"Task\" :when (>= (in-progress client) 3)
          :feedback \"Three tasks are running already; confirm a fourth.\")
  (forbid :id \"flood\" :action \"Task\" :when (> (in-progress client) 5)
          :feedback \"More than five tasks: wait for one to finish.\"))")

(defun section-thresholds ()
  (banner "10. Numeric thresholds: (>= (in-progress client) 3), (> (in-progress client) 5)")
  (let ((p (pol:load-policy *tasks-text*)))
    (format t "Conditions as stored: ~{~s~^, ~}~%"
            (remove nil (mapcar #'pol:policy-rule-condition (pol:policy-rules p))))
    (format t "~36a ~8a ~a~%" "context" "effect" "rule")
    (dolist (ctx '(() ((in-progress client 2)) ((in-progress client 3)) ((in-progress client 4))
                   ((in-progress client 5)) ((in-progress client 6)) ((in-progress client 40))
                   ((in-progress server 9)) ((in-progress client "4")) ((in-progress client four))
                   ((in-progress client 3.5)) ((in-progress client 7/2))))
      (handler-case
          (let ((d (pol:evaluate-policy p (pol:make-policy-request :action "Task" :resources '("job")
                                                                   :context ctx))))
            (format t "~36s ~8a ~a~%" ctx (string-downcase (pol:decision-effect d))
                    (pol:policy-rule-id (pol:decision-rule d))))
        (pol:policy-request-error (c)
          (format t "~36s policy-request-error: ~a~%" ctx c))))
    (let ((d (pol:evaluate-policy p (pol:make-policy-request :action "Task" :resources '("job")
                                                             :context '((in-progress client 4))))))
      (format t "~%policy-proof-text for (in-progress client 4):~%")
      (print-indented (pol:policy-proof-text d) 4)
      (let ((w (pol:decision-why-not d "flood")))
        (format t "why not flood? -> ~s, literal ~s~%"
                (pol:policy-why-not-reason w) (pol:policy-why-not-literal w))))
    (let ((d (pol:evaluate-policy p (pol:make-policy-request :action "Task" :resources '("job")
                                                             :context '((in-progress client "4"))))))
      (format t "~%(in-progress client \"4\") -> ~(~a~) by ~a: ~a~%" (pol:decision-effect d)
              (pol:policy-rule-id (pol:decision-rule d)) (pol:decision-feedback d)))))

;;; ---------------------------------------------------------------------------
;;; 11. Loading sexp text: canonical forms, circular input

(defun section-loading ()
  (banner "11. load-policy on sexp text: canonical forms, circular input refused")
  (let* ((p (pol:load-policy "(defpolicy guard (:combining :forbid-overrides)
  (permit :id \"edit\" :action \"Edit\")
  (forbid :id \"plan-edit\" :action \"Edit\" :when (and (mode :plan) (not (approved :plan)))
          :feedback \"Plan mode: propose the change, do not edit.\"))"))
         (rule (second (pol:policy-rules p)))
         (d (pol:evaluate-policy p (pol:make-policy-request :action "Edit" :resources '("a.lisp")))))
    (format t "rule form:  ~s~%condition:  ~s~%" (pol:policy-rule-form rule) (pol:policy-rule-condition rule))
    (let ((w (pol:decision-why-not d "plan-edit")))
      (format t "Edit(a.lisp) outside plan mode is ~(~a~); why not plan-edit? -> ~s, literal ~s~%"
              (pol:decision-effect d) (pol:policy-why-not-reason w) (pol:policy-why-not-literal w)))
    (format t "uninterned symbols anywhere in the rule form: ~:[none~;SOME~]~%"
            (labels ((walk (x) (cond ((symbolp x) (and x (null (symbol-package x))))
                                     ((consp x) (or (walk (car x)) (walk (cdr x)))))))
              (walk (pol:policy-rule-form rule)))))
  (format t "~%Circular text (#1= ... #1#), loaded inside a USE-VALUE handler:~%")
  (let* ((text "(defpolicy loop () . #1=((permit :action \"Read\") . #1#))")
         (fallback (pol:load-policy "(defpolicy deny-all (:default :forbid))"))
         (restarts '())
         (p (handler-bind ((pol:policy-syntax-error
                             (lambda (c)
                               (format t "  policy-syntax-error: ~a~%"
                                       (pol:policy-error-reason c))
                               (setf restarts (mapcar #'restart-name (compute-restarts c)))
                               (format t "  restarts: ~{~(~a~)~^, ~}~%  -> invoking USE-VALUE with the deny-all policy~%"
                                       (remove nil restarts))
                               (use-value fallback c))))
              (pol:load-policy text))))
    (format t "  text: ~a~%  load-policy returned ~a (default ~(~a~)); Read(x) -> ~(~a~)~%"
            text (pol:policy-name p) (pol:policy-default p)
            (pol:decision-effect (pol:evaluate-policy p (pol:make-policy-request :action "Read" :resources '("x")))))))

;;; ---------------------------------------------------------------------------
;;; 12. logic-protocol 0.4.0

(defun chain-rules (n)
  (loop for i from 1 to n
        collect (list 'rule (list (intern (format nil "R~d" i) :harness-demos-policy) '?x) :-
                      (list (intern (format nil "R~d" (1- i)) :harness-demos-policy) '?x))))

(defun section-logic ()
  (banner "12. logic-protocol 0.4.0: reserved names, batch add-rules, explain :depth")
  (format t "+reserved-relation-names+: ~(~{~a~^ ~}~)~%" logic:+reserved-relation-names+)
  (dolist (form '((rule (next ?d ?e) :- (edge ?d ?e))
                  (rule (p ?x) :- (choice ?x))
                  (rule (glob ?x) :- (edge ?x ?y))))
    (handler-case (progn (logic:parse-rule form) (format t "~s: accepted~%" form))
      (logic:logic-syntax-error (c) (format t "~s~%  ~a: ~a~%" form (type-of c) c))))
  (handler-case (progn (logic:query (logic:make-program) '(weak ?x)) (format t "query (weak ?x): accepted~%"))
    (logic:logic-syntax-error (c) (format t "query (weak ?x)~%  ~a: ~a~%" (type-of c) c)))
  (format t "~%add-rules on a chain r(i) :- r(i-1), one batch per program:~%")
  (dolist (n '(250 1000))
    (let* ((rules (chain-rules n)) (p (logic:make-program)) (start (get-internal-real-time)))
      (logic:add-rules p rules)
      (format t "  ~4d rules: ~,1f ms (one stratification)~%" n (ms-since start))))
  (let* ((rules (chain-rules 1000)) (p (logic:make-program)) (start (get-internal-real-time)))
    (dolist (r rules) (logic:add-rule p r))
    (format t "  1000 rules one add-rule call at a time: ~,1f ms (a stratification per call)~%" (ms-since start)))
  (let* ((p (logic:make-program :rules (chain-rules 1000) :facts '((r0 a) (r0 b))))
         (goal (list (intern "R1000" :harness-demos-policy) 'a))
         (start (get-internal-real-time))
         (full (logic:explain p goal))
         (t-full (ms-since start))
         (cut (logic:explain p goal :depth 3)))
    (format t "~%explain ~(~s~) on the 1000-rule chain (~,1f ms):~%" goal t-full)
    (format t "  full proof: height ~d, proof-rules ~d, base facts ~s~%"
            (logic:proof-height full) (length (logic:proof-rules full)) (logic:proof-base-facts full))
    (format t "  :depth 3: height ~d, proof-rules ~d, root first:~%" (logic:proof-height cut) (length (logic:proof-rules cut)))
    (let ((*print-pretty* nil) (*print-case* :downcase))
      (dolist (r (logic:proof-rules cut)) (format t "    ~s~%" (logic:rule-form r))))
    (format t "  the cut tree:~%")
    (print-proof cut)
    (format t "  proof-truncated-p: root ~a, depth-3 node ~a; the full proof is unchanged: ~:[NO~;yes~] (height ~d)~%"
            (logic:proof-truncated-p cut)
            (logic:proof-truncated-p (first (logic:proof-premises (first (logic:proof-premises (first (logic:proof-premises cut)))))))
            (= 1000 (logic:proof-height full)) (logic:proof-height full))))

;;; ---------------------------------------------------------------------------
;;; 13. Action-scoped named defaults (policy-protocol 0.4.0)

(defparameter *scoped-text* "
(defpolicy cors (:combining :forbid-overrides)
  (permit :id \"allow-app\"   :action \"Origin\" :resource (:host \"app.example\"))
  (permit :id \"allow-get\"   :action \"Method\" :resource (:exact \"GET\"))
  (permit :id \"allow-token\" :action \"Header\" :resource (:exact \"x-token\"))
  (default (forbid :id \"origin-not-allowed\" :for-action \"Origin\"
                   :feedback \"This origin is not on the allow list.\"))
  (default (forbid :id \"method-not-allowed\" :for-action \"Method\"
                   :feedback \"Only GET is allowed.\"))
  (default (forbid :id \"header-not-allowed\" :for-action \"Header\"
                   :feedback \"Only x-token may be sent.\")))")

(defun use-value-load (label text value)
  "Load TEXT; on POLICY-SYNTAX-ERROR print it and invoke USE-VALUE with VALUE."
  (format t "~%~a:~%  text: ~a~%" label (string-trim '(#\Newline #\Space) text))
  (let ((p (handler-bind ((pol:policy-syntax-error
                            (lambda (c)
                              (format t "  policy-syntax-error: ~a~%" (pol:policy-error-reason c))
                              (format t "  restarts: ~{~(~a~)~^, ~}~%  -> invoking USE-VALUE with ~s~%"
                                      (remove nil (mapcar #'restart-name (compute-restarts c))) value)
                              (use-value value c))))
             (pol:load-policy text))))
    (format t "  load-policy returned ~a: policy-default ~(~s~), policy-defaults ~s~%"
            (pol:policy-name p) (pol:policy-default p)
            (mapcar #'pol:policy-rule-id (pol:policy-defaults p)))
    p))

(defun section-scoped-defaults ()
  (banner "13. Scoped named defaults: (default (forbid :id ... :for-action GLOB ...))")
  (let ((p (pol:load-policy *scoped-text*))
        (ids '("origin-not-allowed" "method-not-allowed" "header-not-allowed")))
    (format t "policy-defaults (tried in order): ~{~a~^, ~}~%"
            (mapcar (lambda (r) (format nil "~a for ~s" (pol:policy-rule-id r) (pol:policy-rule-action r)))
                    (pol:policy-defaults p)))
    (format t "policy-default ~s, policy-default-rule ~s (no default for every action)~%"
            (pol:policy-default p) (pol:policy-default-rule p))
    (format t "~%~24a ~12a ~19a ~9a ~a~%" "request" "effect" "decision-rule" "default-p" "why-not origin / method / header default")
    (dolist (spec '(("Origin" "evil.example" ()) ("Method" "DELETE" ()) ("Header" "x-other" ())
                    ("Origin" "api.app.example" ()) ("Method" "GET" ()) ("Cookie" "session" ())))
      (let ((d (pol:evaluate-policy p (req spec))))
        (format t "~24a ~12a ~19a ~9a ~{~(~a~)~^ / ~}~%"
                (call-text spec) (string-downcase (pol:decision-effect d))
                (if (pol:decision-rule d) (pol:policy-rule-id (pol:decision-rule d)) "-")
                (pol:decision-default-p d)
                (mapcar (lambda (id) (let ((w (pol:decision-why-not d id)))
                                       (if w (pol:policy-why-not-reason w) "nil")))
                        ids))))
    (format t "  (nil = it decided; :action = a default for another action; :overridden = a rule decided)~%")
    (let ((d (pol:evaluate-policy p (req '("Method" "DELETE" ())))))
      (format t "~%Method(DELETE):~%  decision-feedback ~s~%  policy-explain:~%" (pol:decision-feedback d))
      (print-indented (pol:policy-explain d) 4)
      (format t "  policy-proof-text:~%")
      (print-indented (pol:policy-proof-text d) 4)))
  (format t "~%A default for every other action comes after the scoped ones:~%")
  (let ((p (pol:load-policy "(defpolicy m ()
  (permit :id \"allow-get\" :action \"Method\" :resource (:exact \"GET\"))
  (default (forbid :id \"method-not-allowed\" :for-action \"Method\"))
  (default (ask :id \"anything-else\" :feedback \"Not listed: ask.\")))")))
    (format t "  policy-defaults ~s; policy-default ~(~s~), policy-default-rule ~a~%"
            (mapcar #'pol:policy-rule-id (pol:policy-defaults p)) (pol:policy-default p)
            (pol:policy-rule-id (pol:policy-default-rule p)))
    (dolist (spec '(("Method" "DELETE" ()) ("Cookie" "session" ())))
      (let ((d (pol:evaluate-policy p (req spec))))
        (format t "  ~16a -> ~(~a~) by ~a~%" (call-text spec) (pol:decision-effect d)
                (pol:policy-rule-id (pol:decision-rule d))))))
  (use-value-load "Two defaults for every action, USE-VALUE :ask"
                  "(defpolicy two () (default (forbid :id \"a\")) (default (ask :id \"b\")))"
                  :ask)
  (let ((p (use-value-load "The same glob twice, USE-VALUE with one scoped default"
                           "(defpolicy dup () (default (forbid :id \"m1\" :for-action \"Method\")) (default (ask :id \"m2\" :for-action \"Method\")))"
                           '((forbid :id "m1" :for-action "Method")))))
    (format t "  Method(DELETE) -> ~(~a~); Cookie(x) -> ~(~a~)~%"
            (pol:decision-effect (pol:evaluate-policy p (req '("Method" "DELETE" ()))))
            (pol:decision-effect (pol:evaluate-policy p (req '("Cookie" "x" ())))))))
