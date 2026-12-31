;;;; fibers.lisp -- Miser's fibers on the stock, single-threaded WebAssembly VM
;;;; (cl-stack#1499). Run under Node: no pthreads, no Asyncify, no JSPI.

(in-package #:cl-user)

(push #p"/build/miser/build/modules/" miser-ext:*module-directories*)
(require "miser-fiber")

(defun milliseconds (thunk)
  (let ((start (get-internal-real-time)))
    (funcall thunk)
    (/ (* 1000.0 (- (get-internal-real-time) start)) internal-time-units-per-second)))

(format t "features: ~S~%" (intersection '(:wasm32 :emscripten :miser-jit) *features*))

(miser-fiber:with-fiber-thread ()
  ;; 1. A generator: the fiber yields values to whoever resumed it.
  (let* ((squares (miser-fiber:make-fiber
                   (lambda ()
                     (dotimes (i 3) (miser-fiber:yield-fiber (* i i)))
                     :done)))
         (seen (loop repeat 4 collect (miser-fiber:resume-fiber squares))))
    (format t "generator: ~S, then ~S~%" seen (miser-fiber:fiber-state squares)))

  ;; 2. Blocking style over an asynchronous source. FETCH-TEXT looks like a
  ;; blocking call; it parks its fiber, and the loop below (the stand-in for
  ;; the worker's event loop) resumes it when the "response" is there.
  (let ((waiting '())
        (log '()))
    (flet ((fetch-text (url)
             (miser-fiber:yield-fiber (list :fetch url))))
      (let ((tasks (loop for name in '("a" "b" "c")
                         collect (let ((name name))
                                   (miser-fiber:make-fiber
                                    (lambda ()
                                      (let* ((first (fetch-text (format nil "/~A/1" name)))
                                             (second (fetch-text (format nil "/~A/2" name))))
                                        (push (list name first second) log))
                                      :finished))))))
        (dolist (task tasks)
          (push (cons task (miser-fiber:resume-fiber task)) waiting))
        (loop while waiting
              do (destructuring-bind (task . request) (car (last waiting))
                   (setf waiting (butlast waiting))
                   (let ((next (miser-fiber:resume-fiber
                                task (format nil "body of ~A" (second request)))))
                     (unless (eq next :finished)
                       (push (cons task next) waiting)))))
        (format t "three tasks, two blocking-style calls each, interleaved on one thread:~%~{  ~S~%~}"
                (reverse log)))))

  ;; 3. The failure path: a dead fiber cannot be resumed.
  (let ((once (miser-fiber:make-fiber (lambda () 1))))
    (miser-fiber:resume-fiber once)
    (format t "resume a dead fiber: ~A~%"
            (handler-case (miser-fiber:resume-fiber once)
              (miser-fiber:fiber-error (condition)
                (format nil "~A: ~A" (type-of condition)
                        (substitute #\Space #\Newline (princ-to-string condition)))))))

  ;; 4. An error inside a fiber, handled inside it.
  (let ((careful (miser-fiber:make-fiber
                  (lambda ()
                    (handler-case (car 1)
                      (type-error (condition) (list :handled (type-of condition))))))))
    (format t "error handled inside a fiber: ~S~%" (miser-fiber:resume-fiber careful)))

  ;; 5. Cost: switches, and fibers kept parked.
  (let* ((rounds 100000)
         (echo (miser-fiber:make-fiber
                (lambda () (loop (miser-fiber:yield-fiber)))))
         (ms (milliseconds (lambda () (dotimes (i rounds) (miser-fiber:resume-fiber echo))))))
    (format t "~D resume/yield round trips: ~,1F ms, ~,2F microseconds each~%"
            rounds ms (/ (* 1000 ms) rounds)))
  (let* ((count 1000)
         (parked '())
         (ms (milliseconds
              (lambda ()
                (dotimes (i count)
                  (let ((fiber (miser-fiber:make-fiber (lambda () (miser-fiber:yield-fiber :parked) :over))))
                    (miser-fiber:resume-fiber fiber)
                    (push fiber parked)))))))
    (format t "~D fibers made and parked: ~,1F ms; all alive: ~S~%"
            count ms (every #'miser-fiber:fiber-alive-p parked))
    (format t "all finish when resumed: ~S~%"
            (every (lambda (fiber) (eq (miser-fiber:resume-fiber fiber) :over)) parked))))
