(in-package #:harness-demos-ui-impeller-canvas)

;;;; canvas-backend-impeller 0.1.0 (slice UI2, cl-stack#1237), by its exports only. What is
;;;; printed comes from the run and holds no time and no address, so two runs print the same.

(defparameter *white* (canvas:make-draw-color 255 255 255))
(defparameter *ink* (canvas:make-draw-color 24 24 27))
(defparameter *blue* (canvas:make-draw-color 61 99 221))

(defun checkout-p (name)
  "Whether the system NAME was loaded from a git checkout, not an installed package."
  (let ((git (merge-pathnames ".git" (asdf:system-source-directory name))))
    (and (or (uiop:file-exists-p git)
             (uiop:directory-exists-p (uiop:ensure-directory-pathname git)))
         t)))

(defun pixel (pixels x y)
  (loop for channel below 4 collect (aref pixels y x channel)))

(defun rounded (number)
  "NUMBER with two decimals, for printing."
  (format nil "~,2f" number))

(defun write-png (picture path)
  "Write PICTURE to PATH and read it back to compare."
  (with-open-file (stream path :direction :output :if-exists :supersede
                               :element-type '(unsigned-byte 8))
    (write-sequence (image:encode-image picture :png) stream))
  (check (equalp (image:image-pixels picture)
                 (image:image-pixels (image:convert-image (image:decode-image path) :rgba)))
         "the file decodes to the picture"))

;;; 1. The renderer -----------------------------------------------------------

(defun demo-renderer (renderer)
  (banner "1. A renderer on an OpenGL ES context of a hidden window")
  (dolist (name '("canvas-backend-impeller" "canvas-protocol" "cl-stack-impeller"
                  "cl-stack-sdl3" "image-protocol"))
    (out "~a ~a" name (asdf:component-version (asdf:find-system name))))
  (out "unsupported features: ~s" (canvas:renderer-unsupported-features renderer))
  (out "measurer capabilities: ~s"
       (canvas:measurer-capabilities (canvas:renderer-measurer renderer)))
  (out "resources: ~s" (backend:impeller-renderer-resources renderer)))

;;; 2. Text measured ----------------------------------------------------------

(defun demo-text (measurer)
  (banner "2. Text measured on the paragraph that is drawn")
  (let ((text "Hi 😀 мир, 日本")
        (style (canvas:make-text-style :size 20)))
    (canvas:with-text-layout (layout measurer text style 80)
      (out "~s, ~d characters, size 20, wrap width 80" text (length text))
      (out "width ~a, height ~a" (rounded (canvas:text-layout-width layout))
           (rounded (canvas:text-layout-height layout)))
      (dolist (line (canvas:text-layout-lines layout))
        (out "  line ~2d to ~2d, ~a wide, baseline ~a: ~s" (getf line :start) (getf line :end)
             (rounded (getf line :width)) (rounded (getf line :baseline))
             (subseq text (getf line :start) (getf line :end)))))
    (canvas:with-text-layout (layout measurer text style)
      (out "not wrapped, the character above U+FFFF is one index:")
      (loop for index from 2 to 5
            do (destructuring-bind (x y width height) (canvas:text-index-box layout index)
                 (declare (ignore y height))
                 (out "  index ~d ~s: x ~a, ~a wide (UTF-16 offset ~d)" index (char text index)
                      (rounded x) (rounded width)
                      (canvas:string-index-utf-16-offset text index))))
      (destructuring-bind (x y width height) (canvas:text-index-box layout 3)
        (multiple-value-bind (index far-half)
            (canvas:text-index-at layout (+ x (* 3/4 width)) (+ y (/ height 2)))
          (out "hit test in the right half of the emoji: index ~d, far half ~s" index far-half)
          (check (and (= index 3) far-half) "the hit test finds the emoji")))
      (multiple-value-bind (start end) (canvas:text-word-range layout 6)
        (out "the word at index 6: ~d to ~d, ~s" start end (subseq text start end))
        (check (equal "мир" (subseq text start end)) "the word is found by string indices"))))
  (canvas:with-text-layout (layout measurer "مرحبا" (canvas:make-text-style :size 20))
    (destructuring-bind ((x y width height) direction)
        (multiple-value-list (canvas:text-index-box layout 0))
      (declare (ignore y height))
      (out "Arabic: the first character is at the right end, x ~a of ~a, ~s" (rounded (+ x width))
           (rounded (canvas:text-layout-width layout)) direction)
      (check (eq direction :rtl) "Arabic is read from right to left"))))

;;; 3. A picture as data, and its pixels --------------------------------------

(defun demo-pixels (renderer)
  (banner "3. A draw list is data; its pixels read back")
  (let* ((picture (canvas:make-draw-list
                   (canvas:draw-rect 0 0 40 20 *white*)
                   (canvas:draw-save)
                   (canvas:draw-translate 4 4)
                   (canvas:draw-rect 0 0 12 12 *blue*)
                   (canvas:draw-restore)
                   (canvas:draw-rect 40 0 40 20 (canvas:make-draw-color 255 0 0 1/5))))
         (pixels (backend:render-draw-list-pixels renderer picture 80 40))
         (image (backend:render-draw-list-image renderer picture 80 40)))
    (dolist (operation picture)
      (out "  ~s" operation))
    (out "an array of ~{~d by ~d by ~d~}, row 0 at the top" (array-dimensions pixels))
    (loop for (x y expected what)
            in '((10 10 (61 99 221 255) "in the blue square")
                 (30 10 (255 255 255 255) "on the white")
                 (60 10 (51 0 0 51) "red at one fifth: premultiplied")
                 (60 30 (0 0 0 0) "below, where nothing is drawn"))
          do (out "  x ~2d, y ~2d: ~s ~a" x y (pixel pixels x y) what)
             (check (equal expected (pixel pixels x y)) what))
    (let ((straight (coerce (subseq (image:image-pixels image) (* 4 (+ 60 (* 10 80)))
                                    (* 4 (+ 61 (* 10 80))))
                            'list)))
      (out "  the same red in the image-protocol image: ~s, straight" straight)
      (check (equal '(255 0 0 51) straight) "an image has straight alpha"))))

;;; 4. A refusal --------------------------------------------------------------

(defun ink-count (pixels)
  (loop for y below (array-dimension pixels 0)
        sum (loop for x below (array-dimension pixels 1)
                  count (not (equal '(255 255 255 255) (pixel pixels x y))))))

(defun report-refusal (condition)
  (out "~s" (type-of condition))
  (out "  operation ~d, ~s, feature ~s" (canvas:unsupported-draw-operation-index condition)
       (first (canvas:unsupported-draw-operation-operation condition))
       (canvas:unsupported-draw-operation-feature condition))
  (out "  restarts: ~{~(~a~)~^, ~}"
       (loop for name in '(canvas:skip-operation canvas:use-placeholder)
             when (find-restart name condition) collect name)))

(defun demo-refusal (renderer)
  (banner "4. A dashed rounded rect is refused, and the restarts answer")
  (let ((picture (canvas:make-draw-list
                  (canvas:draw-rect 0 0 60 60 *white*)
                  (canvas:draw-rounded-rect 10 10 40 40 8
                                            (canvas:make-stroke-paint *ink* :width 3
                                                                            :dashes '(6 4)))))
        (framebuffer (impeller:make-framebuffer #'resolve 60 60)))
    (unwind-protect
         (flet ((draw (answer)
                  (let ((drawn (handler-bind ((canvas:unsupported-draw-operation answer))
                                 (canvas:render-draw-list renderer picture
                                                          (impeller:framebuffer-name framebuffer)
                                                          :width 60 :height 60))))
                    (out "  drawn: ~{~s~^~%         ~}" drawn)
                    (let ((ink (ink-count (impeller:read-framebuffer framebuffer))))
                      (out "  pixels that are not white: ~d" ink)
                      ink))))
           (handler-case (canvas:render-draw-list renderer picture
                                                  (impeller:framebuffer-name framebuffer)
                                                  :width 60 :height 60)
             (canvas:unsupported-draw-operation ()
               (out "nobody answers: the error reaches the caller"))
             (:no-error (drawn)
               (declare (ignore drawn))
               (check nil "the dashed rounded rect is refused")))
           (out "~%answered with skip-operation:")
           (check (zerop (draw (lambda (condition)
                                 (report-refusal condition)
                                 (invoke-restart 'canvas:skip-operation))))
                  "skipped, nothing but the white is drawn")
           (out "~%answered with use-placeholder, the outline of its box:")
           (check (plusp (draw (lambda (condition)
                                 (declare (ignore condition))
                                 (invoke-restart 'canvas:use-placeholder))))
                  "the placeholder is drawn"))
      (impeller:destroy-framebuffer framebuffer))))

;;; 5. Conformance ------------------------------------------------------------

(defun conformance-image (description)
  "The image a conformance case describes, as an image-protocol image."
  (let ((width (getf description :width))
        (pixels (getf description :pixels)))
    (make-picture width (getf description :height)
                  (lambda (x y) (values-list (nth (+ x (* y width)) pixels))))))

(defun demo-conformance (renderer)
  (banner "5. canvas-protocol's conformance, through this renderer")
  (let* ((measurer (canvas:renderer-measurer renderer))
         (cases (canvas:draw-conformance-cases :measurer measurer :image #'conformance-image))
         (draw-failures
           (canvas:run-draw-conformance
            (lambda (draw-list width height)
              (let ((pixels (backend:render-draw-list-pixels renderer draw-list width height)))
                (lambda (x y) (values-list (pixel pixels x y)))))
            :measurer measurer :image #'conformance-image :cases cases))
         (measurer-failures (canvas:run-measurer-conformance measurer)))
    (out "run-draw-conformance: ~d cases, ~d failures~@[ ~s~]" (length cases)
         (length draw-failures) draw-failures)
    (out "run-measurer-conformance: ~d texts, ~d failures~@[ ~s~]"
         (length (canvas:measurer-conformance-samples))
         (length measurer-failures) measurer-failures)
    (check (null draw-failures) "the renderer conforms")
    (check (null measurer-failures) "the measurer conforms")))

;;; 6. The picture ------------------------------------------------------------

(defun demo-picture (renderer directory)
  (banner "6. The eight scenes of the video as one picture")
  (let* ((sheet (contact-sheet (canvas:renderer-measurer renderer) 3/2))
         (picture (backend:render-draw-list-image renderer sheet 800 1200 :scale 2)))
    (out "one draw list of ~d operations of ~d kinds" (length sheet)
         (length (remove-duplicates (mapcar #'first sheet))))
    (write-png picture (merge-pathnames "frame.png" directory))
    (out "frame.png: ~d by ~d pixels" (image:image-width picture) (image:image-height picture)))
  (out "resources: ~s" (backend:impeller-renderer-resources renderer)))

;;; Entry point ---------------------------------------------------------------

(defun run-demos (&key (directory (asdf:system-source-directory
                                   "harness-demos-ui-impeller-canvas")))
  "Run every section; frame.png is written to DIRECTORY. -> true when no check failed."
  (setf *checks* 0 *mismatches* 0)
  (let ((*package* (find-package '#:common-lisp-user))
        (*print-pretty* nil)
        (released nil))
    (out "Systems from ~:[the installed packages~;unpublished git checkouts of ~:*~{~a~^ and ~}~]."
         (remove-if-not #'checkout-p '("canvas-backend-impeller" "canvas-protocol"
                                       "cl-stack-sdl3" "cl-stack-impeller")))
    (out "~a ~a, ~a" (lisp-implementation-type) (lisp-implementation-version) (software-type))
    (with-session (renderer)
      (demo-renderer renderer)
      (demo-text (canvas:renderer-measurer renderer))
      (demo-pixels renderer)
      (demo-refusal renderer)
      (demo-conformance renderer)
      (demo-picture renderer directory)
      (setf released renderer))
    (banner "7. Released")
    (out "resources: ~s" (backend:impeller-renderer-resources released))
    (handler-case (backend:render-draw-list-pixels released '() 8 8)
      (backend:impeller-object-released (condition)
        (out "drawing with it now: ~s" (type-of condition)))
      (:no-error (pixels)
        (declare (ignore pixels))
        (check nil "a released renderer refuses to draw")))
    (banner "Summary")
    (out "~d checks, ~d mismatches" *checks* *mismatches*)
    (zerop *mismatches*)))

(defun main ()
  "RUN-DEMOS. Returns normally when every check held, and signals an error otherwise."
  (run-demos)
  (stop-on-mismatch)
  (values))
