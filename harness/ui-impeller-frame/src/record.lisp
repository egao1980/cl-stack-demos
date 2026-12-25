;;;; An animation drawn by Impeller, written as raw RGBA frames for ffmpeg (see README.md).
;;;; A frame depends on its number only, and the last one leads back to the first.

(in-package #:harness-demos-ui-impeller-frame)

(defconstant +frames-per-second+ 30)
(defconstant +frame-count+ 360)
(defconstant +square-size+ 64)
(defconstant +guide-height+ 160)

(defun swing (frame period from to)
  "FROM at frame 0, TO half a PERIOD of frames later, and back; a single float."
  (let ((phase (/ (- 1 (cos (/ (* 2 pi frame) period))) 2)))
    (float (+ from (* phase (- to from))) 1.0)))

(defun draw-rectangle (builder paint x y width height)
  (cffi:with-foreign-object (rect '(:struct ffi:impeller-rect))
    (fill-struct rect '(:struct ffi:impeller-rect)
                 :x (float x 1.0) :y (float y 1.0)
                 :width (float width 1.0) :height (float height 1.0))
    (ffi:impeller-display-list-builder-draw-rect builder rect paint)))

(defun draw-paragraph (builder paragraph x y)
  (cffi:with-foreign-object (point '(:struct ffi:impeller-point))
    (fill-struct point '(:struct ffi:impeller-point) :x (float x 1.0) :y (float y 1.0))
    (ffi:impeller-display-list-builder-draw-paragraph builder paragraph point)))

(defun make-animation-display-list (frame)
  "The picture number FRAME: the numbers in words, the red square on its way, the text at its
width, and a line where that width ends. The caller releases it."
  (let ((width (swing frame 180 +text-width+ 120)))
    (impeller:with-impeller-handles
        ((builder :display-list-builder
                  (ffi:impeller-display-list-builder-new (cffi:null-pointer)))
         (paint :paint (ffi:impeller-paint-new))
         (paragraph :paragraph (make-paragraph width))
         (caption :paragraph
                  (make-paragraph (float +text-width+ 1.0)
                                  :font-size 14.0
                                  :text (format nil "frame ~d of ~d, width ~d, ~d line~:p"
                                                (1+ frame) +frame-count+ (round width)
                                                (ffi:impeller-paragraph-get-line-count
                                                 paragraph)))))
      (set-paint-color paint 1.0 1.0 1.0)
      (ffi:impeller-display-list-builder-draw-paint builder paint)
      (draw-paragraph builder caption +text-x+ 2)
      (set-paint-color paint 0.85 0.1 0.1)
      (ffi:impeller-display-list-builder-save builder)
      (ffi:impeller-display-list-builder-translate builder (swing frame 360 60 340) 75.0)
      (ffi:impeller-display-list-builder-rotate builder (float (* 2 frame) 1.0))
      (draw-rectangle builder paint (- (/ +square-size+ 2)) (- (/ +square-size+ 2))
                      +square-size+ +square-size+)
      (ffi:impeller-display-list-builder-restore builder)
      (set-paint-color paint 0.6 0.6 0.6)
      (draw-rectangle builder paint (+ +text-x+ width) +text-y+ 1 +guide-height+)
      (draw-paragraph builder paragraph +text-x+ +text-y+)
      (ffi:impeller-display-list-builder-create-display-list-new builder))))

(defun write-pixels (pixels stream)
  "Append the octets of PIXELS, a (height width 4) array, to STREAM, row 0 first."
  (write-sequence (make-array (array-total-size pixels) :element-type '(unsigned-byte 8)
                                                        :displaced-to pixels)
                  stream))

(defun record-frames (stream)
  "Draw every frame into one framebuffer, read it back and append it to STREAM."
  (impeller:with-impeller-float-traps
    (impeller:with-impeller-handles
        ((context :context (impeller:make-opengl-es-context #'resolve)))
      (let ((framebuffer (impeller:make-framebuffer #'resolve +frame-width+ +frame-height+)))
        (unwind-protect
             (dotimes (frame +frame-count+)
               (impeller:with-impeller-handles
                   ((display-list :display-list (make-animation-display-list frame)))
                 (check (draw context (impeller:framebuffer-name framebuffer) display-list)
                        (format nil "frame ~d is drawn" frame)))
               (write-pixels (impeller:read-framebuffer framebuffer) stream))
          (check (impeller:destroy-framebuffer framebuffer) "the framebuffer is deleted"))))))

(defun record (path)
  "Write the animation to the file PATH as raw RGBA octets, frame after frame. An existing
file is replaced. Signals an error when a check failed."
  (setf *checks* 0 *mismatches* 0)
  (let ((start (get-internal-real-time)))
    (with-open-file (stream path :direction :output :if-exists :supersede
                                 :element-type '(unsigned-byte 8))
      (call-with-gl-window (lambda (window)
                             (declare (ignore window))
                             (record-frames stream)))
      (let ((octets (file-length stream)))
        (check (= octets (* +frame-count+ +frame-width+ +frame-height+ 4))
               "the file holds every frame")
        (out "recorded: ~d frames of ~d by ~d pixels, ~d per second, ~d octets of RGBA, in ~d ms"
             +frame-count+ +frame-width+ +frame-height+ +frames-per-second+ octets
             (milliseconds-since start)))))
  (unless (zerop *mismatches*)
    (error "~d of ~d checks failed." *mismatches* *checks*))
  (values))
