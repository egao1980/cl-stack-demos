;;;; app.lisp -- an application of threads, futures and promises on the WebAssembly VM
;;;; that cannot make a thread. JavaScript calls HANDLE with each message and each
;;;; timer; everything else runs in threads, which are fibers there.
;;;; Loaded by world.lisp on the native VM and saved as a world.

(defpackage #:fiber-demo
  (:use #:cl)
  (:local-nicknames (#:conc #:stack-concurrency)
                    (#:ex #:cl-stack-executors)
                    (#:promises #:event-protocol/promises))
  (:export #:handle #:features))

(in-package #:fiber-demo)

(defvar *started* 0 "Internal real time at the start of the scene.")

(defun say (control &rest arguments)
  (format t "  ~4D ms  ~?~%"
          (round (* 1000 (- (get-internal-real-time) *started*)) internal-time-units-per-second)
          control arguments))

;;; Questions to JavaScript. A thread asks and waits on a promise; the answer is a
;;; later message.

(defvar *questions* '() "(ID . TEXT) not yet handed to JavaScript, newest first.")
(defvar *resolvers* (make-hash-table) "ID → the function that resolves the promise.")
(defvar *last-id* 0)

(defun ask (text)
  "Ask JavaScript TEXT and wait for the answer, a string."
  (multiple-value-bind (promise resolve) (promises:make-promise)
    (let ((id (incf *last-id*)))
      (setf (gethash id *resolvers*) resolve)
      (push (cons id text) *questions*))
    (promises:wait-promise promise)))

(defun answer (id text)
  (let ((resolve (gethash id *resolvers*)))
    (remhash id *resolvers*)
    (funcall resolve text)))

;;; The scenes

(defun sleepers ()
  "Three futures on a pool of three workers: the sleeps overlap."
  (let* ((pool (ex:make-thread-pool :workers 3))
         (futures (loop for seconds in '(0.3 0.1 0.2)
                        collect (let ((seconds seconds))
                                  (ex:executor-submit pool
                                                      (lambda ()
                                                        (conc:thread-sleep seconds)
                                                        (say "a worker slept ~A s" seconds)
                                                        seconds))))))
    (say "the values, in the order of the calls: ~S" (mapcar #'ex:future-value futures))
    (ex:executor-shutdown pool)))

(defun questions ()
  "A thread waits for an answer that JavaScript gives later, twice."
  (say "the thread asks")
  (let ((name (ask "name")))
    (say "JavaScript answered ~S; it asks again" name)
    (say "and the second answer is ~S" (ask (format nil "the length of ~A" name)))))

(defun crunch ()
  "Half a second of computing, in slices: JavaScript gets its turns."
  (let ((end (+ (get-internal-real-time) (floor internal-time-units-per-second 2)))
        (slices 0))
    (loop while (< (get-internal-real-time) end)
          do (loop for i below 20000 sum (* i i))
             (incf slices)
             (conc:thread-yield))
    (say "computed, in more than one slice: ~A" (> slices 1))))

(defun crossed-locks ()
  "Two threads that wait for each other's lock."
  (flet ((take (first second)
           (conc:make-thread (lambda ()
                               (conc:with-lock (first)
                                 (conc:thread-yield)
                                 (conc:with-lock (second) :never))))))
    (let ((a (conc:make-lock :name "a"))
          (b (conc:make-lock :name "b")))
      (take a b)
      (take b a)
      (say "two threads take two locks in opposite order"))))

(defun host-waits ()
  "Not in a thread: a wait that nothing can end, and what a handler can do."
  (let ((gate (conc:make-semaphore :name "gate")))
    (handler-case (conc:wait-on-semaphore gate)
      (conc:unwakeable-wait (condition) (say "~A" condition)))
    (handler-bind ((conc:unwakeable-wait
                     (lambda (condition)
                       (say "again, and the handler signals it, then invokes RETRY")
                       (conc:signal-semaphore (conc:unwakeable-wait-object condition))
                       (invoke-restart 'conc:retry))))
      (say "the wait returned ~S" (conc:wait-on-semaphore gate)))
    (handler-case (conc:select-concurrency-kernel :threads)
      (conc:kernel-not-available (condition) (say "~A" condition)))))

;;; The one function that JavaScript calls

(defun start (scene)
  (setf *started* (get-internal-real-time))
  (if (string= scene "host-waits")
      (host-waits)
      (let ((function (cdr (assoc scene '(("sleepers" . sleepers)
                                          ("questions" . questions)
                                          ("crunch" . crunch)
                                          ("crossed-locks" . crossed-locks))
                                  :test #'string=))))
        (conc:make-thread (lambda ()
                            (handler-bind ((error (lambda (e) (say "FAILED: ~A" e))))
                              (funcall function)))
                          :name scene))))

(defun receive (text)
  (let ((space (position #\Space text)))
    (cond ((string= text ""))           ; only a turn
          ((string= (subseq text 0 space) "start") (start (subseq text (1+ space))))
          (t (answer (parse-integer text :end space) (subseq text (1+ space)))))))

(defun handle (text)
  "TEXT is \"start SCENE\", \"ID ANSWER\" or empty. Returns a line with the status and
the seconds, then a line \"ID QUESTION\" for each question."
  (receive text)
  (multiple-value-bind (status seconds) (conc:run-scheduler :time-limit 0.01)
    (let ((questions (nreverse (shiftf *questions* '()))))
      (format nil "~(~A~) ~,4F~:{~%~D ~A~}" status (or seconds 0)
              (loop for (id . text) in questions collect (list id text))))))

(defun features (text)
  (declare (ignore text))
  (format nil "~(~S~)" (conc:concurrency-features)))
