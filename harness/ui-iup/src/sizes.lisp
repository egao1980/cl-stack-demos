;;;; ui-backend-iup 0.4.0: fields that show their lines and line up (#9), and a window that
;;;; stops growing at the work area and scrolls (#10). MAIN runs it on a private desktop on
;;;; Windows, where nobody sees the window; FILM makes the video from pictures the window
;;;; draws of itself.

(defpackage #:harness-demos-ui-iup.sizes
  (:use #:cl)
  (:local-nicknames (#:ui #:stack-ui)
                    (#:backend #:ui-backend-iup)
                    (#:iup #:cl-stack-iup)
                    (#:ffi #:cl-stack-iup.ffi))
  (:export #:demo #:film #:main))

(in-package #:harness-demos-ui-iup.sizes)

;;; The program -----------------------------------------------------------

(defparameter +screen+ '(0 0 900 640) "The work area this demo plays on.")

(defclass small-screen (backend:iup-backend) ()
  (:documentation "A backend that takes its monitor to be +SCREEN+."))

(defmethod backend:iup-work-areas ((backend small-screen)) (list +screen+))

(defclass form () ()
  (:documentation "The model is a plist: :ROWS of the notes, :LINES of the code, :STEPS on the page."))

(defmethod ui:ui-init ((program form)) (list :rows 3 :lines 4 :steps 0))

(defmethod ui:ui-update ((program form) model message)
  (let ((model (copy-list model)))
    (setf (getf model (first message)) (second message))
    model))

(defun code (count)
  (format nil "~{~A~^~%~}"
          (loop for i from 1 to count collect (format nil "(step-~D :size ~D)" i (* i i)))))

(defmethod ui:ui-view ((program form) model)
  (list (ui:window
         (list* (ui:text-input "name" :key "name" :label "With a label" :value "Ada")
                (ui:text-input "mail" :key "mail" :value "without a label")
                (ui:textarea "notes" :key "notes" :label (format nil "Notes, ~D rows" (getf model :rows))
                                     :rows (getf model :rows) :value "The field shows its rows.")
                (ui:text (format nil "A code block of ~D lines" (getf model :lines)) :key "caption")
                (ui:code-block (code (getf model :lines)) :key "code")
                (loop for i from 1 to (getf model :steps)
                      collect (ui:text-input (format nil "step-~D" i)
                                             :key (format nil "step-~D" i)
                                             :label (format nil "Step ~D" i)
                                             :value (format nil "value ~D" i))))
         :key "w" :title "ui-backend-iup: sizes" :width 420)))

;;; Native state ----------------------------------------------------------

(defvar *run*)
(defvar *film* nil "While FILM runs: called with the seconds to show the window as it is now.")
(defvar *mismatches* 0)

(defun native (key &optional (part :control))
  (backend:iup-native-handle *run* (if key (list "w" key) '("w")) :part part))

(defun pair (element name)
  (list (ffi:iup-get-int element name) (ffi:iup-get-int2 element name)))

(defun number-of (element name) (ffi:iup-get-int element name))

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

(defun scroll-to (y)
  (iup:with-iup-float-traps
    (ffi:iup-set-str-attribute (native nil :viewport) "SCROLLTO" (format nil "0,~D" y))))

(defun in-view-p (key)
  (let ((top (second (pair (native nil :viewport) "SCREENPOSITION")))
        (y (second (pair (native key) "SCREENPOSITION"))))
    (<= top y (+ y (second (pair (native key) "RASTERSIZE")))
        (+ top (number-of (native nil :viewport) "DY")))))

(defun on-screen-p ()
  (destructuring-bind (width height) (pair (native nil) "RASTERSIZE")
    (let ((x (number-of (native nil) "X")) (y (number-of (native nil) "Y")))
      (and (<= 0 x (+ x width) (third +screen+)) (<= 0 y (+ y height) (fourth +screen+))))))

;;; The script ------------------------------------------------------------

(defun fields ()
  (format t "~%Fields~%")
  (show 3)
  (flet ((left-and-width (key)
           (list (first (pair (native key) "POSITION")) (first (pair (native key) "RASTERSIZE")))))
    (check "the labelled and the unlabelled field have the same left edge and width"
           (equal (left-and-width "name") (left-and-width "mail")) t))
  (check "rows of the notes" (number-of (native "notes") "VISIBLELINES") 3)
  (check "lines of the code" (number-of (native "code") "VISIBLELINES") 4)
  (send :rows 6)
  (show 1.5)
  (check "rows of the notes, after 6 were asked for"
         (number-of (native "notes") "VISIBLELINES") 6)
  (send :lines 8)
  (show 1.5)
  (check "lines of the code, with 8" (number-of (native "code") "VISIBLELINES") 8)
  (send :lines 2000)
  (show 2)
  (check "lines of the code, with 2000: it scrolls inside"
         (list (number-of (native "code") "VISIBLELINES") (number-of (native "code") "LINECOUNT"))
         '(20 2000))
  (send :lines 4)
  (send :rows 3)
  (show 1))

(defun page ()
  (format t "~%A page that does not fit the screen (~D x ~D)~%" (third +screen+) (fourth +screen+))
  (loop for steps in '(1 2 3 4 5 6 8 10 15 20 30)
        do (send :steps steps)
           (show 0.4)
           (check (format nil "~2D steps, window ~{~D x ~D~}: on the screen" steps
                          (pair (native nil) "RASTERSIZE"))
                  (on-screen-p) t))
  (check "the last step shows" (in-view-p "step-30") nil)
  (show 1)
  (let ((end (- (number-of (native nil :viewport) "YMAX") (number-of (native nil :viewport) "DY"))))
    (loop for i from 1 to 30
          do (scroll-to (round (* end i) 30))
             (show 0.1)))
  (check "the last step shows, after scrolling" (in-view-p "step-30") t)
  (show 1.5)
  (ui:backend-focus (ui:ui-run-backend *run*) (ui:ui-handle *run* '("w" "step-9")))
  (show 2)
  (check "step 9 shows, after it got the focus" (in-view-p "step-9") t)
  (send :steps 0)
  (show 1.5)
  (check "the page is short again, the first field shows" (in-view-p "name") t))

(defun demo ()
  "Play the script. -> true when every line was as expected."
  (format t "ui-backend-iup ~A, ui-protocol ~A, cl-stack-iup ~A, ~A ~A~%"
          (asdf:component-version (asdf:find-system "ui-backend-iup"))
          (asdf:component-version (asdf:find-system "ui-protocol"))
          (asdf:component-version (asdf:find-system "cl-stack-iup"))
          (lisp-implementation-type) (lisp-implementation-version))
  (let* ((*mismatches* 0)
         (backend (make-instance 'small-screen :show :inactive))
         (*run* (ui:make-ui-run (make-instance 'form) backend :name "sizes")))
    (unwind-protect
         (progn (ui:ui-run-start *run*)
                (fields)
                (page))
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
    (cffi:with-foreign-slots ((size (:pointer width) planes) header (:struct bitmap-header))
      (setf size (cffi:foreign-type-size '(:struct bitmap-header)) planes 1))
    (setf (cffi:foreign-slot-value header '(:struct bitmap-header) 'width) width
          (cffi:foreign-slot-value header '(:struct bitmap-header) 'height) (- height)
          (cffi:foreign-slot-value header '(:struct bitmap-header) 'bits) 32)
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

(defun write-screen (path)
  "A raw picture of +SCREEN+ with the window in its place."
  (destructuring-bind (screen-width screen-height) (cddr +screen+)
    (let* ((window (native nil))
           (size (pair window "RASTERSIZE"))
           (x (number-of window "X"))
           (y (number-of window "Y"))
           (pixels (window-pixels (iup:iup-attribute-pointer window "WID") (first size) (second size)))
           (screen (make-array (* 4 screen-width screen-height)
                               :element-type '(unsigned-byte 8) :initial-element 112)))
      (dotimes (row (second size))
        (when (< -1 (+ y row) screen-height)
          (let ((from (* 4 row (first size))))
            (replace screen pixels :start1 (* 4 (+ x (* screen-width (+ y row))))
                                   :start2 from :end2 (+ from (* 4 (first size)))))))
      (with-open-file (out path :direction :output :if-exists :supersede
                                :element-type '(unsigned-byte 8))
        (write-sequence screen out)))))

(defun film (file &key (directory (uiop:ensure-directory-pathname
                                   (merge-pathnames "frames/" (uiop:pathname-directory-pathname file)))))
  "Play the script and write it as the video FILE. Needs Windows and ffmpeg."
  (ensure-directories-exist directory)
  (let* ((frames 0)
         (raw (merge-pathnames "screen.raw" directory))
         (film (merge-pathnames "film.raw" directory)))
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
                  (right (demo)))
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

(defun main (&key film)
  "DEMO, or with FILM true the same and the video sizes.mp4 in the current directory, then
exit. On Windows it runs in a second Lisp on a private desktop: no window comes to the one
you work on, and the run ends if one did."
  (let ((form (if film
                  (format nil "(harness-demos-ui-iup.sizes:film ~S)"
                          (namestring (merge-pathnames "sizes.mp4" (uiop:getcwd))))
                  "(harness-demos-ui-iup.sizes:demo)")))
    (uiop:quit
     (if (if (uiop:os-windows-p)
             (cl-stack-accesskit.desktop:private-desktop-value
              form :systems '("harness-demos-ui-iup/sizes") :package '#:cl-user
              :output *standard-output* :timeout 300)
             (eval (read-from-string form)))
         0 1))))
