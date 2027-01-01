(in-package #:web-worker-canvas)

;;; The application: a chart that Lisp draws on a canvas of the page. It names the facade,
;;; canvas-protocol and its backend for an HTML canvas; no browser API and no Lisp
;;; implementation.

(defvar *renderer* nil)

(defun renderer ()
  (or *renderer* (setf *renderer* (html:make-html-renderer))))

(defun measurer ()
  (canvas:renderer-measurer (renderer)))

;;; ---- the chart

(defvar *view* (list :canvas "main" :width 640 :height 360 :scale 1 :points 24 :phase 0 :scheme :light)
  "What is shown: the canvas, its size in units, the pixels a unit, and the data.")

(defun wave (points phase shift)
  "POINTS points of a wave, as rationals: the same picture on every Lisp."
  (loop for i from 0 below points
        for angle = (+ phase shift (* i (/ (* 2 pi) (max 1 (1- points)))))
        collect (cons i (/ (round (* 1000 (+ 50 (* 40 (sin angle))))) 1000))))

(defun chart (&key width height points phase &allow-other-keys)
  (canvas:make-chart :line
                     :series (list (canvas:make-series "Supply" (wave points phase 0))
                                   (canvas:make-series "Demand" (wave points phase 2) :mark :area)
                                   (canvas:make-series "Stock" (wave points (* 2 phase) 4) :mark :step))
                     :x-axis (canvas:make-axis :label "Hour")
                     :y-axis (canvas:make-axis :label "MW" :min 0 :max 100)
                     :title "Drawn by Lisp in a web worker"
                     :width width :height height))

(defun chart-draw-list ()
  (canvas:make-draw-list
   (canvas:draw-rect 0 0 (getf *view* :width) (getf *view* :height)
                     (if (eq :dark (getf *view* :scheme))
                         (canvas:make-draw-color 13 17 23)
                         (canvas:make-draw-color 255 255 255)))
   (canvas:chart-draw-list (apply #'chart *view*) :measurer (measurer) :scheme (getf *view* :scheme))))

(defun draw ()
  "Draw the chart, on as many pixels as the view has. -> the number of operations"
  (destructuring-bind (&key ((:canvas name)) width height scale &allow-other-keys) *view*
    (let ((pixels-wide (max 1 (round (* width scale))))
          (pixels-high (max 1 (round (* height scale))))
          (now (html:canvas-info name)))
      (unless (and (= pixels-wide (getf now :width)) (= pixels-high (getf now :height)))
        (html:resize-canvas name pixels-wide pixels-high))
      (length (canvas:render-draw-list (renderer) (chart-draw-list) name :scale scale)))))

(defun update-view (arguments)
  "Take what ARGUMENTS, a JSON object, says about the view."
  (loop for (key name) in '((:canvas "canvas") (:width "width") (:height "height") (:scale "scale")
                            (:points "points") (:phase "phase"))
        do (multiple-value-bind (value found) (gethash name arguments)
             (when found (setf (getf *view* key) value))))
  (multiple-value-bind (scheme found) (gethash "scheme" arguments)
    (when found
      (setf (getf *view* :scheme) (if (equal scheme "dark") :dark :light)))))

;; The page calls this when it starts, when its size or its pixel ratio changes, and for new data.
(bridge:define-operation "show" (arguments)
  (update-view arguments)
  (draw))

;; The stages of a picture one by one, so that the page can time them.
(bridge:define-operation "stage" (arguments)
  (update-view arguments)
  (let ((stage (gethash "stage" arguments)))
    (cond ((equal stage "build") (length (chart-draw-list)))
          ((equal stage "encode") (length (html:encode-draw-list (renderer) (chart-draw-list))))
          ((equal stage "json")
           (length (json-protocol:encode (html:encode-draw-list (renderer) (chart-draw-list)))))
          (t (draw)))))

;;; ---- animation: a frame of the browser is a later message

(defvar *frame* nil "The pending call of the next frame, or NIL.")
(defvar *frames* 0)

(defun next-frame ()
  (setf *frame*
        (html:request-frame
         (lambda (time)
           (declare (ignore time))
           (setf *frame* nil)
           (incf *frames*)
           (setf (getf *view* :phase) (* *frames* 1/20))
           (draw)
           (bridge:js-call "page.post" (html-object "frame" *frames*))
           (next-frame)))))

(defun html-object (&rest keys-and-values)
  (let ((object (make-hash-table :test 'equal)))
    (loop for (key value) on keys-and-values by #'cddr
          do (setf (gethash key object) value))
    object))

(bridge:define-operation "animate" (arguments)
  (let ((on (gethash "on" arguments)))
    (cond ((and on (null *frame*)) (next-frame))
          ((and (not on) *frame*)
           (bridge:cancel-js-call *frame*)
           (setf *frame* nil)))
    *frames*))

;;; ---- what the tests ask

;; The lines of a text as Lisp laid them out, for the page to compare with its own measure.
(bridge:define-operation "layout" (arguments)
  (let* ((string (gethash "text" arguments))
         (style (canvas:make-text-style :size (gethash "size" arguments)
                                        :families (coerce (gethash "families" arguments) 'list)
                                        :weight (gethash "weight" arguments 400)))
         (width (let ((width (gethash "width" arguments :null)))
                  (if (eq width :null) nil width))))
    (canvas:with-text-layout (layout (measurer) string style width)
      (html-object "font" (html:font-css style)
                   "width" (canvas:text-layout-width layout)
                   "height" (canvas:text-layout-height layout)
                   "baseline" (canvas:text-layout-baseline layout)
                   "lines" (map 'vector
                                (lambda (line)
                                  (destructuring-bind (&key start end x y width &allow-other-keys) line
                                    (html-object "text" (string-right-trim '(#\Space #\Newline) (subseq string start end))
                                                 "x" x "y" y "width" width)))
                                (canvas:text-layout-lines layout))))))

;; Draw a text at (X, Y) on a white canvas; the page reads the pixels back.
(bridge:define-operation "text" (arguments)
  (let ((style (canvas:make-text-style :size (gethash "size" arguments)
                                       :families (coerce (gethash "families" arguments) 'list)
                                       :weight (gethash "weight" arguments 400)))
        (name (gethash "canvas" arguments)))
    (destructuring-bind (&key width height &allow-other-keys) (html:canvas-info name)
      (canvas:render-draw-list
       (renderer)
       (canvas:make-draw-list
        (canvas:draw-rect 0 0 width height (canvas:make-draw-color 255 255 255))
        (canvas:draw-text (gethash "text" arguments) (gethash "x" arguments) (gethash "y" arguments) style))
       name :scale (gethash "scale" arguments 1)))
    t))

;; canvas-protocol's conformance cases FROM to TO on the canvas, judged here: the failures.
(defvar *case-images* 0)

(defun conformance-cases ()
  (canvas:draw-conformance-cases
   :measurer (measurer)
   :image (lambda (description)
            (destructuring-bind (&key width height pixels) description
              (html:make-html-image (format nil "case-~D" (incf *case-images*)) width height pixels)))))

(bridge:define-operation "conformance" (arguments)
  (let* ((name (gethash "canvas" arguments))
         (cases (conformance-cases))
         (from (gethash "from" arguments 0))
         (to (min (length cases) (gethash "to" arguments (length cases))))
         (chosen (subseq cases from to))
         (failures
           (canvas:run-draw-conformance
            (lambda (draw-list width height)
              (html:resize-canvas name width height)
              (canvas:render-draw-list (renderer) draw-list name)
              (let ((pixels (html:canvas-pixels name)))
                (lambda (x y)
                  (let ((i (* 4 (+ x (* y width)))))
                    (values (aref pixels i) (aref pixels (+ i 1))
                            (aref pixels (+ i 2)) (aref pixels (+ i 3)))))))
            :measurer (measurer) :cases chosen)))
    (html-object "cases" (length cases)
                 "names" (map 'vector (lambda (case) (string-downcase (getf case :name))) chosen)
                 "failures" (map 'vector (lambda (failure) (format nil "~(~S~)" failure)) failures))))

;; What canvas-protocol does with no canvas: a chart's draw list, a frozen page, the judge.
(bridge:define-operation "protocol" (arguments)
  (declare (ignore arguments))
  (let* ((list (canvas:chart-draw-list (chart :width 640 :height 360 :points 12 :phase 0)
                                       :measurer (measurer)))
         (recorder (canvas:make-recording-renderer :measurer (measurer))))
    (canvas:render-draw-list recorder list nil)
    (html-object "operations" (length list)
                 "valid" (and (canvas:validate-draw-list list) t)
                 "recorded" (length (canvas:recording-renderer-operations recorder))
                 "bounds" (map 'vector (lambda (n) (float n 1d0))
                               (canvas:draw-list-bounds list :measurer (measurer)))
                 "frozen" (length (canvas:freeze (lambda () (canvas:card (list (canvas:badge "ok")) :title "Card"))
                                                 :title "Frozen")))))

;; canvas-protocol's own measurer, which needs no browser but needs the grapheme clusters of
;; the image's Unicode backend: the width of a text, or the condition's name.
(bridge:define-operation "fixed" (arguments)
  (handler-case
      (canvas:with-text-layout (layout (canvas:make-fixed-measurer) (gethash "text" arguments)
                                       (canvas:make-text-style :size 10))
        (html-object "width" (canvas:text-layout-width layout)))
    (error (condition)
      (html-object "refused" (string (type-of condition)) "message" (princ-to-string condition)))))

;; A failure on purpose: a text from right to left. With "restart" the placeholder is drawn.
(bridge:define-operation "refused" (arguments)
  (let ((list (canvas:make-draw-list
               (canvas:draw-rect 0 0 10 10 (canvas:make-draw-color 0 0 0))
               (canvas:draw-text "שלום" 10 10 (canvas:make-text-style :direction :rtl)))))
    (if (gethash "restart" arguments)
        (handler-bind ((canvas:unsupported-draw-operation #'canvas:skip-operation))
          (length (canvas:render-draw-list (renderer) list (gethash "canvas" arguments) :clear nil)))
        (canvas:render-draw-list (renderer) list (gethash "canvas" arguments)))))

;; N calls of JavaScript that do next to nothing: what one call costs.
(bridge:define-operation "calls" (arguments)
  (let ((name (gethash "canvas" arguments)))
    (dotimes (i (gethash "n" arguments))
      (html:canvas-info name))
    t))

;; Pixels both ways. "picture" makes one in Lisp, "image" gives it to JavaScript, "photo"
;; draws it, "read-back" gets the pixels of a canvas. Each is a message of its own, so the
;; page can time the crossing alone.
(defvar *picture* nil "(width height pixels), a pixel being (red green blue alpha).")

(bridge:define-operation "picture" (arguments)
  (let ((width (gethash "width" arguments))
        (height (gethash "height" arguments)))
    (setf *picture*
          (list width height
                (coerce (loop for y below height
                              nconc (loop for x below width
                                          collect (list (mod x 256) (mod y 256) (mod (logxor x y) 256) 255)))
                        'vector)))
    t))

(bridge:define-operation "image" (arguments)
  (destructuring-bind (width height pixels) *picture*
    (html:html-image-name (html:make-html-image (gethash "name" arguments) width height pixels))))

(bridge:define-operation "photo" (arguments)
  (destructuring-bind (width height pixels) *picture*
    (let ((name (gethash "canvas" arguments))
          (image (html:make-html-image "photo" width height pixels)))
      (html:resize-canvas name (gethash "width" arguments) (gethash "height" arguments))
      (canvas:render-draw-list (renderer) (canvas:make-draw-list (canvas:draw-image image 0 0 width height)) name)
      (html:release-html-image image)
      ;; what comes back is what went out
      (let ((octets (html:canvas-pixels name :width width :height height))
            (at -1))
        (every (lambda (pixel) (every (lambda (channel) (= channel (aref octets (incf at)))) pixel)) pixels)))))

(bridge:define-operation "read-back" (arguments)
  (length (html:canvas-pixels (gethash "canvas" arguments))))

;; A font file as a family; the page hears in a later message whether it came.
(bridge:define-operation "font" (arguments)
  (html:load-font (gethash "family" arguments) (gethash "url" arguments)
                  (lambda (family)
                    (html:clear-measurer-cache (measurer))
                    (bridge:js-call "page.post" (html-object "font" family)))
                  :error-callback (lambda (condition)
                                    (bridge:js-call "page.post"
                                                    (html-object "fontError" (princ-to-string condition)))))
  t)

(defun start (config-file)
  "Once, when the world starts. JavaScript calls functions of one string that return a string."
  (worker:start-app config-file)
  "started")

(defun entry (text)
  "What JavaScript calls for each message: text in, text out."
  (worker:serve-message text))
