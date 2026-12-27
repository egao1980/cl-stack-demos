(in-package #:harness-demos-ui-impeller-windows)

;;; What an assistive client is given: the accessibility tree of a window as data. No client runs
;;; here and nothing is asked of the system.

(defun client-nodes (stage window)
  "(ID ROLE PROPERTIES CHILDREN) for each node of WINDOW."
  (core:with-rendered-window ((stage-run stage) (list window))
    (getf (core:rendered-accessibility-tree (stage-run stage)) :nodes)))

(defun client-node (nodes label &optional role)
  "The first of NODES named LABEL, of ROLE when that is given."
  (or (find-if (lambda (node)
                 (and (equal (getf (third node) :label) label) (or (null role) (eq role (second node)))))
               nodes)
      (error "A client finds nothing named ~s." label)))

(defun client-row (nodes name)
  "The row of the table whose first cell is NAME."
  (or (find-if (lambda (node)
                 (let ((label (getf (third node) :label)))
                   (and (eq (second node) :row) label
                        (eql 0 (search (format nil "~a, " name) label)))))
               nodes)
      (error "A client finds no row of ~s." name)))

(defun row-identity (nodes name)
  "The ids of a row and of its cells."
  (let ((row (client-row nodes name))) (cons (first row) (fourth row))))

(defun place-in-set (nodes node)
  "\"1 of 2\", as a client of AccessKit makes it: the place is the node's own, the number that of the
first node above it that has one."
  (flet ((above (node) (find-if (lambda (other) (member (first node) (fourth other))) nodes)))
    (format nil "~d of ~d" (1+ (getf (third node) :position-in-set))
            (loop for parent = (above node) then (above parent)
                  while parent
                  when (getf (third parent) :size-of-set) return it))))

(defun node-rectangle (stage node)
  "The bounds of NODE in units of its window."
  (mapcar (lambda (pixels) (/ pixels (core:rendered-backend-scale (stage-backend stage))))
          (getf (third node) :bounds)))

(defun node-on-film (stage window node)
  "A point of NODE on the film, near its start."
  (destructuring-bind (left top) (rest (assoc window *places* :test #'equal))
    (destructuring-bind (x y width height) (node-rectangle stage node)
      (list (+ left x (min 60 (/ width 2))) (+ top y (/ height 2))))))
