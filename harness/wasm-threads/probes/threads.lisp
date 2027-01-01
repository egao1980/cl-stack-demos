;;;; threads.lisp -- Miser's native threads on a WebAssembly VM (cl-stack#1499). Run
;;;; under Node, on the VM without threads, where the first probe answers with the
;;;; condition and the rest are skipped, and on the one of `make wasm-worker-threads`.

(in-package #:cl-user)

(push #p"/build/miser/build/modules/" miser-ext:*module-directories*)
(require "miser-thread")

(defmacro probe (form)
  `(progn
     (format t "~&~S~%  => ~A~%" ',form
             (handler-case (format nil "~S" (multiple-value-list ,form))
               (error (condition)
                 (format nil "~A: ~A" (type-of condition)
                         (substitute #\Space #\Newline (princ-to-string condition))))))
     (finish-output)))

(defun milliseconds (thunk)
  (let ((start (get-internal-real-time)))
    (funcall thunk)
    (round (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second)))

(defun in-threads (count function)
  "Run FUNCTION in COUNT threads; the list of their values."
  (mapcar #'miser-thread:join-thread
          (loop for i below count
                collect (let ((i i))
                          (miser-thread:make-thread (lambda () (funcall function i)))))))

(defun spin (n)
  (let ((sum 0))
    (dotimes (i n sum) (setf sum (logand (+ sum (* i i)) #xffffff)))))

(defvar *threads-work*
  (handler-case (miser-thread:join-thread (miser-thread:make-thread (lambda () (+ 1 2))))
    (error (condition)
      (format t "make-thread: ~A: ~A~%" (type-of condition)
              (substitute #\Space #\Newline (princ-to-string condition)))
      nil)))

(when *threads-work*
  (format t "make-thread and join-thread: ~S~%" *threads-work*)
  (probe (length (miser-thread:list-all-threads)))
  (probe (in-threads 4 (lambda (i) (* i i))))
  ;; Shared state: atomics, then a mutex.
  (probe (let ((cell (list 0)))
           (in-threads 4 (lambda (i) (declare (ignore i))
                           (dotimes (k 20000) (miser-thread:atomic-incf (car cell)))))
           (car cell)))
  (probe (let ((mutex (miser-thread:make-mutex)) (count 0))
           (in-threads 4 (lambda (i) (declare (ignore i))
                           (dotimes (k 20000)
                             (miser-thread:with-mutex (mutex) (incf count)))))
           count))
  ;; Blocking waits between threads.
  (probe (let ((ping (miser-thread:make-semaphore)) (pong (miser-thread:make-semaphore)) (rounds 2000))
           (let* ((echo (miser-thread:make-thread
                         (lambda ()
                           (dotimes (k rounds)
                             (miser-thread:wait-on-semaphore ping)
                             (miser-thread:signal-semaphore pong)))))
                  (ms (milliseconds (lambda ()
                                      (dotimes (k rounds)
                                        (miser-thread:signal-semaphore ping)
                                        (miser-thread:wait-on-semaphore pong))))))
             (miser-thread:join-thread echo)
             (list :semaphore-round-trips rounds :ms ms))))
  ;; Allocation in every thread: the collector has to stop them all.
  (probe (in-threads 4 (lambda (i)
                         (let ((kept '()))
                           (dotimes (k 200)
                             (setf kept (loop for j below 1000 collect (+ i j k))))
                           (length kept)))))
  ;; Is it parallel? The same work in one thread and split over four.
  (probe (let* ((n 2000000)
                (one (progn (spin n) ; once to warm up
                       (milliseconds (lambda () (dotimes (k 4) (spin n))))))
                (four (milliseconds (lambda () (in-threads 4 (lambda (i) (declare (ignore i)) (spin n)))))))
           (list :one-thread-ms one :four-threads-ms four)))
  ;; The failure path: an error in a thread reaches the joiner.
  (probe (miser-thread:join-thread
          (miser-thread:make-thread
           (lambda ()
             (handler-case (car 1)
               (type-error (condition) (list :failed-in-thread (type-of condition)))))))))
