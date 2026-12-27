;;;; cl-stack-iup 4.0.0.4: a control drawn on an IUP canvas with IupDraw, worked by the key
;;;; codes of iupkey.h, and read back as a picture. See README.md, "Drawing".

(defpackage #:harness-demos-ui-iup.drawing
  (:use #:cl #:cl-stack-iup.ffi)
  (:local-nicknames (#:iup #:cl-stack-iup))
  (:export #:demo #:film #:main))

(in-package #:harness-demos-ui-iup.drawing)

;;; The control ---------------------------------------------------------------------------

(defconstant +width+ 480)
(defconstant +height+ 300)
(defconstant +track-left+ 60)
(defconstant +track-width+ 360)
(defconstant +track-y+ 130)

(defvar *value* 20 "Where the slider stands, 0 to 100.")
(defvar *on* nil "Whether the button is pressed in.")
(defvar *key* "" "What the last key was.")
(defvar *angle* 0 "The wheel's turn in degrees.")
(defvar *image* nil "The picture of the last paint: rows of R, G, B, A bytes.")
(defvar *actions* 0 "How often IUP called the ACTION callback.")

(defvar *sizes* nil "The canvas's size and that of a text, as the last paint got them.")

(defun style (canvas &rest names-and-values)
  (loop for (name value) on names-and-values by #'cddr
        do (iup-set-str-attribute canvas name value)))

(defun two-ints (function)
  (cffi:with-foreign-objects ((one :int) (two :int))
    (funcall function one two)
    (list (cffi:mem-ref one :int) (cffi:mem-ref two :int))))

(defun knob-x ()
  (+ +track-left+ (round (* *value* +track-width+) 100)))

(defun draw-text (canvas text x y &key (font "Helvetica, 11") (color "40 40 60"))
  (style canvas "DRAWFONT" font "DRAWCOLOR" color)
  (iup-draw-text canvas text -1 x y 0 0))

(defun draw-wheel (canvas)
  "A six-spoke wheel: one path, turned with the transform."
  (iup-draw-save canvas)
  (iup-draw-translate canvas 380d0 225d0)
  (iup-draw-rotate canvas (float *angle* 1d0))
  (style canvas "DRAWSTYLE" "STROKE" "DRAWCOLOR" "90 60 160" "DRAWLINEWIDTH" "4")
  (iup-draw-ellipse canvas -45 -45 45 45)
  (iup-draw-path-begin canvas)
  (loop for spoke below 6
        for turn = (* spoke (/ pi 3))
        do (iup-draw-path-move-to-f canvas 0d0 0d0)
           (iup-draw-path-line-to-f canvas (float (* 43 (cos turn)) 1d0)
                                    (float (* 43 (sin turn)) 1d0)))
  (iup-draw-path-stroke canvas)
  (style canvas "DRAWSTYLE" "FILL" "DRAWCOLOR" "230 120 40")
  (iup-draw-ellipse canvas 26 -8 42 8)
  (iup-draw-restore canvas))

(defun draw (canvas)
  (iup-draw-linear-gradient canvas 0 0 (1- +width+) (1- +height+) 90d0 "250 250 255" "214 222 240")
  (draw-text canvas "Drawn with IupDraw" 24 18 :font "Helvetica, Bold 18")
  (draw-text canvas (format nil "Value ~D" *value*) 24 70)
  ;; The slider.
  (style canvas "DRAWSTYLE" "FILL" "DRAWCOLOR" "190 196 212")
  (iup-draw-rounded-rectangle canvas +track-left+ (- +track-y+ 4)
                              (+ +track-left+ +track-width+) (+ +track-y+ 4) 4)
  (style canvas "DRAWCOLOR" "40 110 220")
  (iup-draw-rounded-rectangle canvas +track-left+ (- +track-y+ 4)
                              (max (+ +track-left+ 9) (knob-x)) (+ +track-y+ 4) 4)
  (iup-draw-ellipse canvas (- (knob-x) 12) (- +track-y+ 12) (+ (knob-x) 12) (+ +track-y+ 12))
  ;; The button.
  (style canvas "DRAWCOLOR" (if *on* "30 150 90" "230 232 240"))
  (iup-draw-rounded-rectangle canvas 60 200 190 245 10)
  (style canvas "DRAWSTYLE" "STROKE" "DRAWLINEWIDTH" "2" "DRAWCOLOR" "90 100 130")
  (iup-draw-rounded-rectangle canvas 60 200 190 245 10)
  (draw-text canvas (if *on* "On" "Off") 112 212 :color (if *on* "255 255 255" "40 40 60"))
  (draw-text canvas (format nil "Key ~A" *key*) 60 262)
  (draw-wheel canvas))

(defun picture (canvas)
  "What the canvas shows, read back: R, G, B, A bytes."
  (let ((image (iup-draw-get-image canvas)))
    (unless (cffi:null-pointer-p image)
      (unwind-protect
           (let* ((data (iup:iup-attribute-pointer image "WID"))
                  (size (* 4 (iup-get-int image "WIDTH") (iup-get-int image "HEIGHT")))
                  (bytes (make-array size :element-type '(unsigned-byte 8))))
             (dotimes (index size bytes)
               (setf (aref bytes index) (cffi:mem-aref data :unsigned-char index))))
        (iup-destroy image)))))

(cffi:defcallback paint :int ((canvas :pointer))
  (iup:with-iup-float-traps
      (incf *actions*)
    (iup-draw-begin canvas)
    (draw canvas)
    (setf *sizes* (list (two-ints (lambda (width height)
                                    (iup-draw-get-size canvas width height)))
                        (two-ints (lambda (width height)
                                    (iup-draw-get-text-size canvas "Value" -1 width height))))
          *image* (picture canvas))
    (iup-draw-end canvas))
  +iup-default+)

(defun key-name (code)
  "CODE as a person would say it: the modifiers by their bits, then the key."
  (let ((key (logand code +iup-xkey-base+)))
    (format nil "~:[~;Sys+~]~:[~;Ctrl+~]~:[~;Alt+~]~:[~;Shift+~]~A"
            (logtest code +iup-xkey-sys+) (logtest code +iup-xkey-ctrl+)
            (logtest code +iup-xkey-alt+) (logtest code +iup-xkey-shift+)
            (cond ((= key +k-left+) "Left")
                  ((= key +k-right+) "Right")
                  ((= key +k-home+) "Home")
                  ((= key +k-end+) "End")
                  ((= key +k-sp+) "Space")
                  ((< +k-sp+ key 127) (string (code-char key)))
                  (t (format nil "#x~X" key))))))

(cffi:defcallback key :int ((canvas :pointer) (code :int))
  (iup:with-iup-float-traps
    (setf *key* (key-name code))
    (flet ((move (to) (setf *value* (max 0 (min 100 to)))))
      (cond ((= code +k-left+) (move (- *value* 2)))
            ((= code +k-right+) (move (+ *value* 2)))
            ((= code +k-shift-right+) (move (+ *value* 20)))
            ((= code +k-home+) (move 0))
            ((= code +k-ctrl-e+) (move 100))
            ((= code +k-sp+) (setf *on* (not *on*)))))
    (iup-update canvas))
  +iup-default+)

;;; The script ----------------------------------------------------------------------------

(defvar *film* nil "While FILM runs: called with each picture.")
(defvar *mismatches* 0)

(defun check (label value expected)
  (let ((right (equal value expected)))
    (unless right (incf *mismatches*))
    (format t "  ~A: ~A~:[  MISMATCH, expected ~A~;~]~%" label value right expected)))

(defun pixel (x y)
  (loop for offset below 3 collect (aref *image* (+ offset (* 4 (+ x (* y +width+)))))))

(defun frames (canvas count)
  "COUNT pictures, the wheel turning."
  (loop repeat count
        for before = *actions*
        do (incf *angle* 3)
           (iup-redraw canvas 0)
           ;; GTK paints some turns of the loop later, Windows at once.
           (loop repeat 200
                 do (iup-loop-step)
                 until (> *actions* before)
                 do (sleep 0.005))
           (when *film* (funcall *film* *image*))))

(defun press (canvas code)
  "Call the K_ANY callback IUP holds, as IUP calls it. No synthetic input is sent."
  (cffi:foreign-funcall-pointer (iup-get-callback canvas "K_ANY") ()
                                :pointer canvas :int code :int)
  (iup-flush))

(defun play (canvas)
  (frames canvas 20)
  (format t "~&Drawing in the ACTION callback, driver ~A~%" (iup-get-attribute canvas "DRAWDRIVER"))
  (check "ACTION was called" (plusp *actions*) t)
  (check "size" (first *sizes*) (list +width+ +height+))
  (check "text has a size" (every #'plusp (second *sizes*)) t)
  (format t "Keys, by the constants of iupkey.h~%")
  (check "knob, read back at 20" (pixel (knob-x) +track-y+) '(40 110 220))
  (loop repeat 10 do (press canvas +k-right+) (frames canvas 4))
  (check "value after ten times +k-right+" *value* 40)
  (press canvas +k-shift-right+)
  (check "key" *key* "Shift+Right")
  (frames canvas 20)
  (check "value after +k-shift-right+" *value* 60)
  (check "knob, read back at 60" (pixel (knob-x) +track-y+) '(40 110 220))
  (check "button, read back" (pixel 75 222) '(230 232 240))
  (press canvas +k-sp+)
  (frames canvas 25)
  (check "button after +k-sp+" (pixel 75 222) '(30 150 90))
  (press canvas +k-a+)
  (frames canvas 20)
  (check "+k-a+ is" *key* "a")
  (press canvas +k-upper-a+)
  (frames canvas 20)
  (check "+k-upper-a+ is" *key* "A")
  (press canvas +k-sys-q+)
  (frames canvas 20)
  (check "+k-sys-q+ is" *key* "Sys+Q")
  (press canvas +k-ctrl-e+)
  (frames canvas 25)
  (check "value after +k-ctrl-e+" *value* 100)
  (press canvas +k-home+)
  (press canvas +k-sp+)
  (frames canvas 30)
  (check "value after +k-home+" *value* 0)
  (check "button, off again" (pixel 75 222) '(230 232 240)))

(defun hit-test ()
  (format t "A path as a shape to hit~%")
  (let ((path (iup-draw-path-create)))
    (unwind-protect
         (progn
           (iup-draw-path-set-svg path "M 10 10 L 110 10 L 60 90 Z")
           (check "(60, 40) is in the triangle"
                  (iup-draw-path-contains path 60 40 +iup-draw-rule-winding+) 1)
           (check "(15, 80) is not"
                  (iup-draw-path-contains path 15 80 +iup-draw-rule-winding+) 0))
      (iup-destroy path))))

(defun failure-path ()
  (format t "A library that is not the bindings' version~%")
  (check "IUP-VERSION-MISMATCH, restart CONTINUE"
         (let ((signalled nil))
           (handler-bind ((iup:iup-version-mismatch
                            (lambda (condition)
                              (setf signalled t)
                              (format t "  ~A~%" condition)
                              (continue condition))))
             (iup:check-iup-version "9.9.9"))
           signalled)
         t))

(defun demo ()
  "Play the script. -> true when every line was as expected."
  (setf *mismatches* 0 *value* 20 *on* nil *key* "" *angle* 0 *actions* 0)
  (iup:with-iup-float-traps
    (iup:open-iup)
    (let ((canvas (iup-create "canvas"))
          (dialog (iup-create "dialog")))
      (unwind-protect
           (progn
             (style canvas "RASTERSIZE" (format nil "~Dx~D" +width+ +height+)
                    "BORDER" "NO" "SCROLLBAR" "NO" "EXPAND" "NO")
             (style dialog "TITLE" "IupDraw" "RESIZE" "NO" "SHOWNOFOCUS" "YES")
             (iup-set-callback canvas "ACTION" (cffi:callback paint))
             (iup-set-callback canvas "K_ANY" (cffi:callback key))
             (iup-append dialog canvas)
             (iup-show dialog)
             (loop repeat 50 do (iup-loop-step) (sleep 0.01))
             (play canvas)
             (hit-test)
             (failure-path))
        (iup-destroy dialog)
        (iup:close-iup))))
  (format t "Mismatches: ~D~%" *mismatches*)
  (zerop *mismatches*))

;;; The film ------------------------------------------------------------------------------

(defun film (file)
  "Play the script and write its pictures, as IupDrawGetImage gave them, as the video FILE.
Needs ffmpeg."
  (uiop:with-temporary-file (:pathname raw :directory (uiop:pathname-directory-pathname file)
                             :type "raw")
    (let* ((count 0)
           (right (with-open-file (out raw :direction :output :if-exists :supersede
                                           :element-type '(unsigned-byte 8))
                    (let ((*film* (lambda (image)
                                    (write-sequence image out)
                                    (incf count))))
                      (demo)))))
      (uiop:run-program
       (list "ffmpeg" "-y" "-loglevel" "error" "-f" "rawvideo" "-pix_fmt" "rgba"
             "-s" (format nil "~Dx~D" +width+ +height+) "-r" "20"
             "-i" (uiop:native-namestring raw)
             "-c:v" "libx264" "-pix_fmt" "yuv420p" "-movflags" "+faststart"
             (uiop:native-namestring file))
       :output t :error-output t)
      (format t "~A: ~D pictures, ~,1F seconds~%" (file-namestring file) count (/ count 20))
      right)))

;;; Entry point ---------------------------------------------------------------------------

(defun main (&key film)
  "DEMO, or with FILM true the same and the video drawing.mp4 in the current directory, then
exit. On Windows it runs in a second Lisp on a private desktop: no window comes to the one
you work on, and the run ends if one did."
  (let ((form (if film
                  (format nil "(harness-demos-ui-iup.drawing:film ~S)"
                          (namestring (merge-pathnames "drawing.mp4" (uiop:getcwd))))
                  "(harness-demos-ui-iup.drawing:demo)")))
    (format t "cl-stack-iup ~A, IUP ~A, ~A~%"
            (asdf:component-version (asdf:find-system "cl-stack-iup")) (iup-version)
            (iup:iup-platform))
    (uiop:quit
     (if (if (uiop:os-windows-p)
             (cl-stack-accesskit.desktop:private-desktop-value
              form :systems '("harness-demos-ui-iup/drawing") :package '#:cl-user
              :output *standard-output* :timeout 300)
             (eval (read-from-string form)))
         0 1))))
