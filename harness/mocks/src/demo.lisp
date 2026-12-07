;;;; A tour of rove 0.13.2's rove/mock on the rate-quoting app of app.lisp.
;;;; Sections 1-10 drive the mocks directly, 11 runs a Rove suite, 12 runs the
;;;; same scenarios through Python unittest.mock and compares the records.
;;;; Every result with a known answer is checked; the summary counts mismatches.

(in-package #:harness-demos-mocks)

;;; Bookkeeping -----------------------------------------------------------------

(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args)
  (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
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

(defun tidy (string)
  "STRING with the home directory shown as ~/."
  (let ((home (namestring (user-homedir-pathname))))
    (loop for pos = (search home string)
          while pos
          do (setf string (concatenate 'string (subseq string 0 pos) "~/"
                                       (subseq string (+ pos (length home))))))
    string))

(defun thread-label (thread)
  (if (eq thread (bt2:current-thread)) "<demo thread>" (bt2:thread-name thread)))

(defun fake-response (status body)
  "An http-protocol response, as cl-stack-http's GET returns one."
  (make-instance 'hp:http-response
                 :status status :body body
                 :headers (let ((h (make-hash-table :test 'equal)))
                            (setf (gethash "content-type" h) "text/plain")
                            h)))

(defun fake-get (url &rest keys)
  "A replacement for HTTP:GET: answers from *RATES* by the URL's last segment."
  (declare (ignore keys))
  (let ((rate (cdr (assoc (subseq url (1+ (position #\/ url :from-end t))) *rates*
                          :test #'string=))))
    (if rate (fake-response 200 rate) (fake-response 404 "unknown currency"))))

(defun clock-at (&rest seconds)
  "A DT:NOW replacement reading SECONDS one call at a time."
  (lambda (&optional clock)
    (declare (ignore clock))
    (dt:make-instant (pop seconds))))

(defun show-call (args)
  "(url :headers ((\"Accept\" . \"text/plain\"))) -> \"url Accept=text/plain\"."
  (format nil "~a~{ ~a~}" (first args)
          (mapcar (lambda (h) (format nil "~a=~a" (car h) (cdr h)))
                  (getf (rest args) :headers))))

(defun show-values (values)
  (mapcar (lambda (v) (if (typep v 'hp:http-response)
                          (format nil "#<response ~d ~s>" (hp:response-status v)
                                  (let ((b (hp:response-body v)))
                                    (if (stringp b) b (babel:octets-to-string b))))
                          v))
          values))

(defvar *origin-port* nil)

(defun origin-url () (format nil "http://127.0.0.1:~d" *origin-port*))

;;; 1. Setup --------------------------------------------------------------------

(defun demo-setup ()
  (let ((closer (asdf:find-system "closer-mop")))
    (out "rove ~a, rove/mock loaded: ~:[no~;yes~]; closer-mop ~a from~%  ~a~%"
         (asdf:component-version (asdf:find-system "rove"))
         (find-package "ROVE/MOCK")
         (asdf:component-version closer)
         (tidy (namestring (asdf:system-source-directory closer))))
    (check (asdf:component-version (asdf:find-system "rove")) "0.13.2" "rove version")
    (check (and (search "cl-repository" (namestring (asdf:system-source-directory closer))) t)
           t "closer-mop from the cl-repo store"))
  (out "~%The app (src/app.lisp) quotes US cents in another currency. It asks a rates~%~
        service with cl-stack-http's GET, caches each rate for ~d s by the datetime-protocol~%~
        clock (DT:NOW), and converts with the inlined TO-CENTS. A real run against the~%~
        loopback rates service on ~a, no mocks:~%~%" *max-age* (origin-url))
  (clear-cache)
  (let ((*rates-url* (origin-url)))
    (dolist (c '("EUR" "JPY"))
      (multiple-value-bind (cents currency rate) (quote-price 1999 c)
        (out "  (quote-price 1999 ~s) => ~d ~a at rate ~a~%" c cents currency rate)))
    (check (quote-price 1999 "EUR") 2167 "real EUR quote"))
  (out "  origin log: ~s~%" (origin-log)))

;;; 2. WITH-MOCKED-FUNCTIONS: the binding options ---------------------------------

(defun demo-options ()
  (clear-cache)
  (out "a. A replacement function. HTTP:GET is answered by FAKE-GET, no network:~%")
  (with-mocked-functions ((http:get #'fake-get :as get))
    (out "   (quote-price 1999 \"EUR\") => ~d, (quote-price 1999 \"JPY\") => ~d~%"
         (check (quote-price 1999 "EUR") 2167 "EUR via replacement")
         (check (quote-price 1999 "JPY") 302589 "JPY via replacement"))
    (out "   the :as handle prints as ~a~%" get)
    (out "   (mock-name get) => ~s~%" (mock-name get))
    (check (mock-call-count get) 2 "replacement calls"))
  (clear-cache)
  (out "~%b. :returns is evaluated once; every call returns its values.~%")
  (let ((evaluated 0))
    (with-mocked-functions ((http:get :returns (progn (incf evaluated) (fake-response 200 "0.9"))
                                      :as get))
      (let ((rates (list (fetch-rate "EUR") (fetch-rate "GBP") (fetch-rate "CHF"))))
        (out "   three fetches => ~s; the :returns form ran ~d time~:p, the mock was called ~d times~%"
             rates evaluated (mock-call-count get))
        (check rates '(9/10 9/10 9/10) "constant returns")
        (check evaluated 1 ":returns evaluated once"))))
  (with-mocked-functions ((rate-url :returns (values "http://mirror.test/rate/EUR" :mirror)))
    (out "   multiple values: (multiple-value-list (rate-url \"EUR\")) => ~s~%"
         (check (multiple-value-list (rate-url "EUR")) '("http://mirror.test/rate/EUR" :mirror)
                ":returns values")))
  (out "~%c. No option: the mock returns NIL and records the call.~%")
  (let ((*rates-url* (origin-url)))
    (clear-cache)
    (cached-rate "EUR")
    (with-mocked-functions ((clear-cache :as cc))
      (out "   (clear-cache) => ~s, calls ~d; the cache still holds EUR: ~:[no~;yes~]~%"
           (clear-cache) (mock-call-count cc)
           (gethash "EUR" harness-demos-mocks/app::*cache*))
      (check (gethash "EUR" harness-demos-mocks/app::*cache*) '(5421/5000) "cache kept"
             :test (lambda (a b) (equal (car a) (car b))))))
  (out "~%d. :wraps t, a spy: the real cl-stack-http GET runs against the loopback origin.~%")
  (clear-cache)
  (let ((*rates-url* (origin-url))
        (before (length (origin-log))))
    (with-mocked-functions ((http:get :wraps t :as spy))
      (let ((cents (quote-price 1999 "GBP"))
            (call (first (mock-calls spy))))
        (out "   (quote-price 1999 \"GBP\") => ~d~%" cents)
        (out "   recorded args:   ~a~%" (show-call (mock-call-args call)))
        (out "   recorded values: ~a, returned-p ~s~%"
             (show-values (mock-call-values call)) (mock-call-returned-p call))
        (out "   the origin saw:  ~s~%" (nthcdr before (origin-log)))
        (check cents 1585 "spy quote")
        (check (hp:response-status (first (mock-call-values call))) 200 "spy status")
        (check (nthcdr before (origin-log)) '(("/rate/GBP" "text/plain")) "origin saw the spy call"))))
  (out "~%e. :create t: PAGE-ONCALL is not defined here (the ops module defines it).~%")
  (out "   before: fboundp ~s~%" (fboundp 'page-oncall))
  (with-mocked-functions ((page-oncall :create t :as page))
    (funcall 'page-oncall "test page")
    (out "   inside: fboundp ~s, calls ~s~%" (and (fboundp 'page-oncall) t) (mock-call-args-list page))
    (check (mock-call-args-list page) '(("test page")) "created mock calls"))
  (out "   after:  fboundp ~s~%" (fboundp 'page-oncall))
  (check (fboundp 'page-oncall) nil "created function unbound again")
  (out "~%f. Two options at once are refused when the form is expanded:~%")
  (handler-case (macroexpand-1 '(with-mocked-functions ((http:get :returns 1 :wraps t)) nil))
    (error (e) (out "   ~a~%" e))))

;;; 3. Call records and the checks ------------------------------------------------

(defun failing-get (url &rest keys)
  (if (search "XXX" url)
      (error "no route to ~a" url)
      (apply #'fake-get url keys)))

(defun demo-records ()
  (out "Three fetches through a mocked GET; the third (XXX) signals an error.~%~%")
  (with-mocked-functions ((http:get #'failing-get :as get))
    (fetch-rate "EUR")
    (fetch-rate "GBP")
    (handler-case (fetch-rate "XXX") (error (e) (out "  (fetch-rate \"XXX\") signalled: ~a~%~%" e)))
    (out "  #  args                                           values                 returned-p thread~%")
    (loop for call in (mock-calls get) for i from 1
          do (out "  ~d  ~46a ~22a ~10s ~a~%" i (show-call (mock-call-args call))
                  (show-values (mock-call-values call)) (mock-call-returned-p call)
                  (thread-label (mock-call-thread call))))
    (check (mapcar #'mock-call-returned-p (mock-calls get)) '(t t nil) "returned-p")
    (let ((eur (list (rate-url "EUR") :headers '(("Accept" . "text/plain"))))
          (gbp (list (rate-url "GBP") :headers '(("Accept" . "text/plain"))))
          (jpy (list (rate-url "JPY") :headers '(("Accept" . "text/plain")))))
      (out "~%  check                                  unittest.mock               result~%")
      (flet ((row (form python value expected)
               (out "  ~38a ~27a ~s~%" form python value)
               (check value expected form)))
        (row "(mock-call-count get)" "call_count" (mock-call-count get) 3)
        (row "(mock-called-p get)" "called" (mock-called-p get) t)
        (row "(mock-last-call-args get)" "call_args"
             (show-call (mock-last-call-args get)) "http://rates.test/rate/XXX Accept=text/plain")
        (row "(mock-call-args-list get) URLs" "call_args_list"
             (mapcar #'first (mock-call-args-list get))
             (list (rate-url "EUR") (rate-url "GBP") (rate-url "XXX")))
        (row "(mock-called-with-p get EUR..)" "assert_called_with" (apply #'mock-called-with-p get eur) nil)
        (row "(mock-any-call-p get GBP..)" "assert_any_call" (apply #'mock-any-call-p get gbp) t)
        (row "(mock-any-call-p get JPY..)" "assert_any_call" (apply #'mock-any-call-p get jpy) nil)
        (row "(mock-called-once-with-p get EUR..)" "assert_called_once_with"
             (apply #'mock-called-once-with-p get eur) nil)
        (mock-reset get)
        (row "after (mock-reset get): count" "reset_mock()" (mock-call-count get) 0)
        (row "after (mock-reset get): called-p" "called" (mock-called-p get) nil)
        (fetch-rate "CHF")
        (row "one CHF fetch: called-once-with-p" "assert_called_once_with"
             (mock-called-once-with-p get (rate-url "CHF") :headers '(("Accept" . "text/plain"))) t))))
  (out "~%  MAKE-MOCK gives a standalone recording callback:~%")
  (let* ((m (make-mock :name 'on-quote :function (lambda (cents) (* 2 cents))))
         (result (mapcar (mock-function m) '(100 250))))
    (out "    (mapcar (mock-function m) '(100 250)) => ~s~%    ~a, args ~s~%"
         result m (mock-call-args-list m))
    (check result '(200 500) "make-mock results")
    (check (mock-call-args-list (make-mock)) nil "fresh mock")))

;;; 4. A mocked clock: the cache expires ------------------------------------------

(defparameter *cache-plan*
  '((1000 "EUR") (1030 "EUR") (1059 "EUR") (1060 "EUR") (1090 "GBP") (1150 "EUR")))

(defun run-cache-scenario ()
  "The cache scenario of section 4, also run by Python. Returns the row."
  (clear-cache)
  (with-mocked-functions ((dt:now (apply #'clock-at (mapcar #'first *cache-plan*)) :as clock)
                          (http:get #'fake-get :as get))
    (let* ((fetched '())
           (quotes (loop for (nil c) in *cache-plan*
                         collect (let ((before (mock-call-count get)))
                                   (prog1 (quote-price 1999 c)
                                     (push (/= before (mock-call-count get)) fetched))))))
      (values
       (list "cache"
             :count (mock-call-count get)
             :calls (mapcar #'show-call (mock-call-args-list get))
             :quotes quotes
             :called-with-eur (mock-called-with-p get (rate-url "EUR") :headers '(("Accept" . "text/plain")))
             :called-once (mock-called-once-with-p get (rate-url "EUR") :headers '(("Accept" . "text/plain")))
             :any-call-gbp (mock-any-call-p get (rate-url "GBP") :headers '(("Accept" . "text/plain"))))
       get clock (reverse fetched)))))

(defun demo-clock ()
  (out "DT:NOW is mocked with a clock that reads 1000, 1030, ... and HTTP:GET with~%~
        FAKE-GET. *MAX-AGE* is ~d s.~%~%" *max-age*)
  (multiple-value-bind (row get clock fetched) (run-cache-scenario)
    (declare (ignore get))
    (out "  t      currency  quote  GET called~%")
    (loop for (s c) in *cache-plan*
          for q in (getf (rest row) :quotes)
          for f in fetched
          do (out "  ~4d   ~8a  ~5d  ~:[-~;yes~]~%" s c q f))
    (check fetched '(t nil nil t t t) "fetch pattern")
    (out "~%  clock calls ~d, GET calls ~d (t=1000, 1060, 1090 for GBP, 1150)~%"
         (mock-call-count clock) (getf (rest row) :count))
    (check (getf (rest row) :count) 4 "fetches")
    (check (mock-call-count clock) 6 "clock reads")))

;;; 5. Restore on every exit ------------------------------------------------------

(defun demo-restore ()
  (let ((original (fdefinition 'http:get)))
    (flet ((report (how)
             (let ((back (eq (fdefinition 'http:get) original)))
               (out "  ~28a original back: ~s~%" how back)
               (check back t how))))
      (let (mock)
        (handler-case
            (with-mocked-functions ((http:get (lambda (&rest a) (declare (ignore a)) (error "boom"))
                                              :as m))
              (setf mock m)
              (fetch-rate "EUR"))
          (error (e) (out "  error ~s escaped the form~%" (princ-to-string e))))
        (report "after an error:")
        (out "  the failing call was recorded, returned-p ~s~%"
             (mock-call-returned-p (first (mock-calls mock)))))
      (catch 'done
        (with-mocked-functions ((http:get :returns nil))
          (throw 'done nil)))
      (report "after THROW:")
      (block out
        (with-mocked-functions ((http:get :returns nil))
          (return-from out nil)))
      (report "after RETURN-FROM:")
      (tagbody
         (with-mocked-functions ((http:get :returns nil))
           (go done))
       done)
      (report "after GO:")
      (let ((inside nil))
        (with-mocked-functions ((http:get :returns nil))
          (setf inside (eq (fdefinition 'http:get) original)))
        (out "  inside the form the original is installed: ~s~%" inside)
        (check inside nil "mock installed inside")))))

;;; 6. Nesting ----------------------------------------------------------------------

(defun run-nesting-scenario ()
  "Python runs the same: an error exit, then two nested mocks of GET."
  (let ((original (fdefinition 'http:get)) after-error rates)
    (ignore-errors
     (with-mocked-functions ((http:get :returns (fake-response 200 "1.10")))
       (error "boom")))
    (setf after-error (eq (fdefinition 'http:get) original))
    (with-mocked-functions ((http:get :returns (fake-response 200 "1.10") :as outer))
      (push (fetch-rate "EUR") rates)
      (with-mocked-functions ((http:get :returns (fake-response 200 "2.20") :as inner))
        (push (fetch-rate "EUR") rates)
        (out "  inner level: rate ~a, inner calls ~d, outer calls ~d~%"
             (first rates) (mock-call-count inner) (mock-call-count outer)))
      (push (fetch-rate "EUR") rates)
      (out "  outer level again: rate ~a, outer calls ~d (the inner call is not in it)~%"
           (first rates) (mock-call-count outer))
      (check (mock-call-count outer) 2 "outer calls"))
    (list "nesting" :after-error after-error :rates (reverse rates)
                    :restored (eq (fdefinition 'http:get) original))))

(defun demo-nesting ()
  (out "Outer GET returns \"1.10\", inner GET returns \"2.20\".~%~%")
  (let ((row (run-nesting-scenario)))
    (out "  rates outer / inner / outer: ~s; original back at the end: ~s~%"
         (getf (rest row) :rates) (getf (rest row) :restored))
    (check (getf (rest row) :rates) '(11/10 11/5 11/10) "nested rates")
    (check (getf (rest row) :restored) t "nested restore"))
  (out "~%  Two names in one form, the clock and GET, are put back in reverse order:~%")
  (let ((now (fdefinition 'dt:now)) (get (fdefinition 'http:get)))
    (with-mocked-functions ((dt:now (clock-at 5)) (http:get #'fake-get))
      (out "    inside: now-seconds ~d, fetch-rate CHF ~a~%" (now-seconds) (fetch-rate "CHF")))
    (out "    after: both originals back: ~s~%"
         (check (and (eq now (fdefinition 'dt:now)) (eq get (fdefinition 'http:get))) t "both back"))))

;;; 7. Calls from several real threads ----------------------------------------------

(defun run-threads-scenario ()
  (with-mocked-functions ((http:get #'fake-get :as get))
    (let ((result (fetch-rates '("EUR" "GBP" "JPY" "CHF")))
          (calls (mapcar (lambda (c) (format nil "~a ~a" (first (mock-call-args c))
                                             (thread-label (mock-call-thread c))))
                         (mock-calls get))))
      (values (list "threads" :count (mock-call-count get)
                              :calls (sort (copy-list calls) #'string<)
                              :distinct-threads (length (remove-duplicates
                                                         (mapcar #'mock-call-thread (mock-calls get))))
                              :main-thread-called (and (member (bt2:current-thread)
                                                               (mapcar #'mock-call-thread (mock-calls get)))
                                                       t))
              result))))

(defun demo-threads ()
  (out "FETCH-RATES starts one thread per currency. The swap is global, so each thread~%~
        calls the mock, and each record keeps its calling thread.~%~%")
  (multiple-value-bind (row result) (run-threads-scenario)
    (out "  result: ~s~%" result)
    (dolist (c (getf (rest row) :calls)) (out "  recorded: ~a~%" c))
    (check (getf (rest row) :distinct-threads) 4 "4 threads")
    (check (getf (rest row) :main-thread-called) nil "no call from the demo thread"))
  (out "~%  8 threads x 50 GETs each into one mock:~%")
  (with-mocked-functions ((http:get #'fake-get :as get))
    (mapc #'bt2:join-thread
          (loop for i below 8
                collect (let ((i i))
                          (bt2:make-thread (lambda ()
                                             (dotimes (k 50) (fetch-rate (if (evenp k) "EUR" "GBP"))))
                                           :name (format nil "worker ~d" i)))))
    (let* ((calls (mock-calls get))
           (per (loop for i below 8
                      for name = (format nil "worker ~d" i)
                      collect (count name calls :key (lambda (c) (bt2:thread-name (mock-call-thread c)))
                                                :test #'string=))))
      (out "    call count ~d, records ~d, per thread ~s, all returned: ~s~%"
           (mock-call-count get) (length calls) per (every #'mock-call-returned-p calls))
      (check (mock-call-count get) 400 "400 calls")
      (check per (make-list 8 :initial-element 50) "50 per thread")
      (check (count (rate-url "EUR") (mock-call-args-list get) :key #'first :test #'string=) 200
             "200 EUR calls"))))

;;; 8. WITH-MOCKED-METHODS ------------------------------------------------------------

(defun method-count (name)
  (length (closer-mop:generic-function-methods (fdefinition name))))

(defun demo-methods ()
  (let ((real (now-seconds))
        (other (make-instance 'dt:system-clock)))
    (out "DT:CLOCK-NOW is the datetime-protocol clock's generic function; DT:NOW calls it~%~
          on DT:*CLOCK*. Real clock now: ~:[before~;after~] 2026-01-01.~%~%" (> real 1767225600))
    (out "a. An eql specializer: only the ambient clock object is stopped.~%")
    (with-mocked-methods (((dt:clock-now :as m) ((c (eql dt:*clock*))) (dt:make-instant 1800000000)))
      (let ((other-now (dt:instant-seconds (dt:now other))))
        (out "   (now-seconds) => ~d; another SYSTEM-CLOCK still reads the real time: ~:[no~;yes~]~%"
             (now-seconds) (< (abs (- other-now real)) 60))
        (out "   ~a, arg classes ~s~%" m (mapcar (lambda (a) (class-name (class-of (first a))))
                                               (mock-call-args-list m)))
        (check (now-seconds) 1800000000 "eql method")
        (check (< (abs (- other-now real)) 60) t "other clock real")))
    (out "~%b. :around with CALL-NEXT-METHOD: every SYSTEM-CLOCK runs one hour ahead.~%")
    (with-mocked-methods (((dt:clock-now :as m) :around ((c dt:system-clock))
                           (dt:make-instant (+ 3600 (dt:instant-seconds (call-next-method))))))
      (let ((ahead (- (now-seconds) real)))
        (out "   (now-seconds) - real = ~d s (3600 plus the seconds since); around calls ~d~%"
             ahead (mock-call-count m))
        (check (<= 3600 ahead 3660) t "around +1h")))
    (out "   after: (now-seconds) - real = ~d s~%" (- (now-seconds) real))
    (check (< (- (now-seconds) real) 60) t "around removed")
    (out "~%c. Replacing an existing method (FIXED-CLOCK's) and putting it back.~%")
    (let* ((original (find-method #'dt:clock-now '() (list (find-class 'dt:fixed-clock))))
           (count (method-count 'dt:clock-now)))
      (with-mocked-methods ((dt:clock-now ((c dt:fixed-clock)) (dt:make-instant 42)))
        (out "   inside:  with-fixed-clock 7 reads ~d; methods ~d~%"
             (check (dt:with-fixed-clock ((dt:make-instant 7)) (now-seconds)) 42 "replaced method")
             (method-count 'dt:clock-now)))
      (let ((back (find-method #'dt:clock-now '() (list (find-class 'dt:fixed-clock)))))
        (out "   after:   with-fixed-clock 7 reads ~d; methods ~d (before: ~d); same method object: ~s~%"
             (check (dt:with-fixed-clock ((dt:make-instant 7)) (now-seconds)) 7 "method back")
             (method-count 'dt:clock-now) count (eq back original))
        (check (eq back original) t "same method object")
        (check (method-count 'dt:clock-now) count "method count")))
    (out "~%d. A generic function that did not exist (RATE-AUDIT) is made, then removed.~%")
    (out "   before: fboundp ~s~%" (fboundp 'rate-audit))
    (with-mocked-methods (((rate-audit :as audit) ((currency string) rate &key (source :cache))
                           (format nil "~a=~a from ~(~a~)" currency rate source)))
      (out "   inside: ~s, ~s~%" (funcall 'rate-audit "EUR" 5421/5000)
           (funcall 'rate-audit "GBP" 7931/10000 :source :http))
      (out "           generic function: ~s, recorded ~s~%"
           (typep (fdefinition 'rate-audit) 'generic-function) (mock-call-args-list audit))
      (check (mock-call-args-list audit) '(("EUR" 5421/5000) ("GBP" 7931/10000 :source :http))
             "&key recorded"))
    (out "   after:  fboundp ~s~%" (check (fboundp 'rate-audit) nil "new gf removed"))
    (out "~%e. A plain function given to WITH-MOCKED-METHODS:~%")
    (handler-case (with-mocked-methods ((fetch-rate ((c string)) 1)) (fetch-rate "EUR"))
      (mock-error (e) (out "   ~s: ~a~%" (type-of e) e)))
    (check (fetch-rate-unchanged-p) t "fetch-rate untouched")))

(defun fetch-rate-unchanged-p ()
  (not (typep (fdefinition 'fetch-rate) 'generic-function)))

;;; 9. Inlined functions ------------------------------------------------------------

(defstruct rate-row currency rate)

(defun demo-inline ()
  (out "TO-CENTS is declaimed inline in app.lisp, so QUOTE-PRICE has its code compiled in.~%~%")
  (clear-cache)
  (let ((captured #'to-cents)
        (warnings '()))
    (handler-bind ((mock-inline-warning
                     (lambda (w)
                       (push w warnings)
                       (out "  MOCK-INLINE-WARNING: ~a~%  reason: ~s~%~%" w (mock-inline-warning-reason w))
                       (muffle-warning w))))
      (with-mocked-functions ((to-cents :returns 0 :as m) (http:get #'fake-get))
        (let ((rows (list (list "(quote-price 1999 \"EUR\")  compiled-in caller"
                                (quote-price 1999 "EUR") 2167)
                          (list "(funcall 'to-cents 1999 2)  through the symbol"
                                (funcall 'to-cents 1999 2) 0)
                          (list "(funcall captured 1999 2)   #'to-cents taken before"
                                (funcall captured 1999 2) 3998)
                          (list "compiled now, plain call (cl-stack#661)"
                                (funcall (compile nil '(lambda () (to-cents 1999 2)))) 3998)
                          (list "compiled now, (declare (notinline to-cents))"
                                (funcall (compile nil '(lambda () (declare (notinline to-cents))
                                                        (to-cents 1999 2))))
                                0))))
          (dolist (r rows)
            (destructuring-bind (label value expected) r
              (out "  ~50a => ~s~%" label value)
              (when expected (check value expected label))))
          (out "  mock calls recorded: ~d~%" (mock-call-count m))
          (check (mock-call-count m) 2 "inline mock calls"))))
    (check (length warnings) 1 "one inline warning"))
  (out "~%  Code compiled while the mock is in place still inlines the original: the inline~%~
          ~2@Texpansion is kept with the declamation. Only a NOTINLINE call sees the mock. The~%~
          ~2@TREADME says code compiled later sees it (cl-stack#661).~%")
  (out "~%  A DEFSTRUCT accessor (SBCL source transform):~%")
  (handler-bind ((mock-inline-warning
                   (lambda (w) (out "    MOCK-INLINE-WARNING: ~a~%" w) (muffle-warning w))))
    (with-mocked-functions ((rate-row-rate :returns 1 :as m))
      (let ((row (make-rate-row :currency "EUR" :rate 5421/5000))
            (name (intern "RATE-ROW-RATE" '#:harness-demos-mocks)))
        (out "    the mock returns 1; the real slot holds 5421/5000.~%")
        (out "    (rate-row-rate row)                     => ~s~%"
             (check (rate-row-rate row) 5421/5000 "accessor compiled call"))
        (out "    (funcall 'rate-row-rate row)            => ~s   (cl-stack#661)~%"
             (check (funcall 'rate-row-rate row) 5421/5000 "accessor funcall quoted"))
        (out "    (funcall name row), NAME a variable     => ~s~%"
             (check (funcall name row) 1 "accessor funcall variable"))
        (out "    (funcall (fdefinition name) row)        => ~s~%"
             (check (funcall (fdefinition name) row) 1 "accessor fdefinition"))
        (out "    mock calls recorded: ~d~%" (mock-call-count m))
        (out "  SBCL compiles (funcall 'accessor x) with a constant symbol as a direct call, and~%~
              ~2@Tthe source transform applies, so it misses the mock (cl-stack#661).~%")))))

;;; 10. Undefined names and names that cannot be mocked -----------------------------

(defun demo-undefined ()
  (clear-cache)
  (out "PAGE-ONCALL is undefined and the binding has no :create t. A handler-bind~%~
        picks the CREATE-FUNCTION restart:~%~%")
  (let ((page-calls nil))
    (handler-bind ((mock-undefined-function
                     (lambda (c)
                       (out "  signalled ~s: ~a~%" (type-of c) c)
                       (out "  mock-error-name ~s; restarts: ~s~%" (mock-error-name c)
                            (mapcar #'restart-name (compute-restarts c)))
                       (out "  invoking CREATE-FUNCTION~%")
                       (invoke-restart 'create-function))))
      (with-mocked-functions ((page-oncall :as page)
                              (http:get (lambda (&rest a) (declare (ignore a))
                                          (error "connection refused"))))
        (let ((result (quote-or-page 1999 "EUR")))
          (setf page-calls (mock-call-args-list page))
          (out "  inside: (quote-or-page 1999 \"EUR\") => ~s; page-oncall got ~s~%" result page-calls))))
    (check page-calls '(("rates down for EUR")) "page call")
    (out "  after: fboundp ~s~%" (check (fboundp 'page-oncall) nil "page-oncall unbound")))
  (out "~%  Unhandled, it is an error of type MOCK-ERROR:~%")
  (handler-case (with-mocked-functions ((page-oncall)) nil)
    (mock-error (e) (out "    handler-case MOCK-ERROR caught ~s~%" (type-of e))))
  (out "~%  MOCK-ERROR for names that cannot be mocked:~%")
  (flet ((try (label thunk)
           (handler-case (progn (funcall thunk) (out "    ~22a no error~%" label)
                                (check :none :mock-error label))
             (mock-error (e) (out "    ~22a ~a~%" label e)))))
    (try "get-universal-time" (lambda () (with-mocked-functions ((get-universal-time :returns 0)) nil)))
    (try "dt:with-fixed-clock" (lambda () (with-mocked-functions ((dt:with-fixed-clock :returns 0)) nil)))
    (try "if" (lambda () (with-mocked-functions ((if :returns 0)) nil))))
  (out "  The clock is why the app reads DT:NOW: GET-UNIVERSAL-TIME is in COMMON-LISP.~%"))

;;; 11. A Rove suite ----------------------------------------------------------------

(defun demo-rove-suite ()
  (out "src/suite.lisp is an ordinary Rove test package. Five tests hold; CACHE-NEVER-~%~
        REFETCHES is wrong on purpose (the clock passes *MAX-AGE*, so GET runs twice).~%~
        ROVE:RUN-SUITE, :style :spec, colors off; its report follows unedited.~%~%")
  (let* ((output (make-string-output-stream))
         (passed (let ((rove:*enable-colors* nil)
                       (*standard-output* output))
                   (rove:run-suite :harness-demos-mocks/suite :style :spec)))
         (text (get-output-stream-string output)))
    (with-input-from-string (in text)
      (loop for line = (read-line in nil) while line
            do (out "  | ~a~%" (string-right-trim " " (tidy line)))))
    (out "~%  ROVE:RUN-SUITE returned ~s (one test fails, as intended).~%" passed)
    (check passed nil "suite fails")
    (check (and (search "MOCK-CALLED-ONCE-WITH-P" text) t) t "failing mock check shown")))

;;; 12. Python unittest.mock ----------------------------------------------------------

(defun run-records-scenario ()
  (with-mocked-functions ((http:get #'failing-get :as get))
    (let ((rates (list (fetch-rate "EUR") (fetch-rate "GBP"))))
      (ignore-errors (fetch-rate "XXX"))
      (let ((count (mock-call-count get))
            (last (show-call (mock-last-call-args get))))
        (mock-reset get)
        (let ((after (mock-call-count get)))
          (fetch-rate "CHF")
          (list "records" :rates rates :count count :last last :count-after-reset after
                          :called-once-after-reset
                          (mock-called-once-with-p get (rate-url "CHF")
                                                   :headers '(("Accept" . "text/plain")))))))))

(defun run-spy-scenario ()
  (clear-cache)
  (let ((*rates-url* (origin-url))
        (before (length (origin-log))))
    (with-mocked-functions ((http:get :wraps t :as spy))
      (let ((cents (quote-price 1999 "GBP"))
            (port (princ-to-string *origin-port*))
            (call (show-call (mock-last-call-args spy))))
        (list "spy" :cents cents :count (mock-call-count spy)
                    :call (let ((p (search port call)))
                            (concatenate 'string (subseq call 0 p) "<port>"
                                         (subseq call (+ p (length port)))))
                    :origin-log (mapcar (lambda (e) (format nil "~a ~a" (first e) (second e)))
                                        (nthcdr before (origin-log))))))))

(defun run-outage-scenario ()
  (clear-cache)
  (let (result pages)
    (with-mocked-functions ((http:get (lambda (&rest a) (declare (ignore a)) (error "connection refused")))
                            (page-oncall :create t :as page))
      (setf result (quote-or-page 1999 "EUR")
            pages (mapcar #'first (mock-call-args-list page))))
    (list "outage" :result result :pages pages :defined-after (fboundp 'page-oncall))))

(defun uv-available-p ()
  (handler-case (zerop (proc:run '("uv" "--version") :output nil :error-output nil :timeout 60))
    (error () nil)))

(defun python-rows ()
  "(values python-version rows) from python/xcheck.py, or NIL."
  (let ((script (namestring (asdf:system-relative-pathname "harness-demos-mocks" "python/xcheck.py"))))
    (multiple-value-bind (code stdout stderr)
        (proc:run (list "uv" "run" "--no-project" "python" "-I" script)
                  :output :string :error-output :string :timeout 300)
      (check code 0 "uv run exit code")
      (if (/= code 0)
          (progn (out "  uv run failed: ~a~%" stderr) nil)
          (let ((form (let ((*read-eval* nil) (*package* (find-package '#:harness-demos-mocks)))
                        (read-from-string stdout))))
            (values (first form) (rest form)))))))

(defun demo-python ()
  (out "python/xcheck.py has the same app (http_get, now, cached_rate, fetch_rates,~%~
        quote_or_page) and runs the same scenarios with unittest.mock.patch.object:~%~
        side_effect for a replacement, wraps= for the spy (against Python's own loopback~%~
        http.server), create=True for page_oncall. Both sides print their records as~%~
        plists; each key is compared.~%~%")
  (if (not (uv-available-p))
      (out "  uv not found: Python side skipped.~%")
      (multiple-value-bind (version rows) (python-rows)
        (when version
          (out "  Python ~a (uv run --no-project python -I, stdlib only)~%~%" version)
          (let ((ours (let ((*standard-output* (make-broadcast-stream)))
                        (list (nth-value 0 (run-cache-scenario))
                              (run-records-scenario)
                              (nth-value 0 (run-threads-scenario))
                              (run-spy-scenario)
                              (run-outage-scenario)
                              (run-nesting-scenario))))
                (same 0) (n 0))
            (out "  scenario  key                      same  value~%")
            (dolist (row ours)
              (let ((theirs (rest (assoc (first row) rows :test #'string=))))
                (loop for (key value) on (rest row) by #'cddr
                      for py = (getf theirs key :missing)
                      for eq = (equal value py)
                      do (incf n) (when eq (incf same))
                         (out "  ~9a ~24s ~:[NO ~;yes~]   ~a~%" (first row) key eq
                              (let ((s (prin1-to-string value)))
                                (if (> (length s) 60) (concatenate 'string (subseq s 0 57) "...") s)))
                         (unless eq (out "            Python: ~s~%" py))
                         (check value py (format nil "~a ~s vs unittest.mock" (first row) key)))))
            (out "~%  ~d of ~d recorded values agree with unittest.mock.~%" same n)
            (check (getf (rest (first ours)) :calls)
                   (getf (rest (assoc "cache" rows :test #'string=)) :calls) "cache calls"))))))

;;; Entry point -----------------------------------------------------------------------

(defun run-demos ()
  "Print the tour. Returns T when every check matched and no section failed."
  (let ((*checks* 0) (*mismatches* 0) (*failed-sections* '())
        (*print-right-margin* 110))
    (format t "~&rove ~a with rove/mock, cl-stack-http ~a, datetime-protocol ~a (~a ~a, ~a)~%"
            (asdf:component-version (asdf:find-system "rove"))
            (asdf:component-version (asdf:find-system "cl-stack-http"))
            (asdf:component-version (asdf:find-system "datetime-protocol"))
            (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (multiple-value-bind (port stop) (start-origin)
      (setf *origin-port* port)
      (unwind-protect
           (progn
             (section "1. Setup: rove 0.13.2 from cl-repo, the app, a real run" (demo-setup))
             (section "2. WITH-MOCKED-FUNCTIONS: replacement, :returns, nothing, :wraps, :create"
               (demo-options))
             (section "3. Call records and the unittest.mock-style checks" (demo-records))
             (section "4. A mocked clock: the rate cache expires after *MAX-AGE*" (demo-clock))
             (section "5. The original comes back on error, THROW, RETURN-FROM, GO" (demo-restore))
             (section "6. Nested mocks" (demo-nesting))
             (section "7. Calls from real threads, each with its thread" (demo-threads))
             (section "8. WITH-MOCKED-METHODS: eql, :around, a replaced method, a new generic function"
               (demo-methods))
             (section "9. MOCK-INLINE-WARNING: compiled-in callers keep the original" (demo-inline))
             (section "10. MOCK-UNDEFINED-FUNCTION, the CREATE-FUNCTION restart, MOCK-ERROR"
               (demo-undefined))
             (section "11. Mocks in a Rove suite: Rove's report" (demo-rove-suite))
             (section "12. The same scenarios in Python unittest.mock" (demo-python)))
        (funcall stop)))
    (banner "Summary")
    (format t "~d results checked against their expected values: ~d mismatched.~%~
               ~:[Every section ran to the end.~;Sections that stopped on an error: ~:*~{~a~^; ~}.~]~%"
            *checks* *mismatches* (reverse *failed-sections*))
    (finish-output)
    (and (zerop *mismatches*) (null *failed-sections*))))
