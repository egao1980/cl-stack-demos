;;;; python-backend-cffi from a consumer's side: CPython runs inside this SBCL,
;;;; started by the .asd (asdf-python made the venv and installed numpy).
;;;; Every result is checked; RUN-DEMOS returns NIL when a check fails.

(in-package #:harness-demos-python-interop)

;;; Small helpers

(defvar *checks* 0)
(defvar *mismatches* 0)

(defun heading (title)
  (format t "~&~%== ~a~%" title))

(defun check (label actual expected &key (test #'equalp))
  "Print LABEL => ACTUAL and whether it is EXPECTED."
  (incf *checks*)
  (let ((ok (funcall test actual expected))
        (*print-pretty* nil))
    (unless ok (incf *mismatches*))
    (format t "~&  ~a => ~s~:[   !! expected ~s~;~]~%" label actual ok expected)
    actual))

(defun note (control &rest args)
  (format t "~&  ~?~%" control args))

(defun ms-since (start)
  (/ (- (get-internal-real-time) start) (/ internal-time-units-per-second 1000.0)))

(defmacro timed (form)
  "→ the value of FORM and the milliseconds it took."
  (let ((start (gensym)))
    `(let* ((,start (get-internal-real-time))
            (value ,form))
       (values value (ms-since ,start)))))

(defun address (buffer)
  (cffi:pointer-address (sb:buffer-pointer buffer)))

;;; Python code the demo calls

(defparameter *python-setup* "
import asyncio, fractions, json
import numpy as np
import lisp

def try_key(f):
    try:
        f(1)
    except lisp.LispError as e:
        return f'{type(e).__name__}: {e}'

def fill_steps(a):
    a[:] = np.arange(len(a)) * 1.5
    return a.ctypes.data

async def slow_add(a, b):
    await asyncio.sleep(0.1)
    return a + b

async def twice(f, x):
    return 2 * await f(x)

seen = []
async def wait_long():
    try:
        await asyncio.sleep(60)
    except asyncio.CancelledError:
        seen.append('CancelledError')
        raise

def to_json(data, encoder):
    return json.dumps(data, cls=encoder, sort_keys=True)

def use_account():
    from lisp.types import Account
    a = Account(owner='ann')
    a.deposit(10)
    a.balance += 5
    return a

def describe_account(a):
    return f'{type(a).__name__} {a.owner} {a.balance} {isinstance(a, lisp.Object)}'

def triple_sum(mv):
    a = np.asarray(mv)
    a *= 3
    return float(a.sum())

def view_address(mv):
    return np.asarray(mv).ctypes.data

kept = []
def keep(mv):
    kept.append(mv)

def use_kept():
    try:
        kept[0][0]
    except ValueError as e:
        return 'ValueError'

def burn(n):
    s = 0
    for i in range(n):
        s += i * i
    return s
")

;;; 1. Calling Python

;; Names listed in :FUNCTIONS exist when this file is read, so they can be
;; called from compiled code.
(py:define-python-module "statistics" :package "PY-STATS" :functions ("mean" "median"))

(defun calling-python ()
  (heading "1. Calling Python")
  (check "(py-call \"math.sqrt\" 2)" (py:py-call "math.sqrt" 2) (sqrt 2d0))
  (check "(py-call \"sorted\" '(3 1 2) :reverse t)" (py:py-call "sorted" '(3 1 2) :reverse t) '(3 2 1))
  (check "(py-call \"str.title\" \"common lisp\")" (py:py-call "str.title" "common lisp") "Common Lisp")
  (check "(py-stats:mean '(1 2 3 4))" (py-stats:mean '(1 2 3 4)) 2.5d0)
  (check "(py-stats:median '(5 1 3))" (py-stats:median '(5 1 3)) 3))

;;; 2. Python calling Lisp

(define-condition bad-item (error)
  ((item :initarg :item :reader bad-item-item))
  (:report (lambda (c s) (format s "no rule for ~s" (bad-item-item c)))))

(defun python-calling-lisp ()
  (heading "2. Python calling Lisp")
  (check "list(map(<lambda x: x*x>, [1, 2, 3]))"
         (py:py-call "list" (py:py-call "map" (lambda (x) (* x x)) '(1 2 3)))
         '(1 4 9))
  (check "sorted(words, key=<#'length>)"
         (py:py-call "sorted" '("banana" "fig" "apple") :key #'length)
         '("fig" "apple" "banana"))
  (check "Python sees a Lisp error as"
         (py:py-call "try_key" (lambda (x) (error 'bad-item :item x)))
         "LispError: no rule for 1")
  (let* ((signalled nil)
         (caught (handler-case
                     (py:py-call "sorted" '(3 1 2)
                                 :key (lambda (x)
                                        (when (= x 1)
                                          (error (setf signalled (make-condition 'bad-item :item x))))
                                        x))
                   (bad-item (c) c))))
    (check "error in a sorted() key, caught in Lisp" (princ-to-string caught) "no rule for 1")
    (check "the same condition object (eq)" (eq caught signalled) t)))

;;; 3. numpy with no copy

(defun shared-arrays ()
  (heading "3. numpy arrays shared with Lisp, no copy")
  ;; Lisp memory shown to numpy.
  (let* ((b (sb:make-buffer 8 :element-type :f64 :kind :static))
         (a (py:py-call "numpy.asarray" (py:py-memoryview b)))
         (numpy-address (py:py-call "fill_steps" a)))
    (check "numpy array over a Lisp buffer, elements" (py:py-length a) 8)
    (check "numpy wrote a[:] = arange(8) * 1.5, Lisp reads"
           (loop for i below 8 collect (sb:buffer-ref b i))
           '(0d0 1.5d0 3d0 4.5d0 6d0 7.5d0 9d0 10.5d0))
    (check "same address (numpy a.ctypes.data = Lisp pointer)" (= numpy-address (address b)) t)
    (sb:release b))
  ;; numpy memory seen from Lisp.
  (py:py-exec "big = np.zeros(10_000_000)")
  (multiple-value-bind (b view-ms) (timed (py:py-buffer "big" :writable t))
    (let ((n (sb:buffer-length b)))
      (check "Lisp view of a 10,000,000-double numpy array, elements" n 10000000)
      (setf (sb:buffer-ref b 0) 7d0
            (sb:buffer-ref b (1- n)) 9d0)
      (check "Lisp wrote big[0] and big[-1], numpy reads (first, last, sum)"
             (py:py-eval "(float(big[0]), float(big[-1]), float(big.sum()))")
             #(7d0 9d0 16d0))
      (check "same address (numpy big.ctypes.data = Lisp pointer)"
             (= (py:py-eval "big.ctypes.data") (address b)) t)
      (sb:release b)
      (multiple-value-bind (list list-ms) (timed (py:py-method "big" "tolist"))
        (check "the same array converted to a Lisp list, elements" (length list) 10000000)
        (note "time: Lisp view ~,3f ms, big.tolist() into a Lisp list ~d ms"
              view-ms (round list-ms))))))

;;; 4. asyncio

(defun async-demos ()
  (heading "4. asyncio")
  (check "(py-await (slow_add 1 2))" (pa:py-await (py:py-call "slow_add" 1 2) :timeout 5) 3)
  ;; A thousand asyncio.sleep(0.5) as stack promises, gathered on a libuv loop.
  (multiple-value-bind (results ms)
      (timed (evp:run-promise
              (lambda ()
                (apply #'evp:gather
                       (loop for i below 1000
                             collect (pa:py-promise (py:py-call "asyncio.sleep" 0.5d0 :result i)
                                                    :loop ev:*event-loop*))))
              :backend (make-instance 'event-backend-libuv:libuv-backend)
              :timeout 30))
    (check "gather of 1000 x asyncio.sleep(0.5), results in order"
           (equal results (loop for i below 1000 collect i)) t)
    (check "wall time under 2 s" (< ms 2000) t)
    (note "wall time: ~d ms" (round ms)))
  (check "Python twice(f, 21) awaiting a Lisp async function"
         (pa:py-await (py:py-call "twice" (pa:py-async-function (lambda (x) (sleep 0.1) x)) 21)
                      :timeout 5)
         42)
  (let ((p (pa:py-promise (py:py-call "wait_long"))))
    (sleep 0.1)
    (evp:cancel-promise p)
    (check "cancel-promise: the promise is rejected with"
           (handler-case (progn (evp:wait-promise p :timeout 5) :not-cancelled)
             (ev:event-canceled (c) (type-of c)))
           'ev:event-canceled)
    (check "the coroutine saw"
           (loop repeat 50
                 for seen = (py:py-eval "seen")
                 until seen do (sleep 0.05)
                 finally (return seen))
           '("CancelledError"))))

;;; 5. A Python class written in Lisp

(py:define-python-class fraction-encoder ("json.JSONEncoder")
  (:doc "A JSON encoder that writes fractions as \"n/d\" strings.")
  (default (self o)
    (if (py:py-isinstance o (py:py-attr "fractions" "Fraction" :raw t))
        (py:py-str o)
        (py:py-method (py:py-super 'fraction-encoder self) "default" o))))

(defun python-class ()
  (heading "5. A Python class subclassed in Lisp")
  (let ((encoder (py:find-python-class 'fraction-encoder))
        (data (make-hash-table :test 'equal)))
    (setf (gethash "third" data) 1/3
          (gethash "count" data) 3)
    (check "issubclass(FractionEncoder, json.JSONEncoder)"
           (py:py-call "issubclass" encoder (py:py-attr "json" "JSONEncoder" :raw t)) t)
    (check "json.dumps({\"third\": 1/3, \"count\": 3}, cls=FractionEncoder)"
           (py:py-call "to_json" data encoder)
           "{\"count\": 3, \"third\": \"1/3\"}")
    (check "an object it can't encode goes to the base class"
           (handler-case (py:py-call "to_json" (py:py-eval "object()" :raw t) encoder)
             (py:python-error (e) (py:python-error-type-name e)))
           "TypeError")))

;;; 6. A CLOS class as a Python type

(defclass account ()
  ((owner :initarg :owner :accessor account-owner)
   (balance :initarg :balance :initform 0 :accessor account-balance)))

(defgeneric deposit (account amount)
  (:method ((a account) amount) (incf (account-balance a) amount)))

;; Python sees ACCOUNT as lisp.types.Account: slots are attributes, DEPOSIT a method.
(py:py-export-class 'account :methods '(deposit))

(defun clos-type ()
  (heading "6. A CLOS class as a Python type")
  (let ((a (py:py-call "use_account")))
    (note "Python: a = Account(owner='ann'); a.deposit(10); a.balance += 5; return a")
    (check "back in Lisp, the object's class" (class-name (class-of a)) 'account)
    (check "(account-owner a), (account-balance a)" (list (account-owner a) (account-balance a)) '("ann" 15)))
  (check "a Lisp-made account seen by Python (type, owner, balance, isinstance lisp.Object)"
         (py:py-call "describe_account" (make-instance 'account :owner "bob" :balance 3))
         "Account bob 3 True"))

;;; 7. A Lisp vector lent to numpy

(defun lisp-address (buffer)
  (sb:with-buffer-pointer (p buffer) (cffi:pointer-address p)))

(defun pinned-view (&key (n 1000000))
  (heading "7. A Lisp vector lent to numpy (with-python-view)")
  (let ((v (sb:make-buffer n :element-type :f64 :initial-element 1d0)))
    (check "buffer kind (an ordinary Lisp vector the GC may move)" (sb:buffer-kind v) :lisp)
    (multiple-value-bind (sum ms)
        (timed (py:with-python-view (mv v)
                 (let ((before (lisp-address v)))
                   (check "same address (numpy ctypes.data = the Lisp vector)"
                          (= (py:py-call "view_address" mv) before) t)
                   (sb-ext:gc :full t)
                   (check "after a full GC inside the scope, still the same address"
                          (and (= (lisp-address v) before) (= (py:py-call "view_address" mv) before)) t))
                 (py:py-call "keep" mv)
                 (py:py-call "triple_sum" mv)))
      (check (format nil "numpy a *= 3 over ~:d doubles, a.sum()" n) sum (* 3d0 n))
      (note "time for the whole scope, full GC included: ~d ms" (round ms)))
    (check "Lisp reads numpy's writes (first, last)" (list (sb:buffer-ref v 0) (sb:buffer-ref v (1- n))) '(3d0 3d0))
    (check "a memoryview Python kept past the scope raises" (py:py-call "use_kept") "ValueError")
    (check "vectors still pinned after the scope" (py:python-view-pins) 0)))

;;; 8. Lisp threads calling Python

(defun parallel-calls (&key (threads 4) (n 3000000))
  (heading (format nil "8. ~d Lisp threads calling Python burn(~:d)" threads n))
  (let ((expected (py:py-call "burn" n)))
    (multiple-value-bind (one-by-one serial-ms)
        (timed (loop repeat threads collect (py:py-call "burn" n)))
      (multiple-value-bind (together parallel-ms)
          (timed (mapcar #'bt2:join-thread
                         (loop repeat threads
                               collect (bt2:make-thread (lambda () (py:py-call "burn" n))))))
        (check "one thread, results" (every (lambda (r) (= r expected)) one-by-one) t)
        (check "parallel threads, results" (every (lambda (r) (= r expected)) together) t)
        (note "one thread: ~d ms, ~d threads: ~d ms (speed-up ~,2fx)"
              (round serial-ms) threads (round parallel-ms) (/ serial-ms parallel-ms))))))

;;; Run

(defun run-demos ()
  (setf *checks* 0 *mismatches* 0)
  (format t "python-backend-cffi ~a, asdf-python ~a (SBCL ~a, ~a ~a)~%"
          (asdf:component-version (asdf:find-system "python-backend-cffi"))
          (asdf:component-version (asdf:find-system "asdf-python"))
          (lisp-implementation-version) (software-type) (machine-type))
  (format t "loaded from ~a~%" (asdf:system-source-directory "python-backend-cffi"))
  (py:py-exec *python-setup*)
  (dolist (section '(calling-python python-calling-lisp shared-arrays
                     async-demos python-class clos-type pinned-view parallel-calls))
    (handler-case (funcall section)
      (error (c)
        (incf *mismatches*)
        (format t "~&  !! ~a stopped: ~a (~s)~%" section c (type-of c))))
    (finish-output))
  (format t "~&~%Python ~a, runtime ~a, free-threaded: ~:[no~;yes~]~%"
          (py:python-version) (class-name (class-of (py:current-runtime))) (py:free-threaded-p))
  (format t "~d checks, ~d mismatches~%" *checks* *mismatches*)
  (zerop *mismatches*))
