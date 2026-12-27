;;;; Wire 1.3 in the page (ui-flutter 0.12.0): a CONSTRAINED container that the run lays out.
;;;; The page has no solver. It says how large it and its nodes are, and ui-layout at the run
;;;; answers with rectangles.

(in-package #:harness-demos-ui-flutter)

;;; The program ----------------------------------------------------------------

(defclass tea-card ()
  ((title :initarg :title :reader tea-card-title))
  (:documentation "Three teas in a row, a text that wraps, a line under it and two buttons."))

(defparameter +about+
  "All three are leaves of one plant. White tea is only dried, green tea is heated soon after it is picked, and black tea is left to oxidise first, which makes it dark and strong.")

(defparameter +card-labels+
  (list "White" "Green" "Black" +about+ "Steep for three minutes" "Back" "Brew")
  "What the nodes of the card show, in tree order.")

(defparameter +card-constraints+
  (append (layout:row '("white" "green" "black") :gap 12 :within :self)
          '((= (layout:width "white") (layout:width "green"))
            (= (layout:width "green") (layout:width "black"))
            (= (layout:top "white") 0) (= (layout:top "green") 0) (= (layout:top "black") 0)
            (= (layout:left "about") 0) (= (layout:right "about") (layout:width :self))
            (= (layout:top "about") (+ (layout:bottom "white") 16))
            (= (layout:left "steep") 24)
            (= (layout:top "steep") (+ (layout:bottom "about") 12))
            (= (layout:right "brew") (layout:width :self))
            (= (layout:right "back") (- (layout:left "brew") 8))
            (= (layout:top "brew") (+ (layout:bottom "steep") 16))
            (= (layout:top "back") (layout:top "brew")))))

(defmethod ui:ui-init ((program tea-card)) nil)

(defmethod ui:ui-update ((program tea-card) model message)
  (declare (ignore message))
  model)

(defmethod ui:ui-view ((program tea-card) model)
  (declare (ignore model))
  (destructuring-bind (white green black about steep back brew) +card-labels+
    (ui:window
     (list (layout:constrained
            (list (ui:text white :key "white") (ui:text green :key "green")
                  (ui:text black :key "black") (ui:text about :key "about")
                  (ui:text steep :key "steep")
                  (ui:button back :key "back" :on-click :back)
                  (ui:button brew :key "brew" :on-click :brew))
            :key "card" :constraints +card-constraints+))
     :key "main" :title (tea-card-title program))))

;;; The page -------------------------------------------------------------------

(defstruct card-page
  "The page of a tea card, its run, and what the run said of places."
  browser run layouts view (messages 0))

(defun node-box (page label)
  "(left top width height) of the node that shows LABEL on PAGE, or NIL."
  (let ((box (browser:eval-js (card-page-browser page) (format nil "(() => {
  const r = [...document.querySelectorAll('flt-semantics-host flt-semantics')]
    .filter(e => (e.getAttribute('aria-label') || e.textContent).trim() === ~S)
    .map(e => e.getBoundingClientRect()).filter(r => r.width > 0)
    .sort((a, b) => a.width * a.height - b.width * b.height)[0];
  return r ? [r.left, r.top, r.width, r.height].map(Math.round) : null; })()"
                                                               label))))
    (when (vectorp box) (coerce box 'list))))

(defun call-with-card-page (build program solved-p title function)
  "Call FUNCTION with the CARD-PAGE of a tea card with TITLE in PROGRAM, a browser with no
window. Unless SOLVED-P the run solves nothing."
  (let* ((run (headless:make-headless-ui (make-instance 'tea-card :title title)))
         (page (make-card-page :run run))
         (endpoint nil))
    (flet ((lay-out (lost)
             (dolist (view lost)
               (layout:repeat-view-layouts (card-page-layouts page) view))
             (layout:update-view-layouts (card-page-layouts page)))
           (tell (view commit rectangles)
             (setf (card-page-view page) view)
             (incf (card-page-messages page))
             (wire:wire-send-layout endpoint view commit rectangles)))
      (setf (card-page-layouts page) (layout:make-view-layouts run #'tell)
            endpoint (if solved-p
                         (wire:make-wire-endpoint run :after-turn #'lay-out)
                         (wire:make-wire-endpoint run)))
      (unwind-protect
           (ufl:with-served-shell (served endpoint :build build)
             (browser:with-browser (browser :executable program)
               (setf (card-page-browser page) browser)
               (browser:navigate browser (ufl:served-shell-url served))
               (run-until "the page attaches" run '() (lambda () (attached-p run endpoint))
                          :timeout 60)
               (enable-semantics run browser)
               (run-until "the card" run '() (lambda () (node-box page "White")))
               (funcall function page)))
        (ui:ui-stop run)))))

(defun resize (page width)
  (browser:cdp-call (card-page-browser page) "Emulation.setDeviceMetricsOverride"
                    (list :width width :height 440 :device-scale-factor 1 :mobile nil)))

(defun card-rectangles (page)
  "What the run told PAGE of its places: (left top width height) of each label."
  (mapcar #'rest (layout:view-layouts-rectangles (card-page-layouts page) (card-page-view page))))

(defun as-told-p (page)
  "True when PAGE shows the texts where the run said, measured from the first one."
  (let ((told (card-rectangles page)))
    (flet ((from (origin box)
             (list (- (first box) (first origin)) (- (second box) (second origin)))))
      (and told
           (loop with origin = (node-box page (first +card-labels+))
                 for label in (subseq +card-labels+ 0 5)
                 for rectangle in told
                 for box = (node-box page label)
                 always (and box (equal (from origin box) (from (first told) rectangle))))))))

;;; The section ----------------------------------------------------------------

(defun short (label)
  (subseq label 0 (min 23 (length label))))

(defun demo-card (page)
  (out "(make-wire-endpoint run :after-turn ...) with (make-view-layouts run ...): the run solves.")
  (let ((heights '()))
    (dolist (width '(680 380 680))
      (let ((before (card-page-messages page)))
        (resize page width)
        (linger (card-page-run page) 2)
        (out "~%The page is ~D wide. (view-layouts-rectangles layouts view), left top width height:"
             width)
        (loop for label in +card-labels+
              for rectangle in (card-rectangles page)
              do (out "  ~24A~{~5D~}" (short label) rectangle))
        (when (check (as-told-p page) t "the page shows the texts there")
          (out "  The page shows the texts there."))
        (check (<= 1 (- (card-page-messages page) before) 4) t "few messages")
        (let ((messages (card-page-messages page)))
          (linger (card-page-run page) 1)
          (check (- (card-page-messages page) messages) 0 "messages in a quiet second")))
      (push (fourth (fourth (card-rectangles page))) heights))
    (check (> (second heights) (first heights)) t "narrow, the text is higher")
    (check (first heights) (third heights) "and as before when it is wide again")
    (out "~%The height of the text that wraps: ~{~D~^, ~}." (reverse heights))))

(defun demo-stack (page)
  (resize page 680)
  (linger (card-page-run page) 1)
  (let ((boxes (mapcar (lambda (label) (node-box page label)) (subseq +card-labels+ 0 5))))
    (out "~%The same program on a run that solves nothing, left and top in the page:")
    (loop for label in +card-labels+
          for box in boxes
          do (out "  ~24A~{~5D~}" (short label) (subseq box 0 2)))
    (check (and (apply #'= (mapcar #'first boxes)) (apply #'< (mapcar #'second boxes)))
           t "a stack")
    (check (card-page-messages page) 0 "messages of places")))

(defun demo-layout ()
  (let ((build (ufl:find-web-build))
        (program (browser:find-browser-executable)))
    (cond ((null build) (out "The page: not run, no web build."))
          ((null program) (out "The page in a browser: not run, no Chrome, Chromium or Edge found."))
          (t (call-with-card-page build program t "Tea" #'demo-card)
             (call-with-card-page build program nil "Tea" #'demo-stack)))))

;;; The film -------------------------------------------------------------------

(defun film-layout (frames &key (web-build ufl:*web-build*))
  "Write pictures of two pages, left-0001.png and right-0001.png and on in the directory
FRAMES, while both get narrower and wider: on the left the run lays the card out, on the
right it solves nothing. No window is opened."
  (let* ((ufl:*web-build* web-build)
         (build (ufl:find-web-build))
         (program (browser:find-browser-executable))
         (frames (uiop:ensure-directory-pathname frames))
         (count 0))
    (ensure-directories-exist frames)
    (labels ((picture (page side)
               (with-open-file (file (merge-pathnames (format nil "~A-~4,'0D.png" side count) frames)
                                     :direction :output :if-exists :supersede
                                     :element-type '(unsigned-byte 8))
                 (write-sequence (browser:screenshot (card-page-browser page)) file)))
             (film (left right width times)
               (resize left width)
               (resize right width)
               (linger (card-page-run left) 1/4)
               (linger (card-page-run right) 1/20)
               (loop repeat times
                     do (incf count)
                        (picture left "left")
                        (picture right "right"))))
      (call-with-card-page
       build program t "The run lays it out"
       (lambda (left)
         (call-with-card-page
          build program nil "No layout: a stack"
          (lambda (right)
            (film left right 700 1)
            (film left right 700 12)
            (loop for width from 692 downto 340 by 8 do (film left right width 1))
            (film left right 340 12)
            (loop for width from 348 to 700 by 8 do (film left right width 1))
            (film left right 700 8)
            (assert (as-told-p left))
            (out "FILM: ~D frames" count))))))))
