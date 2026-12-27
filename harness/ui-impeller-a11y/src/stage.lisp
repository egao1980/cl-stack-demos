(in-package #:harness-demos-ui-impeller-a11y)

;;; A stage: the front desk in one hidden window, its loop on a thread of its own, and the client
;;; of UI Automation in a second process.

(defconstant +height+ 640)
(defconstant +desk-width+ 760)

(defparameter *theme*
  (canvas:derive-theme canvas:*default-theme*
                       :name :large
                       :tokens (loop for (name kind value) in '((:text :length 16) (:text-s :length 15)
                                                                (:h1 :length 22) (:h2 :length 19)
                                                                (:h3 :length 16) (:control :length 34)
                                                                (:check :length 18))
                                     collect (canvas:make-theme-token name kind value)))
  "The backend's own theme with larger letters, so that a video can be read.")

(defclass stage ()
  ((program :initarg :program :reader stage-program)
   (backend :initarg :backend :reader stage-backend)
   (run :initform nil :accessor stage-run)
   (client :initform nil :accessor stage-client :documentation "The process of the client, or NIL.")
   (picture :initform nil :accessor stage-picture :documentation "The last frame, when a film is made.")
   (beats :initform '() :accessor stage-beats :documentation "The film's stills, the newest first.")))

(defvar *film-p* nil "Whether the stage keeps pictures. The script is the same without.")

(defmacro on-ui ((stage) &body body)
  "BODY on the UI thread of STAGE -> its value."
  `(ui:ui-call (lambda () ,@body) :run (stage-run ,stage) :wait t))

(defun settle (stage)
  "What was asked of the program before this is done when it returns, with its frame."
  (dotimes (i 3) (on-ui (stage) t))
  (when *film-p*
    (loop for frames = (frames-drawn stage)
          do (sleep 1/10)
          until (= frames (frames-drawn stage)))))

(defun frames-drawn (stage)
  (getf (backend:impeller-frame-statistics (stage-backend stage)) :frames))

(defun told (stage name)
  "The value of NAME in what the backend says of accessibility."
  (getf (backend:impeller-accessibility-statistics (stage-backend stage)) name))

(defun put (stage key value)
  "The program's own side changes its model."
  (ui:ui-send (list :put key value) (stage-run stage))
  (settle stage))

(defun take-heard (stage)
  "The messages the program got from its widgets since the last call, oldest first."
  (let ((program (stage-program stage)))
    (bt:with-lock-held ((desk-lock program))
      (prog1 (reverse (desk-heard program))
        (setf (desk-heard program) '())))))

(defun call-with-stage (function &key (program (make-instance 'desk)) (width +desk-width+)
                                   (scheme :light))
  "FUNCTION on a STAGE that shows PROGRAM -> what it returns. The window is never shown."
  (let* ((stage nil)
         (failure nil)
         (backend (backend:make-impeller-backend
                   :visible nil :width width :height +height+ :scheme scheme :theme *theme*
                   :frame-hook (lambda (run)
                                 (when *film-p*
                                   (setf (stage-picture stage)
                                         (ui:ui-capture (core:rendered-window run) :run run))))))
         (name "library"))
    (setf stage (make-instance 'stage :program program :backend backend))
    (let ((thread (bt:make-thread
                   (lambda ()
                     (handler-case (ui:run-ui program :backend backend :name name :agent-access :read)
                       (error (condition) (setf failure condition))))
                   :name "the front desk")))
      (multiple-value-prog1
          (unwind-protect
               (progn
                 (loop until (or failure (setf (stage-run stage) (ui:find-ui-run name)))
                       do (sleep 1/100))
                 (when failure (error failure))
                 (settle stage)
                 (funcall function stage))
            (stop-client stage)
            (let ((run (stage-run stage)))
              (when (and run (ui:ui-run-live-p run)) (ui:ui-stop run)))
            (bt:join-thread thread))
        (when failure (error failure))))))

;;; The client ------------------------------------------------------------------------------

(defun window-handle (stage)
  "The HWND of the window, an integer."
  (on-ui (stage)
    (cffi:pointer-address
     (sdl:sdl-get-pointer-property
      (sdl:sdl-get-window-properties (backend:impeller-window (stage-backend stage)))
      "SDL.window.win32.hwnd" (cffi:null-pointer)))))

(defun window-origin (stage)
  "(X Y) of the window's picture on the screen, in pixels."
  (let ((window (cffi:make-pointer (window-handle stage))))
    (on-ui (stage)
      (cffi:with-foreign-object (point :int32 2)
        (setf (cffi:mem-aref point :int32 0) 0 (cffi:mem-aref point :int32 1) 0)
        (cffi:foreign-funcall "ClientToScreen" :pointer window :pointer point :int32)
        (list (cffi:mem-aref point :int32 0) (cffi:mem-aref point :int32 1))))))

(defun ask (stage &rest fields)
  "Send a command to the client -> its answer, or (:ERROR what). A line break comes as U+2028."
  (let ((process (stage-client stage)))
    (format (process:stdin process) "~{~a~^~c~}~%"
            (loop for (field . more) on fields
                  collect field when more collect #\Tab))
    (finish-output (process:stdin process))
    (let ((line (or (read-line (process:stdout process) nil)
                    (error "The client of UI Automation ended."))))
      (let ((form (with-standard-io-syntax
                    (let ((*read-eval* nil)) (read-from-string line)))))
        (if (eq (first form) :ok) (second form) form)))))

(defun start-client (stage)
  "Start the client and give it the window -> what it says of its desktop. An error on any
desktop that is not private."
  (desktop:require-private-desktop)
  (setf (stage-client stage)
        (process:launch (list "pwsh" "-NoProfile" "-MTA" "-File"
                              (uiop:native-namestring
                               (asdf:system-relative-pathname "harness-demos-ui-impeller-a11y"
                                                              "client.ps1")))
                        :input :stream :output :stream :error-output :inherit
                        :external-format :utf-8))
  (ask stage "attach" (window-handle stage)
       (cffi:foreign-funcall "GetCurrentProcessId" :uint32)))

(defun stop-client (stage)
  (let ((process (shiftf (stage-client stage) nil)))
    (when process
      (close (process:stdin process))
      (process:wait process))))

;;; Stills for the film ----------------------------------------------------------------------

(defun beat (stage seconds title &rest facts &key at does then then-title)
  "Keep the window as it is now for SECONDS of the film. AT is what the client read of the element
it is at, DOES the call it makes, THEN lines of what came of it, under THEN-TITLE."
  (declare (ignore does then then-title))
  (when *film-p*
    (settle stage)
    (destructuring-bind (left top) (window-origin stage)
      (push (list* :picture (stage-picture stage) :seconds seconds :title title
                   :place (when at
                            (destructuring-bind (x y width height) (getf at :place)
                              (list (- x left) (- y top) width height)))
                   facts)
            (stage-beats stage)))))
