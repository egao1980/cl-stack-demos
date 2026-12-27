;;;; A program that follows a chain of links: the address of the next page is in
;;;; the page before it, so page N+1 can only be asked for once page N has been
;;;; handled. Each page is a TASK on another thread, and whatever a finished task
;;;; waits before the loop notices it is paid once per page.

(in-package #:harness-demos-tui-wake)

(defparameter *pages* 100)

(defclass switchable-backend (tty:tty-backend)
  ((wakes :initform t :accessor wakes-p))
  (:documentation "A TTY-BACKEND that can be told to ignore wakes, which is how
tui-backend-tty worked before 0.2.0."))

(defmethod tui:backend-wake :around ((backend switchable-backend))
  (when (wakes-p backend) (call-next-method)))

(defclass crawl ()
  ((pages :initform 0 :accessor crawl-pages)
   (start :initform nil :accessor crawl-start)
   (seconds :initform 0 :accessor crawl-seconds)))

(defclass crawler ()
  ((backend :initarg :backend :initform nil :reader crawler-backend)
   (polling :initform (make-instance 'crawl) :reader crawler-polling)
   (waking :initform (make-instance 'crawl) :reader crawler-waking)
   (status :initform "" :accessor crawler-status)
   (warnings :initform 0 :accessor crawler-warnings)))

(defun fetch (page which)
  "Read PAGE on another thread; the result comes back as a message."
  (tui:task (lambda () (list :page which (1+ page)))))

(defun start-crawl (crawler which)
  (let ((crawl (funcall which crawler)))
    (when (crawler-backend crawler)
      (setf (wakes-p (crawler-backend crawler)) (eq which 'crawler-waking)))
    (setf (crawl-pages crawl) 0
          (crawl-start crawl) (get-internal-real-time))
    (fetch 0 which)))

(defun library-warning ()
  "What a native library does when it is unhappy: a child process writes to the
standard error it inherited."
  (process:run (if (process:windows-p)
                   '("cmd.exe" "/c" "echo libthumb: warning: deprecated profile 1>&2")
                   '("sh" "-c" "echo 'libthumb: warning: deprecated profile' >&2"))
               :error-output :inherit))

(defmethod tui:tui-init ((crawler crawler)) crawler)

(defmethod tui:tui-update ((program crawler) (crawler crawler) message)
  (typecase message
    (tui:key-message
     (case (tui:key-message-key message)
       (:p (values crawler (start-crawl crawler 'crawler-polling)))
       (:w (values crawler (start-crawl crawler 'crawler-waking)))
       (:e (values crawler (tui:task (lambda () (library-warning) '(:warned)))))
       (:q (values crawler :quit))
       (t crawler)))
    ((cons (eql :page))
     (destructuring-bind (which page) (rest message)
       (let ((crawl (funcall which crawler)))
         (setf (crawl-pages crawl) page
               (crawl-seconds crawl) (/ (- (get-internal-real-time) (crawl-start crawl))
                                        internal-time-units-per-second))
         (if (< page *pages*)
             (values crawler (fetch page which))
             crawler))))
    ((cons (eql :warned))
     (incf (crawler-warnings crawler))
     crawler)
    (t crawler)))

(defun draw-crawl (canvas row label crawl)
  (let ((done (floor (* 20 (crawl-pages crawl)) *pages*)))
    (tui:draw-text canvas 2 row
                   (format nil "~8A [~A~A] ~3D/~D pages ~6,2F s" label
                           (make-string done :initial-element #\#)
                           (make-string (- 20 done) :initial-element #\.)
                           (crawl-pages crawl) *pages* (crawl-seconds crawl)))))

(defmethod tui:tui-view ((program crawler) (crawler crawler) canvas)
  (tui:draw-box canvas 0 0 (tui:canvas-cols canvas) (tui:canvas-rows canvas)
                :title "100 pages, each found in the one before")
  (draw-crawl canvas 2 "polling" (crawler-polling crawler))
  (draw-crawl canvas 4 "waking" (crawler-waking crawler))
  (tui:draw-text canvas 2 6 (format nil "library calls: ~D  ~A" (crawler-warnings crawler)
                                    (crawler-status crawler)))
  (tui:draw-text canvas 2 8 "p poll  w wake  e library warning  q quit"))

(defun run-crawler (&key stderr)
  "The crawler on this process's terminal. STDERR: a file for standard error; when
it does not open, the crawler says so and starts without it."
  (let* ((backend (make-instance 'switchable-backend :stderr stderr))
         (crawler (make-instance 'crawler :backend backend)))
    (handler-bind ((tty:tty-stderr-error
                     (lambda (c)
                       (setf (crawler-status crawler)
                             (format nil "no log for stderr (~(~A~), code ~A)"
                                     (tty:tty-system-error-operation c)
                                     (tty:tty-system-error-code c)))
                       (continue c))))
      (tui:run-tui crawler :backend backend))))

(defun child-main (stderr)
  "What the demo starts on a pty: the terminal's size, the crawler, the end."
  (multiple-value-bind (cols rows) (tty:terminal-size)
    (format t "terminal-size: ~:[no terminal~;~:*~D x ~D~]~%" cols rows))
  (finish-output)
  (run-crawler :stderr stderr)
  (format t "crawler closed~%")
  (finish-output))
