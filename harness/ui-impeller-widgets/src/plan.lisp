(in-package #:harness-demos-ui-impeller-widgets)

;;; The floor plan in the application: a tree of boxes laid out by ui-layout, painted into an
;;; image that the window shows. The program names the image, "plan/dock-a/3"; the backend's
;;; :IMAGES function, PLAN-IMAGE, answers the picture.

(defconstant +plan-width+ 200)
(defconstant +plan-height+ 130)
(defconstant +plan-pixels+ 2 "Pixels a unit.")

(defparameter *places*
  '(("dock-a" "Dock A" 6) ("dock-b" "Dock B" 4) ("yard" "Yard" 3) ("cold" "Cold store" 8))
  "(KEY LABEL BAYS) of each hall.")

(defun place-label (key) (second (assoc key *places* :test #'equal)))
(defun place-bays (key) (third (assoc key *places* :test #'equal)))

(defun row-box (key bays)
  "BAYS, keys, side by side: as wide as each other and as high as the row."
  (layout:box key
              :constraints (append (layout:stack-constraints bays :direction :horizontal :gap 4
                                                                  :fill (first bays))
                                   (loop for (bay next) on bays
                                         while next
                                         collect `(= (width ,bay) (width ,next))))
              :children (loop for bay in bays
                              collect (layout:box bay :content '(:min-width 18 :min-height 20)))))

(defun hall-box (bays)
  "A hall as data: a row of bays, an aisle, a row of bays. The rows share the height."
  (let* ((keys (loop for bay from 1 to bays collect (format nil "bay ~d" bay)))
         (half (ceiling bays 2)))
    (layout:box "hall"
                :constraints (append (layout:stack-constraints '("upper" "aisle" "lower")
                                                               :gap 6 :padding 10 :fill "lower")
                                     '((= (height "upper") (height "lower"))))
                :children (list (row-box "upper" (subseq keys 0 half))
                                (layout:box "aisle" :content '(:natural-height 16))
                                (row-box "lower" (nthcdr half keys))))))

(defun hall-tree (bays width height &optional (grid (/ +plan-pixels+)))
  "The hall laid out in WIDTH by HEIGHT, every edge on a whole pixel."
  (let ((tree (layout:make-layout-tree (hall-box bays) :width width :height height :grid grid)))
    (layout:update-layout-tree tree)
    tree))

(defun paint-rectangle (octets rectangle colour)
  (destructuring-bind (left top width height)
      (mapcar (lambda (unit) (round (* unit +plan-pixels+))) rectangle)
    (loop for y from top below (+ top height)
          do (loop for x from left below (+ left width)
                   for at = (* 4 (+ x (* y +plan-width+ +plan-pixels+)))
                   do (replace octets colour :start1 at)
                      (setf (aref octets (+ at 3)) 255)))))

(defun paint-plan (place bay)
  "The picture of the hall PLACE with its bay number BAY, or none, marked."
  (let* ((tree (hall-tree (place-bays place) +plan-width+ +plan-height+))
         (octets (make-array (* 4 +plan-width+ +plan-height+ +plan-pixels+ +plan-pixels+)
                             :element-type '(unsigned-byte 8) :initial-element 0))
         (marked (format nil "bay ~d" bay)))
    (loop for (path . rectangle) in (layout:layout-tree-rectangles tree)
          for key = (car (last path))
          for colour = (cond ((equal key "hall") '(226 232 240))
                             ((equal key "aisle") '(203 213 225))
                             ((equal key marked) '(234 88 12))
                             ((eql 0 (search "bay " key)) '(100 116 139)))
          when colour do (paint-rectangle octets rectangle colour))
    (image:make-image :width (* +plan-width+ +plan-pixels+)
                      :height (* +plan-height+ +plan-pixels+)
                      :format :rgba :pixels octets)))

(defvar *plans* (make-hash-table :test 'equal) "Name -> picture, each painted once.")

(defun plan-name (place bay)
  (format nil "plan/~a/~d" place (or bay 0)))

(defun plan-image (name)
  "The picture for an image node of the application; NIL for any other name."
  (or (gethash name *plans*)
      (destructuring-bind (&optional kind place bay) (uiop:split-string name :separator "/")
        (when (and (equal kind "plan") (place-bays place))
          (setf (gethash name *plans*) (paint-plan place (parse-integer bay)))))))
