;;;; cl-stack-sdl3 3.4.22.0 and cl-stack-impeller 1.4.0.0 (slice UI1 of the
;;;; self-drawn Impeller backend, cl-stack#1201): text with no window, one frame
;;;; drawn, read back, saved and presented, and a wake from a second thread.
;;;; Every SDL, GL and Impeller call but PUSH-USER-EVENT is made on the thread
;;;; that calls RUN-DEMOS, with float traps masked.

(in-package #:harness-demos-ui-impeller-frame)

;;; Bookkeeping ------------------------------------------------------------

(defvar *checks* 0 "Results compared with what they should be.")
(defvar *mismatches* 0 "Results that were not what they should be.")

(defun out (control &rest args)
  (format t "~?~%" control args)
  (finish-output))

(defun banner (title)
  (out "~%== ~a ==" title))

(defun check (true label)
  "Count one self-check; print it only when it fails. Returns TRUE."
  (incf *checks*)
  (unless true
    (incf *mismatches*)
    (out "  MISMATCH: ~a" label))
  true)

(defun milliseconds-since (start)
  (round (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second))

(defun checkout-p (name)
  "Whether the system NAME was loaded from a git checkout, not an installed package."
  (let ((git (merge-pathnames ".git" (asdf:system-source-directory name))))
    (and (or (uiop:file-exists-p git)
             (uiop:directory-exists-p (uiop:ensure-directory-pathname git)))
         t)))

;;; 1. The libraries -------------------------------------------------------

(defun demo-libraries ()
  (banner "1. Two native libraries, loaded by ASDF load")
  (flet ((library (system path version platform)
           (out "~a ~a: ~a, library version ~a, ~a"
                system (asdf:component-version (asdf:find-system system))
                (file-namestring path) version platform)))
    (library "cl-stack-sdl3" (sdl3:sdl3-library-path) (sdl3:check-sdl3-version)
             (sdl3:sdl3-platform))
    (library "cl-stack-impeller" (impeller:impeller-library-path)
             (impeller:check-impeller-version) (impeller:impeller-platform)))
  (check (equal (sdl3:sdl3-platform) (impeller:impeller-platform))
         "both packages name the same platform"))

;;; 2. Text ----------------------------------------------------------------

(defparameter *text* "Impeller from SBCL — Привет, 日本語, مرحبا")
(defparameter *font-size* 24.0)

(defun fill-struct (pointer type &rest names-and-values)
  "Store each value in the slot of that name of the foreign TYPE at POINTER. -> POINTER."
  (loop for (name value) on names-and-values by #'cddr
        do (setf (cffi:foreign-slot-value pointer type name) value))
  pointer)

(defun set-paint-color (paint red green blue)
  (cffi:with-foreign-object (color '(:struct ffi:impeller-color))
    (ffi:impeller-paint-set-color
     paint (fill-struct color '(:struct ffi:impeller-color)
                        :red red :green green :blue blue :alpha 1.0
                        :color-space ffi:+impeller-color-space-srgb+))))

(defun make-paragraph (width &key (text *text*) (font-size *font-size*))
  "TEXT in black, laid out at WIDTH. The caller releases it."
  (impeller:with-impeller-handles
      ((typography :typography-context (ffi:impeller-typography-context-new))
       (style :paragraph-style (ffi:impeller-paragraph-style-new))
       (paint :paint (ffi:impeller-paint-new))
       (builder :paragraph-builder (ffi:impeller-paragraph-builder-new typography)))
    (set-paint-color paint 0.0 0.0 0.0)
    (ffi:impeller-paragraph-style-set-foreground style paint)
    (ffi:impeller-paragraph-style-set-font-size style font-size)
    (ffi:impeller-paragraph-builder-push-style builder style)
    (cffi:with-foreign-string ((octets size) text :encoding :utf-8 :null-terminated-p nil)
      (ffi:impeller-paragraph-builder-add-text builder octets size))
    (ffi:impeller-paragraph-builder-build-paragraph-new builder width)))

(defun demo-text ()
  (banner "2. A paragraph laid out with no window and no graphics context")
  (out "text: ~s, font size ~a" *text* *font-size*)
  (impeller:with-impeller-float-traps
    (impeller:with-impeller-handles ((wide :paragraph (make-paragraph 2000.0))
                                     (narrow :paragraph (make-paragraph 120.0)))
      (flet ((show (paragraph width)
               (let ((height (ffi:impeller-paragraph-get-height paragraph))
                     (lines (ffi:impeller-paragraph-get-line-count paragraph)))
                 (out "width ~4d: height ~a, ~d line~:p" width height lines)
                 (values lines height))))
        (multiple-value-bind (wide-lines wide-height) (show wide 2000)
          (multiple-value-bind (narrow-lines narrow-height) (show narrow 120)
            (check (= 1 wide-lines) "one line at the wide width")
            (check (< 1 narrow-lines) "several lines at the narrow width")
            (check (< wide-height narrow-height) "more lines are higher")))))))

;;; 3. A hidden window with an OpenGL ES 3.0 context -----------------------

(defconstant +gl-version+ #x1F02)
(defconstant +frame-width+ 400)
(defconstant +frame-height+ 300)

(defun resolve (name)
  "The address of the GL function NAME, for the current context."
  (sdl:sdl-gl-get-proc-address name))

(defun gl-version ()
  (cffi:foreign-funcall-pointer (resolve "glGetString") () :unsigned-int +gl-version+ :string))

(defun sdl-check (value function)
  "VALUE, unless it is SDL's false or NULL: then an error with SDL's message."
  (if (or (null value) (and (cffi:pointerp value) (cffi:null-pointer-p value)))
      (error "~a: ~a" function (sdl:sdl-get-error))
      value))

(defun call-with-gl-window (function)
  "Call FUNCTION with a hidden SDL window whose OpenGL ES 3.0 context is current.
The context goes first, then the window, then SDL, whatever way FUNCTION ends."
  (sdl3:with-sdl3-float-traps
    (sdl3:open-sdl3 :subsystems '(:video :events))
    (unwind-protect
         (progn
           (sdl:sdl-gl-reset-attributes)
           (loop for (attribute value)
                   in `((,sdl:+sdl-gl-context-profile-mask+ ,sdl:+sdl-gl-context-profile-es+)
                        (,sdl:+sdl-gl-context-major-version+ 3)
                        (,sdl:+sdl-gl-context-minor-version+ 0)
                        (,sdl:+sdl-gl-stencil-size+ 8))
                 do (sdl-check (sdl:sdl-gl-set-attribute attribute value) "SDL_GL_SetAttribute"))
           (let ((window (sdl-check (sdl:sdl-create-window
                                     "ui-impeller-frame" +frame-width+ +frame-height+
                                     (logior sdl:+sdl-window-hidden+ sdl:+sdl-window-opengl+))
                                    "SDL_CreateWindow")))
             (unwind-protect
                  (let ((gl (sdl-check (sdl:sdl-gl-create-context window) "SDL_GL_CreateContext")))
                    (unwind-protect
                         (progn
                           (sdl-check (sdl:sdl-gl-make-current window gl) "SDL_GL_MakeCurrent")
                           (funcall function window))
                      (check (sdl:sdl-gl-destroy-context gl) "the GL context is destroyed")
                      (out "released: the GL context")))
               (sdl:sdl-destroy-window window)
               (out "released: the window"))))
      (out "SDL closed: ~s" (check (sdl3:close-sdl3) "SDL was open and is closed")))))

;;; 4. The frame -----------------------------------------------------------

(defparameter *rectangle* '(10 10 100 100) "x, y, width and height of the red rectangle.")
(defconstant +text-x+ 10)
(defconstant +text-y+ 130)
(defconstant +text-width+ 380)

(defun make-frame-display-list (paragraph)
  "A white fill, the red rectangle and PARAGRAPH. The caller releases it."
  (impeller:with-impeller-handles
      ((builder :display-list-builder
                (ffi:impeller-display-list-builder-new (cffi:null-pointer)))
       (paint :paint (ffi:impeller-paint-new)))
    (set-paint-color paint 1.0 1.0 1.0)
    (ffi:impeller-display-list-builder-draw-paint builder paint)
    (set-paint-color paint 0.85 0.1 0.1)
    (cffi:with-foreign-objects ((rect '(:struct ffi:impeller-rect))
                                (point '(:struct ffi:impeller-point)))
      (destructuring-bind (x y width height) *rectangle*
        (fill-struct rect '(:struct ffi:impeller-rect)
                     :x (float x 1.0) :y (float y 1.0)
                     :width (float width 1.0) :height (float height 1.0)))
      (ffi:impeller-display-list-builder-draw-rect builder rect paint)
      (fill-struct point '(:struct ffi:impeller-point)
                   :x (float +text-x+ 1.0) :y (float +text-y+ 1.0))
      (ffi:impeller-display-list-builder-draw-paragraph builder paragraph point))
    (ffi:impeller-display-list-builder-create-display-list-new builder)))

(defun draw (context framebuffer-name display-list)
  "Draw DISPLAY-LIST into the GL framebuffer FRAMEBUFFER-NAME (0 is the window's). -> true when drawn."
  (cffi:with-foreign-object (size '(:struct ffi:impeller-i-size))
    (fill-struct size '(:struct ffi:impeller-i-size)
                 :width +frame-width+ :height +frame-height+)
    (impeller:with-impeller-handles
        ((surface :surface (ffi:impeller-surface-create-wrapped-fbo-new
                            context framebuffer-name
                            ffi:+impeller-pixel-format-rgba8888+ size)))
      (ffi:impeller-surface-draw-display-list surface display-list))))

(defun pixel (pixels row column)
  "The red, green, blue and alpha octets of one pixel."
  (loop for channel below 4 collect (aref pixels row column channel)))

(defun red-p (pixel)
  (destructuring-bind (red green blue alpha) pixel
    (declare (ignore alpha))
    (and (> red 180) (< green 80) (< blue 80))))

(defun white-p (pixel)
  (equal pixel '(255 255 255 255)))

(defun count-pixels (predicate pixels &key (x 0) (y 0)
                                        (width (array-dimension pixels 1))
                                        (height (array-dimension pixels 0)))
  "How many pixels of the box satisfy PREDICATE."
  (loop for row from y below (+ y height)
        sum (loop for column from x below (+ x width)
                  count (funcall predicate (pixel pixels row column)))))

(defun report-pixels (pixels text-height)
  (destructuring-bind (x y width height) *rectangle*
    (let* ((row (+ y (floor height 2)))
           (column (+ x (floor width 2)))
           (centre (pixel pixels row column))
           (corner (pixel pixels 0 0))
           (red (count-pixels #'red-p pixels))
           (text (count-pixels (complement #'white-p) pixels
                               :x +text-x+ :y +text-y+ :width +text-width+ :height text-height)))
      (out "read back: ~d by ~d pixels, row 0 at the top"
           (array-dimension pixels 1) (array-dimension pixels 0))
      (out "pixel at row ~d, column ~d (centre of the rectangle): ~s" row column centre)
      (out "pixel at row 0, column 0 (corner): ~s" corner)
      (out "red pixels: ~d (the rectangle is ~d by ~d)" red width height)
      (out "non-white pixels in the paragraph's box (~d by ~d at ~d, ~d): ~d"
           +text-width+ text-height +text-x+ +text-y+ text)
      (check (every (lambda (value expected) (<= (abs (- value expected)) 1))
                    centre '(217 25 25 255))
             "the centre is 0.85 0.1 0.1")
      (check (white-p corner) "the corner is white")
      (check (= red (* width height)) "the rectangle's pixels are red, and no others")
      (check (plusp text) "the text left pixels"))))

;;; 6. The picture as a file -----------------------------------------------

(defun write-png (pixels path)
  "PIXELS, a (height width 4) octet array, as the PNG file PATH. -> its size in octets."
  (let* ((flat (make-array (array-total-size pixels) :element-type '(unsigned-byte 8)))
         (picture (progn
                    (replace flat (make-array (array-total-size pixels)
                                              :element-type '(unsigned-byte 8)
                                              :displaced-to pixels))
                    (image:make-image :width (array-dimension pixels 1)
                                      :height (array-dimension pixels 0)
                                      :format :rgba :pixels flat)))
         (octets (image:encode-image picture :png)))
    (with-open-file (stream path :direction :output :if-exists :supersede
                                 :element-type '(unsigned-byte 8))
      (write-sequence octets stream))
    (check (equalp flat (image:image-pixels
                         (image:convert-image (image:decode-image path) :rgba)))
           "the file decodes to the pixels read back")
    (length octets)))

(defun demo-frame (directory)
  "Sections 3 to 6: one window, one frame."
  (banner "3. A hidden SDL window with an OpenGL ES 3.0 context")
  (let ((start (get-internal-real-time))
        (pixels nil))
    (call-with-gl-window
     (lambda (window)
       (let ((version (gl-version)))
         (out "SDL video driver: ~a" (sdl:sdl-get-current-video-driver))
         (out "GL_VERSION: ~a" version)
         (check (search "OpenGL ES" version) "the context is OpenGL ES"))
       (banner "4. One frame drawn by Impeller into an owned framebuffer")
       (impeller:with-impeller-float-traps
         (impeller:with-impeller-handles
             ((context :context (impeller:make-opengl-es-context #'resolve))
              (paragraph :paragraph (make-paragraph (float +text-width+ 1.0)))
              (display-list :display-list (make-frame-display-list paragraph)))
           (let ((framebuffer (impeller:make-framebuffer #'resolve +frame-width+ +frame-height+)))
             (unwind-protect
                  (progn
                    (check (draw context (impeller:framebuffer-name framebuffer) display-list)
                           "the display list is drawn into the framebuffer")
                    (setf pixels (impeller:read-framebuffer framebuffer))
                    (let ((milliseconds (milliseconds-since start)))
                      (report-pixels pixels
                                     (ceiling (ffi:impeller-paragraph-get-height paragraph)))
                      (out "from the start of SDL to the pixels: ~d ms" milliseconds))
                    (banner "5. The same display list presented, then everything released")
                    (impeller:unbind-framebuffer framebuffer)
                    (out "drawn to the window's framebuffer: ~s"
                         (check (draw context 0 display-list) "drawn to the window"))
                    (out "swapped: ~s"
                         (check (sdl:sdl-gl-swap-window window) "the window's buffers are swapped")))
               (out "released: the framebuffer ~s"
                    (check (impeller:destroy-framebuffer framebuffer) "the framebuffer is deleted"))))))
       (out "released: the display list, the paragraph, the Impeller context")))
    (banner "6. The picture as a PNG file (image-protocol, image-backend-lisp)")
    (let ((path (merge-pathnames "frame.png" directory)))
      (out "~a: ~d octets" (file-namestring path) (write-png pixels path)))))

;;; 7. A wake from a second thread -----------------------------------------

(defun wait-for-user-event (timeout-ms)
  "The next :USER event; the others are dropped. NIL when none comes in time."
  (loop for event = (sdl3:wait-event timeout-ms)
        when (or (null event) (eq :user (getf event :type)))
          return event))

(defun demo-wake ()
  (banner "7. The event loop woken from a second thread")
  (sdl3:open-sdl3 :subsystems '(:events))
  (unwind-protect
       (let* ((poster (bt:make-thread (lambda ()
                                        (sleep 0.2)
                                        (list (sdl3:sdl3-main-thread-p)
                                              (sdl3:push-user-event :code 42)))
                                      :name "ui-impeller-frame poster"))
              (event (wait-for-user-event 10000))
              (posted (bt:join-thread poster)))
         (out "on the second thread: sdl3-main-thread-p ~s, push-user-event ~s"
              (first posted) (second posted))
         (out "wait-event on the first thread: ~s" event)
         (check (eql 42 (getf event :code)) "the event that was pushed came")
         (check (null (first posted)) "the second thread is not SDL's"))
    (out "SDL closed: ~s" (check (sdl3:close-sdl3) "SDL was open and is closed"))))

;;; Entry point ------------------------------------------------------------

(defun run-demos (&key (directory (asdf:system-source-directory "harness-demos-ui-impeller-frame")))
  "Run every section; frame.png is written to DIRECTORY. -> true when no check failed."
  (setf *checks* 0 *mismatches* 0)
  (let ((*package* (find-package '#:common-lisp-user))
        (checkouts (remove-if-not #'checkout-p '("cl-stack-sdl3" "cl-stack-impeller"))))
    (out "Systems from ~:[the installed packages~;unpublished git checkouts of ~:*~{~a~^ and ~}~]."
         checkouts)
    (out "~a ~a, ~a ~a" (lisp-implementation-type) (lisp-implementation-version)
         (software-type) (software-version))
    (demo-libraries)
    (demo-text)
    (demo-frame directory)
    (demo-wake)
    (banner "Summary")
    (out "~d checks, ~d mismatches" *checks* *mismatches*)
    (zerop *mismatches*)))

(defun main ()
  "RUN-DEMOS. Returns normally when every check held, and signals an error otherwise."
  (unless (run-demos)
    (error "~d of ~d checks failed." *mismatches* *checks*))
  (values))
