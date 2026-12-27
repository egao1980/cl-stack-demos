(in-package #:harness-demos-ui-impeller-windows)

;;; The entry points without pictures.

(defclass warning-log () () (:documentation "A log backend that prints warnings without the time."))

(defmethod log:backend-log ((backend warning-log) level logger-name message
                            &key fields layout format)
  (declare (ignore logger-name layout format))
  (out "  log ~(~a~): ~a ~s" level message fields))

(defun quiet-log ()
  "Only warnings and worse are logged, on every thread."
  (setf log:*log-backend* (make-instance 'warning-log)
        log:*log-async* nil
        log:*log-level* :warn))

(defun checkout-p (name)
  "Whether the system NAME was loaded from a git checkout, not an installed package."
  (let ((git (merge-pathnames ".git" (asdf:system-source-directory name))))
    (and (or (uiop:file-exists-p git)
             (uiop:directory-exists-p (uiop:ensure-directory-pathname git)))
         t)))

(defparameter *systems* '("ui-backend-impeller" "ui-protocol" "ui-layout" "canvas-backend-impeller"
                          "cl-stack-sdl3" "cl-stack-impeller"))

(defconstant +gl-renderer+ #x1F01 "GL_RENDERER of the OpenGL headers.")

(defun driver ()
  "What draws, in the driver's own words, and whether it is known to be software. To be called while
the stage's windows are open."
  (let* ((get-string (and (cffi:pointerp (sdl:sdl-gl-get-current-context))
                          (not (cffi:null-pointer-p (sdl:sdl-gl-get-current-context)))
                          (sdl:sdl-gl-get-proc-address "glGetString")))
         (name (and get-string (cffi:pointerp get-string) (not (cffi:null-pointer-p get-string))
                    (cffi:foreign-funcall-pointer get-string () :unsigned-int +gl-renderer+ :string))))
    (cond ((null name) "Metal, which does not say here whether its device is hardware")
          ((some (lambda (part) (search part name :test #'char-equal))
                 '("llvmpipe" "softpipe" "swrast" "swiftshader" "software" "basic render"))
           (format nil "~a, a software driver" name))
          (t (format nil "~a, not a software driver" name)))))

(defun show-machine ()
  (with-stage (stage (make-instance 'club))
    (out "Drawn by ~a; SDL's video driver is ~a; ~a pixels a unit." (driver)
         (sdl:sdl-get-current-video-driver) (core:rendered-backend-scale (stage-backend stage)))
    (out "Accessibility of the hidden windows: ~(~a~)."
         (getf (backend:impeller-accessibility-statistics (stage-backend stage)) :state))))

(defun show-no-rule ()
  "The refusal is the rule's doing: without it the same hand plans the closed path."
  (with-stage (stage (make-instance 'club))
    (drag-walk stage "Cliff stairs (closed)")
    (out "~%10. The drop of step 4 in a run without the rule: planned ~s" (getf (stage-model stage) :sunday))
    (check-equal (getf (stage-model stage) :sunday) '("cliff") "what is planned without the rule")))

(defparameter *not-shown*
  '("A tray icon. The windows are hidden, and such a backend makes none; the entries above are its
data, and a choice is given to the core as a window system gives it. The library's own tests show the
native icon, on Windows on a private desktop."
    "A hand. The pointer, the drops and the size are SDL events and calls for the program's own windows;
nobody dragged from a real desktop or at a real border."
    "A screen reader or another client. The tree and the ids are the data one would be given."
    "The end of the walk past the window: SDL has no function to drag something out to the desktop."
    "F6 from one window to the other: it raises a window, and these are hidden.")
  "Paragraphs of the transcript's end.")

(defun run-demos ()
  "The script without pictures. -> true when no check failed."
  (setf *checks* 0 *mismatches* 0 *film* nil)
  (quiet-log)
  (let ((*package* (find-package '#:common-lisp-user)) (*print-pretty* nil))
    (out "Systems from ~:[the installed packages~;unpublished git checkouts of ~:*~{~a~^ and ~}~]."
         (remove-if-not #'checkout-p *systems*))
    (out "~{~a ~a~^, ~}" (loop for name in *systems*
                               append (list name (asdf:component-version (asdf:find-system name)))))
    (out "~a ~a, ~a ~a" (lisp-implementation-type) (lisp-implementation-version) (software-type)
         (machine-type))
    (show-machine)
    (play)
    (show-no-rule)
    (out "~%Not shown here")
    (dolist (paragraph *not-shown*)
      (out "  - ~a" (substitute #\Space #\Newline paragraph)))
    (out "~%~d checks, ~d mismatches" *checks* *mismatches*)
    (zerop *mismatches*)))

(defun main (&key (path (asdf:system-relative-pathname "harness-demos-ui-impeller-windows"
                                                       "demo-output.txt")))
  "RUN-DEMOS, written to PATH in UTF-8 and printed. Returns normally when every check held, and
signals an error otherwise."
  (with-open-file (*transcript* path :direction :output :if-exists :supersede
                                     :external-format :utf-8)
    (run-demos))
  (stop-on-mismatch)
  (values))
