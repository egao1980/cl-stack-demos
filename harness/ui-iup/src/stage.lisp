;;;; What the filmed demos of this directory share: a run on a small screen, checks that count,
;;;; and the film. PLAY-MAIN runs a script on a private desktop on Windows, where nobody sees
;;;; the windows; the film is made of pictures the windows draw of themselves.

(defpackage #:harness-demos-ui-iup.stage
  (:use #:cl)
  (:local-nicknames (#:ui #:stack-ui)
                    (#:backend #:ui-backend-iup)
                    (#:iup #:cl-stack-iup)
                    (#:ffi #:cl-stack-iup.ffi))
  (:export #:+screen+ #:small-screen #:*run* #:*dialogs* #:native #:pair #:number-of #:text-of
           #:check #:settle #:show #:send #:play #:film #:play-main))

(in-package #:harness-demos-ui-iup.stage)

(defparameter +screen+ '(0 0 900 640) "The work area the demos play on.")

(defclass small-screen (backend:iup-backend) ()
  (:documentation "A backend that takes its monitor to be +SCREEN+."))

(defmethod backend:iup-work-areas ((backend small-screen)) (list +screen+))

;;; A run, and what its windows show ---------------------------------------

(defvar *run*)
(defvar *film* nil "While FILM runs: called with the seconds to show the windows as they are now.")
(defvar *mismatches* 0)
(defvar *dialogs* '(("w"))
  "The key paths of the windows in the picture, the lowest first; one that is not there is left out.")

(defun native (path &optional (part :control))
  (backend:iup-native-handle *run* path :part part))

(defun pair (element name)
  (list (ffi:iup-get-int element name) (ffi:iup-get-int2 element name)))

(defun number-of (element name) (ffi:iup-get-int element name))

(defun text-of (element name) (ffi:iup-get-attribute element name))

(defun check (label value expected)
  (let ((right (equal value expected)))
    (unless right (incf *mismatches*))
    (format t "  ~A: ~S~:[ MISMATCH, expected ~S~;~]~%" label value right expected)))

(defun settle (&optional (seconds 0.1))
  "Let the run and IUP work."
  (let ((end (+ (get-internal-real-time) (* seconds internal-time-units-per-second))))
    (loop (ui:ui-run-step *run*)
          (when (>= (get-internal-real-time) end) (return))
          (ui:backend-wait (ui:ui-run-backend *run*) *run* 0.02))))

(defun show (seconds)
  (settle)
  (when *film* (funcall *film* seconds)))

(defun send (&rest message)
  (ui:ui-send message *run*)
  (settle))

(defun play (program script &key (backend 'small-screen))
  "Run PROGRAM and call SCRIPT on it. -> true when every CHECK was right."
  (format t "ui-backend-iup ~A, ui-protocol ~A, cl-stack-iup ~A, ~A ~A~%"
          (asdf:component-version (asdf:find-system "ui-backend-iup"))
          (asdf:component-version (asdf:find-system "ui-protocol"))
          (asdf:component-version (asdf:find-system "cl-stack-iup"))
          (lisp-implementation-type) (lisp-implementation-version))
  (let* ((*mismatches* 0)
         (backend (make-instance backend :show :inactive))
         (*run* (ui:make-ui-run program backend :name "demo" :agent-access :act)))
    (unwind-protect
         (progn (ui:ui-run-start *run*)
                (iup:with-iup-float-traps (funcall script)))
      (when (ui:ui-run-live-p *run*) (ui:ui-stop *run*))
      (ui:backend-stop backend))
    (format t "~%~D mismatches~%" *mismatches*)
    (zerop *mismatches*)))

;;; The film (Windows) ----------------------------------------------------

(cffi:defcstruct bitmap-header
  (size :uint32) (width :int32) (height :int32) (planes :uint16) (bits :uint16)
  (compression :uint32) (bytes :uint32) (x :int32) (y :int32) (used :uint32) (important :uint32))

(defun window-pixels (window width height)
  "The picture WINDOW draws of itself (PrintWindow): B, G, R, 0 for each pixel, top row first."
  (cffi:with-foreign-objects ((header '(:struct bitmap-header)) (bits :pointer))
    (cffi:foreign-funcall "memset" :pointer header :int 0
                                   :size (cffi:foreign-type-size '(:struct bitmap-header)) :pointer)
    (flet ((field (name value)
             (setf (cffi:foreign-slot-value header '(:struct bitmap-header) name) value)))
      (field 'size (cffi:foreign-type-size '(:struct bitmap-header)))
      (field 'planes 1)
      (field 'width width)
      (field 'height (- height))
      (field 'bits 32))
    (let* ((context (cffi:foreign-funcall "CreateCompatibleDC" :pointer (cffi:null-pointer) :pointer))
           (bitmap (cffi:foreign-funcall "CreateDIBSection" :pointer context :pointer header :uint 0
                                                            :pointer bits :pointer (cffi:null-pointer)
                                                            :uint32 0 :pointer))
           (before (cffi:foreign-funcall "SelectObject" :pointer context :pointer bitmap :pointer))
           (pixels (make-array (* 4 width height) :element-type '(unsigned-byte 8))))
      (unwind-protect
           (progn
             (when (zerop (cffi:foreign-funcall "PrintWindow" :pointer window :pointer context
                                                              :uint 0 :int))
               (error "The window gives no picture."))
             (cffi:foreign-funcall "GdiFlush" :int)
             (let ((memory (cffi:mem-ref bits :pointer)))
               (dotimes (i (length pixels) pixels)
                 (setf (aref pixels i) (cffi:mem-aref memory :uint8 i)))))
        (cffi:foreign-funcall "SelectObject" :pointer context :pointer before :pointer)
        (cffi:foreign-funcall "DeleteObject" :pointer bitmap :int)
        (cffi:foreign-funcall "DeleteDC" :pointer context :int)))))

(defun draw-dialog (screen dialog left-edge top-edge)
  "DIALOG in the pixels of SCREEN, whose corner is LEFT-EDGE, TOP-EDGE of the desktop; what is
past an edge is left out."
  (destructuring-bind (screen-width screen-height) (cddr +screen+)
    (destructuring-bind (width height) (pair dialog "RASTERSIZE")
      (let* ((x (- (number-of dialog "X") left-edge))
             (y (- (number-of dialog "Y") top-edge))
             (pixels (window-pixels (iup:iup-attribute-pointer dialog "WID") width height))
             (left (max 0 (- x)))
             (right (min width (- screen-width x))))
        (loop for row from (max 0 (- y)) below (min height (- screen-height y))
              when (< left right)
                do (replace screen pixels :start1 (* 4 (+ x left (* screen-width (+ y row))))
                                          :start2 (* 4 (+ left (* row width)))
                                          :end2 (* 4 (+ right (* row width)))))))))

(defun write-screen (path)
  "A raw picture of the windows, the size of +SCREEN+, with the lowest one near its corner
wherever it is on the desktop, and the others where they are beside it."
  (let* ((screen (make-array (* 4 (third +screen+) (fourth +screen+))
                             :element-type '(unsigned-byte 8) :initial-element 112))
         (windows (remove nil (mapcar #'native *dialogs*)))
         (left (- (number-of (first windows) "X") 6))
         (top (- (number-of (first windows) "Y") 6)))
    (dolist (window windows)
      (draw-dialog screen window left top))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (write-sequence screen out))))

(defun film (script file)
  "Call SCRIPT and write what it shows as the video FILE. Needs Windows and ffmpeg."
  (let* ((directory (uiop:ensure-directory-pathname
                     (merge-pathnames "frames/" (uiop:pathname-directory-pathname file))))
         (frames 0)
         (raw (merge-pathnames "screen.raw" directory))
         (film (merge-pathnames "film.raw" directory)))
    (ensure-directories-exist directory)
    (unwind-protect
         (with-open-file (out film :direction :output :if-exists :supersede
                                   :element-type '(unsigned-byte 8))
           (let* ((*film* (lambda (seconds)
                            (write-screen raw)
                            (loop repeat (round (* 10 seconds))
                                  do (with-open-file (in raw :element-type '(unsigned-byte 8))
                                       (uiop:copy-stream-to-stream
                                        in out :element-type '(unsigned-byte 8)))
                                     (incf frames))))
                  (right (funcall script)))
             (finish-output out)
             (uiop:run-program
              (list "ffmpeg" "-y" "-loglevel" "error" "-f" "rawvideo" "-pix_fmt" "bgr0"
                    "-s" (format nil "~Dx~D" (third +screen+) (fourth +screen+)) "-r" "10"
                    "-i" (uiop:native-namestring film)
                    "-c:v" "libx264" "-pix_fmt" "yuv420p" "-r" "20" "-movflags" "+faststart"
                    (uiop:native-namestring file))
              :output t :error-output t)
             (format t "~A: ~,1F seconds~%" (file-namestring file) (/ frames 10))
             right))
      (uiop:delete-directory-tree directory :validate t :if-does-not-exist :ignore))))

;;; Entry point -----------------------------------------------------------

(defun play-main (system demo film)
  "Call the function named DEMO of SYSTEM, a string like \"package:demo\", with FILM, the name
of a video in the current directory or NIL, then exit. On Windows it runs in a second Lisp on a
private desktop: no window comes to the one you work on, and the run ends if one did."
  (let ((form (if film
                  (format nil "(harness-demos-ui-iup.stage:film (function ~A) ~S)" demo
                          (namestring (merge-pathnames film (uiop:getcwd))))
                  (format nil "(~A)" demo))))
    (uiop:quit
     (if (if (uiop:os-windows-p)
             (cl-stack-accesskit.desktop:private-desktop-value
              form :systems (list system) :package '#:cl-user
              :output *standard-output* :timeout 300)
             (eval (read-from-string form)))
         0 1))))
