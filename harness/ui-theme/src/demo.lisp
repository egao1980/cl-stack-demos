(in-package #:harness-demos-ui-theme)

(defvar *mismatches* 0 "Results that were not what they should be.")

(defun out (control &rest arguments)
  (format t "~&~?~%" control arguments))

(defun check (true label)
  "Print LABEL with yes or NO and count a NO."
  (unless true (incf *mismatches*))
  (out "  ~:[NO ~;yes~]  ~A" true label))

;;; ---- the theme: the default one with another accent ----

(defun plum ()
  "The default theme with one token changed."
  (theme:derive-theme theme:*default-theme*
                      :name :plum
                      :tokens (list (theme:make-theme-token
                                     :accent :color
                                     (theme:parse-theme-color "#8e3b8a")
                                     (theme:parse-theme-color "#e2a6de")))))

;;; ---- the same widgets twice ----

(defparameter *widgets*
  '((:button (:label "Cancel") () (16 16 90 30))
    (:submit-button (:label "Save") () (118 16 90 30))
    (:checkbox (:label "Keep a copy" :checked t) () (16 62 200 24))
    (:progress (:value 60 :max 100) () (16 102 240 24)))
  "KIND, props, states and rectangle, for DRAW-WIDGET.")

(defun panel (&key)
  "The widgets as a canvas page."
  (canvas:el :main '()
    (canvas:el :p '()
               (canvas:el :button '(:type "button") "Cancel") " "
               (canvas:el :button '(:type "submit") "Save"))
    (canvas:el :p '()
               (canvas:el :label '()
                          (canvas:el :input '(:type "checkbox" :checked t)) " Keep a copy"))
    (canvas:el :p '() (canvas:el :progress '(:value 60 :max 100) "60 %"))))

(defun page-html (theme)
  (let ((canvas:*canvas-theme* theme))
    (canvas:freeze 'panel)))

(defun drawing (theme)
  "The widgets as a draw list."
  (let ((context (core:make-draw-context :theme theme)))
    (canvas:make-draw-list
     (loop for (kind props states rectangle) in *widgets*
           collect (core:draw-widget kind props states rectangle context)))))

(defun drawing-svg (theme)
  (canvas:to-html (canvas:drawing-node (drawing theme) :width 280 :height 150
                                       :id (string-downcase (theme:theme-name theme))
                                       :backend svg:*svg-drawing-backend*)))

;;; ---- what changed ----

(defun lines (text)
  (with-input-from-string (in text)
    (loop for line = (read-line in nil) while line collect line)))

(defun declarations (css)
  "The declarations of the token rules, one string each, light ones and dark ones."
  (loop for line in (lines css)
        for scheme = (if (search "prefers-color-scheme" line) "dark " "light")
        append (loop with end = (or (position #\} line) (length line))
                     for start = (1+ (position #\{ line :end end :from-end t)) then (1+ stop)
                     for stop = (or (position #\; line :start start :end end) end)
                     collect (format nil "~A ~A" scheme (subseq line start stop))
                     while (< stop end))))

(defun colours (tree)
  "The draw colours in TREE, each once."
  (let ((found '()))
    (labels ((walk (node)
               (cond ((atom node))
                     ((eq (first node) :rgba) (pushnew node found :test #'equal))
                     (t (loop for rest = node then (cdr rest)
                              while (consp rest) do (walk (car rest)))))))
      (walk tree))
    (nreverse found)))

(defun new-ones (old new)
  (remove-if (lambda (item) (member item old :test #'equal)) new))

(defun accent (theme)
  (canvas:ensure-draw-color (theme:theme-value theme :accent)))

(defun write-file (directory name text)
  (with-open-file (out (merge-pathnames name directory) :direction :output
                                                       :if-exists :supersede
                                                       :external-format :utf-8)
    (write-string text out)))

(defun comparison (old new)
  "Both themes, in the page and drawn, as one HTML file."
  (format nil "<!DOCTYPE html><meta charset=\"utf-8\"><title>One token</title>
<style>body{margin:16px;font:14px system-ui;display:grid;grid-template-columns:90px 300px 300px;gap:12px;align-items:center;background:#fff;color:#1c1c1f}iframe,svg{border:1px solid #ddd;width:280px;height:150px}</style>
<b></b><b>page, canvas.css</b><b>drawn, ui-backend-rendered</b>
~{<span>~A</span><iframe src=\"page-~A.html\"></iframe>~A~%~}"
          (loop for theme in (list old new)
                for name = (string-downcase (theme:theme-name theme))
                append (list name name (drawing-svg theme)))))

(defun main (&key (directory (asdf:system-source-directory "harness-demos-ui-theme")))
  "Change one token and show where it arrives."
  (setf *mismatches* 0)
  (let* ((old theme:*default-theme*)
         (new (plum))
         (css (new-ones (declarations (canvas:theme-token-css old))
                        (declarations (canvas:theme-token-css new))))
         (drawn (new-ones (colours (drawing old)) (colours (drawing new)))))
    (out "theme ~(~S~): :accent is ~A, dark ~A" (theme:theme-name new)
         (theme:theme-css-value new :accent) (theme:theme-css-value new :accent :scheme :dark))
    (out "~%1. The table: a widget's component, and the tokens it takes")
    (loop for (kind props states) in *widgets*
          do (multiple-value-bind (component variant states)
                 (theme:widget-theme kind props states (if (eq kind :checkbox) :box :self))
               (out "  ~(~14S ~12S ~8S ~12S~) ~:[no accent~;accent~]" kind component variant states
                    (member :accent (theme:component-style new component :variant variant
                                                                         :states states)))))
    (out "~%2. The page: what is new in canvas.css")
    (out "~{  ~A~^~%~}" css)
    (check (= 2 (length css)) "two declarations changed, the light and the dark one")
    (out "~%3. Drawn: what is new in the draw list")
    (out "~{  ~(~S~)~^~%~}" drawn)
    (check (equal drawn (list (accent new))) "one colour changed, and it is the page's")
    (check (= (length (drawing old)) (length (drawing new))) "the same number of operations")
    (out "~%4. The theme as JSON, to another end and back")
    (let ((back (theme:parse-theme-json (theme:theme-json new))))
      (check (string= (canvas:theme-token-css new) (canvas:theme-token-css back))
             "the same canvas.css")
      (check (equal (drawing new) (drawing back)) "the same drawing"))
    (check (eq 'canvas:make-theme 'theme:make-theme)
           "canvas:make-theme is theme-protocol:make-theme")
    (write-file directory "page-default.html" (page-html old))
    (write-file directory "page-plum.html" (page-html new))
    (write-file directory "page.html" (comparison old new))
    (out "~%checks that failed: ~D" *mismatches*)
    (zerop *mismatches*)))
