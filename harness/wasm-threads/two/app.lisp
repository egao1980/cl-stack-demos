;;;; app.lisp -- the Lisp side of the two-image experiment (cl-stack#1499).
;;;;
;;;; One world, loaded by two web workers. As in harness/wasm-worker, a call is
;;;; a request in /req, one run of the toplevel and a response in /resp. Lisp
;;;; cannot call JavaScript and cannot block on the other image, so a call that
;;;; needs the peer ends its run with "ask ID FORM" and keeps a continuation;
;;;; the worker's JavaScript carries FORM to the peer and calls this image again
;;;; with (:resume ID VALUE). That is a future resolved by a later message.

(defpackage #:wasm-two
  (:use #:cl)
  (:export #:serve-one))

(in-package #:wasm-two)

(defvar *name* "?"
  "This image's name, set by the page with (:name NAME).")

(defvar *calls* 0
  "Requests answered since the world was loaded.")

(defvar *pending* (make-hash-table)
  "Ask id -> the function that gets the peer's value.")

(defvar *next-ask* 0)

(defun ask (form then)
  "End this run asking the peer image to evaluate FORM. THEN is called with
its value in a later run of this image, and its value answers the page."
  (let ((id (incf *next-ask*)))
    (setf (gethash id *pending*) then)
    (throw 'response (format nil "ask ~D ~S" id form))))

(defun whoami ()
  (format nil "~A (call ~D)" *name* *calls*))

(defun sum-range (from below)
  (loop for i from from below below sum i))

(defun peer-name ()
  "The cheapest call that crosses to the peer and back."
  (ask '(whoami) (lambda (theirs) (format nil "~A heard from ~A" *name* theirs))))

(defun split-sum (n)
  "Sum the integers below N: the lower half here, the upper half in the peer."
  (let* ((middle (floor n 2))
         (mine (sum-range 0 middle)))
    (ask `(sum-range ,middle ,n) (lambda (theirs) (+ mine theirs)))))

(defun spin (n)
  "CPU-bound work for the timing runs."
  (let ((sum 0))
    (dotimes (i n sum) (setf sum (logand (+ sum (* i i)) #xffffff)))))

(defun spin-in-threads (count n)
  "SPIN in COUNT threads of this image. Needs a VM linked with pthreads; on
the stock VM the first MAKE-THREAD signals."
  (mapcar #'miser-thread:join-thread
          (loop repeat count
                collect (miser-thread:make-thread (lambda () (spin n))))))

;;; The same exchange in blocking style, on fibers. AWAIT-PEER looks like a call
;;; that returns the peer's value. It parks the task's fiber; the run of the
;;; toplevel ends with "ask", and the fiber is resumed in a later run, when
;;; JavaScript brings the value. No thread, no Asyncify.

(defun await-peer (form)
  "In a task: the value of FORM in the peer image."
  (miser-fiber:yield-fiber (list :ask form)))

(defun step-task (fiber &rest values)
  "Resume FIBER with VALUES until it ends or asks the peer."
  (let ((yielded (apply #'miser-fiber:resume-fiber fiber values)))
    (if (and (consp yielded) (eq (first yielded) :ask))
        (ask (second yielded) (lambda (theirs) (step-task fiber theirs)))
        yielded)))

(defun start-task (function)
  (unless (miser-fiber:current-fiber)
    (miser-fiber:make-main-fiber :name "worker"))
  (step-task (miser-fiber:make-fiber function)))

(defun blocking-style-sum (n)
  "SPLIT-SUM and PEER-NAME written as straight-line code: two waits on the peer."
  (start-task
   (lambda ()
     (let* ((middle (floor n 2))
            (theirs (await-peer `(sum-range ,middle ,n)))
            (name (await-peer '(whoami))))
       (list (+ (sum-range 0 middle) theirs) :upper-half-by name)))))

(defun take-pending (id)
  (let ((then (gethash id *pending*)))
    (unless then
      (error "No pending ask ~D." id))
    (remhash id *pending*)
    then))

(defun evaluate (request)
  (destructuring-bind (operation &rest arguments) request
    (ecase operation
      (:name (setf *name* (first arguments)))
      (:call (eval (first arguments)))
      (:resume (funcall (take-pending (first arguments)) (second arguments)))
      (:fail (take-pending (first arguments))
       (error "The peer answered: ~A" (second arguments))))))

(defun respond (text)
  (let ((*package* (find-package '#:wasm-two))
        (*read-eval* nil))
    (catch 'response
      (handler-case (format nil "ok ~S" (evaluate (read-from-string text)))
        (error (condition)
          (format nil "error ~A: ~A" (type-of condition) condition))))))

(defun slurp (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((text (make-string (file-length in))))
      (subseq text 0 (read-sequence text in)))))

(defun serve-one ()
  "Toplevel: answer the request in /req into /resp."
  (incf *calls*)
  (let ((response (respond (slurp "/req"))))
    (with-open-file (out "/resp" :direction :output :if-exists :supersede
                                 :external-format :utf-8)
      (write-string response out))))
