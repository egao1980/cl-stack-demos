;;;; A tour of rove-fixtures 0.1.1. Every result with a known answer is
;;;; checked; the summary counts mismatches.

(in-package #:harness-demos-fixtures)

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  (incf *checks*)
  (if (funcall test actual expected)
      (format t "  ok   ~a~%" label)
      (progn (incf *mismatches*)
             (format t "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected)))
  actual)

(defmacro section (title &body body)
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (format t "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

(defun kinds ()
  "The log, oldest first, as (WHAT FIXTURE) pairs."
  (mapcar (lambda (line)
            (let ((words (uiop:split-string line :separator " ")))
              (list (first words) (find-if (lambda (w) (plusp (length w))) (rest words)))))
          (reverse *log*)))

(defun section-1 ()
  (section "1. DEFFIXTURE + WITH-FIXTURE: a scratch directory, set up and deleted"
    (let ((*log* '()) seen)
      (with-fixture (dir tmp-dir)
        (setf seen dir)
        (format t "  body sees ~a, exists: ~a~%" (car (last (pathname-directory dir))) (and (probe-file dir) t)))
      (check (probe-file seen) nil "the directory is gone after WITH-FIXTURE"))))

(defun section-2 ()
  (section "2. Dependencies: STORE needs TMP-DIR; an active TMP-DIR is reused"
    (let ((*log* '()))
      (with-fixture (file store)
        (store-put file :x 42)
        (check (store-get file :x) 42 "store-get after store-put")
        (check (equal (fixture-value 'tmp-dir)
                      (uiop:pathname-directory-pathname file))
               t "TMP-DIR is active inside STORE, and holds the store file"))
      (check (kinds) '(("setup" "tmp-dir") ("setup" "store")
                       ("teardown" "store") ("teardown" "tmp-dir"))
             "setup in dependency order, teardown in reverse"))
    (let ((*log* '()))
      (format t "  -- with an outer TMP-DIR:~%")
      (with-fixture (dir tmp-dir)
        (with-fixture (file store)
          (check (equal dir (uiop:pathname-directory-pathname file)) t
                 "STORE reused the outer TMP-DIR")))
      (check (count "tmp-dir" (kinds) :key #'second :test #'equal) 2
             "one TMP-DIR setup and one teardown"))))

(defun section-3 ()
  (section "3. Teardown on every exit: error, throw"
    (let ((*log* '()))
      (handler-case (with-fixtures ((n counter) (dir tmp-dir))
                      (declare (ignore n dir))
                      (error "the test body failed"))
        (error (c) (format t "  caught: ~a~%" c)))
      (check (mapcar #'first (kinds)) '("setup" "setup" "teardown" "teardown")
             "both fixtures torn down after the error, newest first"))
    (let ((*log* '()))
      (catch 'done
        (with-fixture (n counter) (declare (ignore n)) (throw 'done nil)))
      (check (mapcar #'first (kinds)) '("setup" "teardown") "torn down on THROW"))))

(defun section-4 ()
  (section "4. USE-FIXTURES :each / :suite on a Rove suite with a failing test"
    (let* ((*log* '())
           (result (rove:run-suite :harness-demos-fixtures/suite :style :spec)))
      (check result nil "the suite fails (PUT-THEN-GET-WRONG is wrong on purpose)")
      (let ((k (kinds)))
        (check (count '("setup" "counter") k :test #'equal) 3 "three :each COUNTER instances")
        (check (count '("teardown" "counter") k :test #'equal) 3
               "all three torn down, the failing test's included")
        (check (count '("setup" "store") k :test #'equal) 1 "one :suite STORE")
        (check (car (last k)) '("teardown" "tmp-dir") "the suite's TMP-DIR goes last")))))

(defvar *mode* nil)

(defun section-5 ()
  (section "5. A hand-written hook combined with fixtures: CALL-WITH-FIXTURES"
    (let ((*log* '()))
      (check (let ((*mode* :strict))
               (call-with-fixtures '(counter tmp-dir)
                                   (lambda () (list *mode* (integerp (fixture-value 'counter))))))
             '(:strict t) "own binding and fixtures both visible")
      (format t "  In a test file: (rove:each-around (run) (let ((*mode* :strict)) (call-with-fixtures '(counter) run)))~%"))))

(defun section-6 ()
  (section "6. Conditions and restarts"
    (handler-case (fixture-value 'store)
      (fixture-not-active (c)
        (format t "  fixture-not-active: ~a~%" c)
        (check (fixture-error-name c) 'store "FIXTURE-ERROR-NAME")))
    (check (handler-bind ((fixture-not-active (lambda (c) (use-value :default c))))
             (fixture-value 'store))
           :default "USE-VALUE restart of FIXTURE-NOT-ACTIVE")
    (handler-case (with-fixture (x no-such-fixture) x)
      (undefined-fixture (c) (format t "  undefined-fixture: ~a~%" c)))
    (let ((*log* '()))
      (check (handler-bind ((undefined-fixture (lambda (c) (use-value 'counter c))))
               (with-fixture (x no-such-fixture) (integerp x)))
             t "USE-VALUE restart of UNDEFINED-FIXTURE sets up COUNTER instead"))
    (handler-case (macroexpand-1 '(deffixture forgetful () (print :setup)))
      (fixture-did-not-yield (c)
        (format t "  fixture-did-not-yield (at macroexpansion): ~a~%" c)
        (check (typep c 'fixture-definition-error) t "a FIXTURE-DEFINITION-ERROR")))))

(defun section-7 ()
  (section "7. Teardown levels: an inner level fails, the outer one still runs"
    (let ((*log* '()))
      (handler-case (with-fixture (n two-level) (declare (ignore n)))
        (error (c) (format t "  caught: ~a~%" c)))
      (check (length *log*) 3 "setup, the failing inner level and the outer level all ran"))))

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0 *failed-sections* '())
  (format t "rove ~a, rove-fixtures ~a, ~a ~a~%"
          (asdf:component-version (asdf:find-system "rove"))
          (asdf:component-version (asdf:find-system "rove-fixtures"))
          (lisp-implementation-type) (lisp-implementation-version))
  (section-1) (section-2) (section-3) (section-4) (section-5) (section-6)
  (section-7)
  (banner "Summary")
  (format t "  ~d checks, ~d mismatches, ~d sections stopped~%"
          *checks* *mismatches* (length *failed-sections*))
  (and (zerop *mismatches*) (null *failed-sections*)))
