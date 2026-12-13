(in-package #:harness-demos-signals-lisps)

(defvar *checks* 0)
(defvar *bad* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *bad*))
  (format t "  [~:[FAIL~;ok~]] ~A~%" ok label)
  ok)

(defun section (title)
  (format t "~%== ~A~%" title))

(defun numbers ()
  (section "numbers")
  (format t "  signals-supported-p: ~S~%" (proc:signals-supported-p))
  (format t "  valid-signals: ~S~%" (proc:valid-signals))
  (dolist (name '(:hup :int :term :usr1 :usr2 :chld))
    (format t "  ~(~7S~) ~D~%" name (proc:signal-number name)))
  (check ":int is 2, :term is 15"
         (and (eql 2 (proc:signal-number :int))
              (eql 15 (proc:signal-number :sigterm))))
  (check "signal-name inverts signal-number"
         (eq :term (proc:signal-name 15))))

(defun try-install (name)
  "Install a counting handler for NAME. NIL and the condition when refused."
  (handler-case (progn (proc:set-signal name (lambda (n) n)) t)
    (proc:process-signal-error (e) (values nil e))))

(defun reserved ()
  (section "signals this Lisp keeps for itself")
  (let ((free nil))
    (dolist (name '(:usr1 :usr2 :hup))
      (multiple-value-bind (ok e) (try-install name)
        (cond
          (ok (format t "  ~(~S~): catchable~%" name)
              (proc:set-signal name :default)
              (unless free (setf free name)))
          (t (format t "  ~(~S~): refused, ~A: ~A~%" name (type-of e) e)
             (check (format nil "~(~S~) refused leaves get-signal at :default" name)
                    (eq :default (proc:get-signal name)))))))
    free))

(defun raise-and-catch (name)
  (section (format nil "raise-signal ~(~S~) with a handler" name))
  (let ((seen nil))
    (unwind-protect
         (progn
           (proc:set-signal name (lambda (signo) (setf seen signo)))
           (proc:raise-signal name)
           (loop repeat 40 until seen do (sleep 0.05))
           (format t "  handler saw signum ~S~%" seen)
           (check "the handler ran with the signal's number"
                  (eql seen (proc:signal-number name))))
      (proc:set-signal name :default))))

(defun ignore-it (name)
  (section (format nil ":ignore ~(~S~), then raise it" name))
  (unwind-protect
       (progn
         (proc:set-signal name :ignore)
         (proc:raise-signal name)
         (sleep 0.1)
         (check "still running, get-signal is :ignore"
                (eq :ignore (proc:get-signal name))))
    (proc:set-signal name :default)))

(defun unknown-name ()
  (section "an unknown name, fixed with the use-value restart")
  (let ((n (handler-bind ((proc:process-signal-error
                            (lambda (e)
                              (format t "  ~A: ~A~%" (type-of e) e)
                              (format t "  restart use-value :term~%")
                              (invoke-restart 'use-value :term))))
             (proc:signal-number :sigbogus))))
    (format t "  => ~D~%" n)
    (check "use-value gave :term's number" (eql n 15))))

(defun run-demos ()
  (setf *checks* 0 *bad* 0)
  (format t "~A ~A on ~A ~A, process-protocol ~A~%"
          (lisp-implementation-type) (lisp-implementation-version)
          (software-type) (machine-type)
          (asdf:component-version (asdf:find-system "process-protocol")))
  (numbers)
  (if (not (proc:signals-supported-p))
      (format t "~%  no handlers on this Lisp: set-signal would signal process-signal-error~%")
      (let ((free (reserved)))
        (when free
          (raise-and-catch free)
          (ignore-it free))))
  (unknown-name)
  (format t "~%~D checks, ~D failed~%" *checks* *bad*)
  (zerop *bad*))
