;;;; work.lisp -- what the page of the built VM with threads calls (cl-stack#1499):
;;;; CPU-bound and allocating work in one thread or several, the limit on threads, and
;;;; mixed work that goes on between the calls.

(defpackage #:work
  (:use #:cl)
  (:export #:run-file #:spin #:allocate #:spin-in-threads #:allocate-in-threads #:limit #:in-turn
           #:problems #:host-in-thread #:start #:status #:stop))

(in-package #:work)

(defun %spin (n)
  "Arithmetic on fixnums of the 32-bit VM, which allocates nothing."
  (let ((x 1))
    (dotimes (i n x)
      (setq x (logand (+ (* x 31) (logand i 1023)) #xfffff)))))

(defun %allocate (n)
  "Make N lists of 100 conses, and keep one in a hundred of them for a while."
  (let ((kept (make-array 1000 :initial-element nil)))
    (dotimes (i n (count-if #'consp kept))
      (let ((list (make-list 100 :initial-element i)))
        (when (zerop (mod i 100))
          (setf (svref kept (mod (floor i 100) 1000)) list))))))

(defun in-threads (count function)
  "The values of FUNCTION on 0 to COUNT - 1, each in a thread of its own."
  (mapcar #'miser-thread:join-thread
          (loop for i below count
                collect (miser-thread:make-thread function :arguments (list i)))))

(defun numbers (text)
  (with-input-from-string (in text)
    (loop for n = (read in nil) while n collect n)))

(defun share (text function)
  "TEXT is a number of threads and the size of the work that they share."
  (destructuring-bind (threads size) (numbers text)
    (format nil "~D" (length (in-threads threads (lambda (i)
                                                   (declare (ignore i))
                                                   (funcall function (floor size threads))))))))

(defun run-file (path)
  "Load the source file PATH of the VM's file system."
  (load path)
  "")

(defun spin (text) (princ-to-string (%spin (parse-integer text))))
(defun allocate (text) (princ-to-string (%allocate (parse-integer text))))
(defun spin-in-threads (text) (share text #'%spin))
(defun allocate-in-threads (text) (share text #'%allocate))

(defun limit (text)
  "Make threads that all wait, up to the number TEXT, and say how many there were and
what the next one signalled."
  (let ((go (miser-thread:make-semaphore))
        (threads '())
        (problem "none"))
    (handler-case
        (dotimes (i (parse-integer text))
          (push (miser-thread:make-thread
                 (lambda () (miser-thread:wait-on-semaphore go)))
                threads))
      (error (e) (setq problem (format nil "~A: ~A" (type-of e) e))))
    (miser-thread:signal-semaphore go (max 1 (length threads)))
    (mapc #'miser-thread:join-thread threads)
    (format nil "~D, then ~A" (length threads) problem)))

(defun in-turn (text)
  "Make and join as many threads as TEXT says, one after the other in one call."
  (princ-to-string (loop for i below (parse-integer text)
                         sum (first (in-threads 1 (lambda (i) (1+ i)))))))

(defun problems (text)
  "Signal an error in a thread that nothing handles."
  (declare (ignore text))
  (handler-case (first (in-threads 1 (lambda (i) (error "thread ~D fails" i))))
    (error (e) (princ-to-string (type-of e)))))

(defun host-in-thread (text)
  "Call the host function TEXT in a thread."
  (first (in-threads 1 (lambda (i)
                         (declare (ignore i))
                         (miser-sys:host-call text "from a thread")))))

;;; The long run.

(defvar *stop* nil)
(defvar *workers* '())
(defvar *rounds* nil "How many rounds each worker has done.")
(defvar *lock* (miser-thread:make-mutex))
(defvar *table* (make-hash-table :test #'equal) "What the workers share, under *LOCK*.")
(defvar *errors* '())

(defun round-of (worker n)
  "A round of mixed work; the check that it came out right is an error if not."
  (%spin 20000)
  (%allocate 300)
  (let* ((octets (make-array (* 64 1024) :element-type '(unsigned-byte 8)
                                         :initial-element (mod n 256)))
         (key (format nil "~D ~D" worker (mod n 500))))
    (miser-thread:with-mutex (*lock*)
      (setf (gethash key *table*) (list n octets)))
    (assert (= (mod n 256) (aref octets (mod n (length octets)))))
    (miser-thread:with-mutex (*lock*)
      (assert (= n (first (gethash key *table*)))))
    (when (zerop (mod n 20))
      (assert (string= key (miser-sys:host-call "same" key))))
    ;; A thread within a thread now and then.
    (when (zerop (mod n 100))
      (assert (equal '(0) (in-threads 1 #'identity))))))

(defun start (text)
  "Start as many workers as TEXT says, which go on until STOP."
  (let ((count (parse-integer text)))
    (setq *stop* nil
          *rounds* (make-array count :initial-element 0)
          *workers* (loop for i below count
                          collect (miser-thread:make-thread
                                   (lambda (i)
                                     (handler-case
                                         (loop until *stop*
                                               for n from 0
                                               do (round-of i n)
                                                  (incf (svref *rounds* i)))
                                       (error (e)
                                         (miser-thread:with-mutex (*lock*)
                                           (push (princ-to-string e) *errors*)))))
                                   :arguments (list i)))))
  (status ""))

(defun status (text)
  "The rounds of each worker, and the errors."
  (declare (ignore text))
  (format nil "~{~D~^ ~}, ~D error~:P~@[: ~A~]" (coerce *rounds* 'list) (length *errors*)
          (first *errors*)))

(defun stop (text)
  (setq *stop* t)
  (mapc #'miser-thread:join-thread *workers*)
  (status text))
