;;;; ui-backend-webview 0.9.0: charts in the page, light and dark. The driver is
;;;; page.lisp's. The chart backend is canvas-backend-svg, which registers itself.

(in-package #:harness-demos-ui-webview/page)

;;; The program ----------------------------------------------------------------

(defclass sales () ()
  (:documentation "The model is a plist: :CITIES is a list of (name shop web), :OPTIONS are the arguments
of the first chart, :KINDS says that the page shows one chart of each kind."))

(defparameter *cities*
  '(("Amsterdam" 34 12) ("Copenhagen" 21 30) ("Lisbon" 48 9) ("Reykjavik" 9 14)))

(defparameter *weeks*
  '((0 . 18) (1 . 24) (2 . 21) (3 . 35) (4 . 33) (5 . 47) (6 . 52)))

(defmethod ui:ui-init ((app sales))
  (list :caption "Charts" :cities *cities* :options '()))

(defmethod ui:ui-update ((app sales) model message)
  (destructuring-bind (what . more) message
    (ecase what
      (:caption (list* :caption (first more) model))
      ((:options :kinds) (list* :last message what (first more) model))
      (:sold (destructuring-bind (city shop web) more
               (list* :last message
                      :cities (append (remove city (getf model :cities) :key #'first :test #'string=)
                                      (list (list city shop web)))
                      model))))))

(defun chart (kind title series &rest more)
  (apply #'ui:chart kind :title title :series series :key title
         (append more '(:width 570 :height 440))))

(defun by-city (model)
  (flet ((column (name reader)
           (canvas:make-series name (loop for city in (getf model :cities)
                                          collect (cons (first city) (funcall reader city))))))
    (list (apply #'chart :bar "Sold in shops" (list (column "shops" #'second)) (getf model :options))
          (apply #'chart :stacked-bar "Shops and web" (list (column "shops" #'second) (column "web" #'third))
                 (getf model :options)))))

(defun every-kind ()
  (flet ((small (&rest arguments)
           (apply #'chart (append arguments '(:width 372 :height 224)))))
    (list (small :line "Orders a week" (list (canvas:make-series "orders" *weeks*)) :value-lines t)
          (small :scatter "Orders and visits"
                 (list (canvas:make-series "day" '((110 . 18) (160 . 24) (150 . 21) (230 . 35) (210 . 33) (290 . 47) (330 . 52)))))
          (small :histogram "Minutes to deliver"
                 (list (canvas:make-series "minutes" '(10 13 14 16 17 17 18 21 21 22 22 23 24 26 27 28 31 33 38 40)))
                 :bins 6)
          (small :box "Minutes by city"
                 (list (canvas:make-series "minutes" '(("Oslo" 12 15 17 18 22 41) ("Lisbon" 14 18 19 24 31)
                                                       ("Rome" 15 21 22 27 38)))))
          (small :heatmap "Orders by day and hour"
                 (list (canvas:make-series "orders" (loop for day in '("Mon" "Tue" "Wed" "Thu" "Fri") for i from 0
                                                          append (loop for hour in '("9" "12" "15" "18") for j from 0
                                                                       collect (cons (cons day hour) (mod (+ 7 (* i 5) (* j j 4)) 23)))))))
          (small :bar "Sold in shops" (list (canvas:make-series "shops" '(("Oslo" . 34) ("Lisbon" . 21) ("Rome" . 48))))
                 :orientation :horizontal :value-labels t))))

(defmethod ui:ui-view ((app sales) model)
  (ui:window
   (list (ui:heading (getf model :caption) :level 3 :key "caption")
         (ui:toolbar (list (ui:button "Vertical" :on-click '(:options ()) :key "vertical")
                           (ui:button "Values" :on-click '(:options (:value-labels t)) :key "values")
                           (ui:button "Lines" :on-click '(:options (:value-lines t)) :key "lines")
                           (ui:button "Horizontal" :on-click '(:options (:orientation :horizontal :value-labels t))
                                                   :key "horizontal")
                           (ui:button "Every kind" :on-click '(:kinds t) :key "kinds"))
                     :label "Charts" :key "tools")
         (ui:grid (if (getf model :kinds) (every-kind) (by-city model))
                  :columns (if (getf model :kinds) 3 2) :key "charts"))
   :title "Sales" :key "main"))

;;; The person -----------------------------------------------------------------

(defun colours (scheme)
  (browser:cdp-call *browser* "Emulation.setEmulatedMedia"
                    `(:features ((:name "prefers-color-scheme" :value ,scheme)))))

(defun drawn (selector)
  "How many elements SELECTOR the charts of the page have."
  (js "document.querySelectorAll(`#ui-0 svg ~A`).length" selector))

(defun texts ()
  (js "Array.from(document.querySelectorAll('#ui-0 svg text')).map(e => e.textContent).join('|')"))

(defun cut-texts ()
  "How many texts of a chart reach over the edge of its picture."
  (js "Array.from(document.querySelectorAll('#ui-0 svg text')).filter(t => { const a = t.getBoundingClientRect(), b = t.ownerSVGElement.getBoundingClientRect(); return a.left < b.left - 1 || a.right > b.right + 1 || a.top < b.top - 1 || a.bottom > b.bottom + 1; }).length"))

(defparameter *sent-name* "<b onclick=alert(1)>Oslo")

(defun charts-steps ()
  (step-by-step
    ("Two charts: four cities, sold in shops and on the web"
     (and (eql 2 (drawn "g[data-series='1']")) (eql 0 (cut-texts)))
     (picture 1))
    ("Each bar with its value, a stack with its total"
     (and (search "|48" (texts)) (search "|57" (texts)) (eql 0 (cut-texts)))
     (click (node "tools" "values") :across 0.95)
     (picture 1))
    ("A line at each tick, to compare bars that are far apart"
     (not (search "|57" (texts)))
     (click (node "tools" "lines") :across 0.95)
     (picture 1))
    ("Horizontal bars leave room for the names"
     (and (search "Copenhagen" (texts)) (eql 0 (cut-texts)))
     (click (node "tools" "horizontal") :across 0.95)
     (picture 1.2))
    ("The program gets new numbers: the bars follow"
     (and (search "|71" (texts)) (eql 0 (cut-texts)))
     (loop for sold from 9 to 61 by 4
           do (ui:ui-send (list :sold "Reykjavik" sold 14) *run*)
              (sleep 0.15)
              (picture 0.12))
     (ui:ui-send '(:sold "Reykjavik" 57 14) *run*)
     (picture 1))
    ("A city an agent sends: its name is a text in the page, not markup"
     (and (search "Oslo" (js "document.getElementById('ui-0').textContent")) (eql 0 (js "document.querySelectorAll('#ui-0 b, #ui-0 [onclick]').length")))
     (ui:ui-send (list :sold *sent-name* 26 20) *run*)
     (picture 1.5))
    ("The system turns dark: so do the charts"
     (js "matchMedia('(prefers-color-scheme: dark)').matches")
     (colours "dark")
     (picture 1.5))
    ("One chart of each kind"
     (and (eql 6 (drawn "g[data-series='1']")) (eql 0 (cut-texts)))
     (click (node "tools" "kinds") :across 0.95)
     (picture 1.5))
    ("And light again"
     (js "matchMedia('(prefers-color-scheme: light)').matches")
     (colours "light")
     (picture 1.5))))

;;; What the chart backend cannot draw -------------------------------------------

(defclass first-bars (canvas:chart-backend) ()
  (:documentation "A chart backend that draws none of the options."))

(defmethod canvas:render-chart ((backend first-bars) chart &key)
  (canvas:el :figure '() (canvas:chart-title chart)))

(defun refused ()
  "The program with a chart backend that draws no lying bars: the run says so before a page
shows anything, and a restart puts a text in the place. -> true when it did."
  (let* ((backend (webview:make-webview-backend :mode :browser :open nil))
         (asked '())
         (thread (bt:make-thread
                  (lambda ()
                    (let ((canvas:*chart-backend* (make-instance 'first-bars)))
                      (handler-bind ((ui:ui-unsupported-node
                                       (lambda (condition)
                                         (pushnew (ui:ui-error-features condition) asked :test #'equal)
                                         (ui:use-placeholder condition))))
                        (ui:run-ui (make-instance 'lying) :backend backend :name "refused"))))
                  :name "refused")))
    (unwind-protect
         (let ((shown (wait-until (lambda () (and (ui:find-ui-run "refused")
                                                  (plusp (webview:webview-backend-commit backend)))))))
           (format t "~&~%The same program with a chart backend that draws no horizontal bars:~%")
           (format t "~{    ui-unsupported-node, features ~S~%~}" asked)
           (format t "    restart use-placeholder: the run ~:[did not start~;goes on, with a text in the chart's place~]~%" shown)
           (and asked shown t))
      (let ((run (ui:find-ui-run "refused")))
        (when run (ui:ui-stop run)))
      (bt:join-thread thread))))

(defclass lying (sales) ())

(defmethod ui:ui-init ((app lying))
  (list* :options '(:orientation :horizontal) (call-next-method)))

(defun run-charts (&key frames)
  "Show charts. -> true when every step did what it says."
  (let ((shown (use-program (make-instance 'sales) #'charts-steps :frames frames :width 1200)))
    (and (refused) shown)))
