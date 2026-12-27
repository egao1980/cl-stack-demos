;;;; Wire 1.2 in the page (ui-flutter 0.9.0): a picture the program declares, a class of the
;;;; program's own, and drags that a rule of the program judges by what is dragged. For
;;;; RUN-DEMOS, and for record-shelf.ps1, which films it with no window.

(in-package #:harness-demos-ui-flutter)

;;; The program ---------------------------------------------------------------

(defclass tile (ui:stack) ()
  (:documentation "A class of the program's own, which no view has a widget for."))

(defun tile (children &rest options)
  "A tile of CHILDREN, with the OPTIONS of a stack. MAKE-INSTANCE would leave :ON-DROP out of
what a view is told (ui-protocol 0.23.0)."
  (change-class (apply #'ui:stack children options) 'tile))

(defclass shelf () ()
  (:documentation "Two pictures, a tile of teas to put in order, and a basket. The model is a
plist: :TEAS in their order, and :BASKET, the ones taken."))

(defmethod ui:ui-init ((program shelf))
  (list :teas '("Green" "Black" "White") :basket '()))

(defun placed (tea teas position key)
  "TEAS with TEA at POSITION, :BEFORE or :AFTER, of the tea KEY; at the end without one."
  (let* ((others (remove tea teas :test #'string=))
         (index (position key others :test #'equal))
         (at (cond ((or (null index) (eq position :on)) (length others))
                   ((eq position :after) (1+ index))
                   (t index))))
    (append (subseq others 0 at) (list tea) (subseq others at))))

(defmethod ui:ui-update ((program shelf) model message)
  (destructuring-bind (what (kind &optional tea) position key) message
    (declare (ignore kind))
    (destructuring-bind (&key teas basket) model
      (ecase what
        (:put (list :teas (placed tea teas position key)
                    :basket (remove tea basket :test #'string=)))
        (:take (list :teas (remove tea teas :test #'string=)
                     :basket (append basket (list tea))))))))

(defmethod ui:ui-view ((program shelf) model)
  (destructuring-bind (&key teas basket) model
    (ui:window (list (ui:image "pot" :key "pot" :alt "A pot" :width 64 :height 64)
                     (ui:image "cup" :key "cup" :alt "A cup")
                     (tile (loop for tea in teas
                                 collect (ui:text tea :key tea :drag (list :tea tea)))
                           :key "teas" :a11y '(:label "Teas") :on-drop '(:put))
                     (ui:text (format nil "Basket: ~:[empty~;~:*~{~A~^, ~}~]" basket)
                              :key "basket" :drag '(:basket) :on-drop '(:take)))
               :key "shelf" :title "Tea shelf")))

(defparameter +basket-stays+
  '(logic:rule (:refused ?e 45 :pinned) :- (:drop ?e ?source ?position) (:handler ?source :drop))
  "The program's rule about drops: what takes drops itself, the basket, is not moved. It needs
to know what is dragged, which a view says since wire 1.2.")

;;; The page ------------------------------------------------------------------

(defun picture-app (picture)
  "A Clack app that has PICTURE, a file, as /pot.png, for a page of any origin, and nothing
else."
  (lambda (env)
    (if (string= "/pot.png" (getf env :path-info))
        (list 200 '(:content-type "image/png" :access-control-allow-origin "*") picture)
        (list 404 '(:content-type "text/plain" :access-control-allow-origin "*")
              '("Not found")))))

(defun call-with-shelf-page (build program function)
  "Call FUNCTION with the page of the shelf in PROGRAM, a browser with no window, its run, and
the origin of the pictures, which is another port."
  ;; The pictures are served by the listener of another run: any server would do.
  (with-counter (other pictures-endpoint)
    (wws:with-wire-listener (pictures pictures-endpoint
                             :app (picture-app (merge-pathnames "icons/Icon-192.png" build)))
      (let* ((origin (format nil "http://127.0.0.1:~D" (wws:wire-listener-port pictures)))
             (run (headless:make-headless-ui
                   (make-instance 'shelf) :name "shelf"
                   :event-rules (append (ui:ui-event-rules) (list +basket-stays+))))
             (endpoint (wire:make-wire-endpoint
                        run :run-id "shelf-1"
                        :assets (list (cons "pot" (concatenate 'string origin "/pot.png"))
                                      (cons "cup" (concatenate 'string origin "/cup.png"))))))
        (unwind-protect
             (ufl:with-served-shell (served endpoint :build build)
               (browser:with-browser (page :executable program :args '("--window-size=640,480"))
                 (browser:navigate page (ufl:served-shell-url served))
                 (run-until "the page attaches" run '() (lambda () (attached-p run endpoint))
                            :timeout 60)
                 (enable-semantics run page)
                 (funcall function page run origin)))
          (ui:ui-stop run))))))

(defun picture-p (page label)
  "True when PAGE shows a picture called LABEL. The placeholder is a text."
  (eq t (browser:eval-js page (format nil "[...document.querySelectorAll('flt-semantics-host [role=img]')]
  .some(e => e.getAttribute('aria-label') === ~S)" label))))

(defun node-point (page label height)
  "A point (x y) of the node of PAGE that shows LABEL, at HEIGHT, 0 at its top and 1 at its
bottom; or NIL."
  (let ((point (browser:eval-js page (format nil "(() => {
  const r = [...document.querySelectorAll('flt-semantics-host flt-semantics')]
    .filter(e => (e.getAttribute('aria-label') || e.textContent).trim() === ~S)
    .map(e => e.getBoundingClientRect()).filter(r => r.width > 0)
    .sort((a, b) => a.width * a.height - b.width * b.height)[0];
  return r ? [r.left + Math.min(r.width / 2, 40), r.top + r.height * ~F] : null; })()"
                                             label height))))
    (when (vectorp point) (coerce point 'list))))

(defun drag (run page from to &key (height 0.5) (each-move (constantly nil)))
  "Drag what shows FROM on PAGE to the HEIGHT of what shows TO, with the mouse. EACH-MOVE is
called after every move."
  (let ((start nil) (end nil))
    (run-until (list from to) run '()
               (lambda ()
                 (setf start (node-point page from 0.5)
                       end (node-point page to height))
                 (and start end)))
    (flet ((mouse (type point buttons)
             (browser:cdp-call page "Input.dispatchMouseEvent"
                               (list :type type :x (first point) :y (second point)
                                     :button "left" :buttons buttons :click-count 1))
             (funcall each-move)))
      (mouse "mousePressed" start 1)
      (loop for step from 1 to 12
            do (mouse "mouseMoved"
                      (mapcar (lambda (a b) (+ a (* (- b a) (/ step 12.0)))) start end)
                      1))
      (mouse "mouseReleased" end 0))))

(defun connect-sources (page)
  "The sources of connect-src in the policy PAGE came with."
  (let ((policy (browser:eval-js page "(() => {
  const request = new XMLHttpRequest();
  request.open('GET', '/', false);
  request.send();
  return request.getResponseHeader('content-security-policy'); })()")))
    (rest (find "connect-src"
                (mapcar (lambda (directive)
                          (uiop:split-string (string-trim " " directive) :separator " "))
                        (uiop:split-string policy :separator ";"))
                :key #'first :test #'string=))))

(defun in-order-p (page labels)
  "True when PAGE shows LABELS one below the other."
  (let ((points (mapcar (lambda (label) (node-point page label 0.5)) labels)))
    (and (every #'identity points)
         (apply #'< (mapcar #'second points)))))

(defun shelf-page (page run origin)
  (let ((sources (connect-sources page)))
    (out "serve-shell reads the origins of the assets in the endpoint; the page's policy has~%  connect-src~{ ~A~}"
         (substitute (concatenate 'string (subseq origin 0 17) "PORT") origin sources
                     :test #'string=))
    (check sources (list "'self'" origin) "what the page may ask"))
  (out "~%The pot is there; the server has no cup, so a placeholder with its :alt stands for it.")
  (run-until "the pot" run '() (lambda () (picture-p page "A pot")))
  (check (show "(picture-p page \"A pot\")" (picture-p page "A pot")) t "a declared picture")
  (check (show "(picture-p page \"A cup\")" (picture-p page "A cup")) nil "a missing one")
  (check (and (search "A cup" (browser:dom-snapshot page)) t) t "the placeholder's text")
  (out "~%The teas are in a node of the class TILE, which the page has no widget for. The run told~%it that a tile is a stack, so it is drawn as one, and takes drops as one.")
  (flet ((await-model (model)
           (run-until model run '() (lambda () (equal model (ui:ui-model run))))
           (check (show "(ui-model run)" (ui:ui-model run)) model "the model")
           ;; The next drag starts from what the page shows, so it has to show this.
           (run-until "the page shows it" run '()
                      (lambda ()
                        (in-order-p page (append (getf model :teas)
                                                 (list (format nil "Basket: ~:[empty~;~:*~{~A~^, ~}~]"
                                                               (getf model :basket)))))))))
    (out "~%Green is dragged below White:")
    (drag run page "Green" "White" :height 0.9)
    (await-model '(:teas ("Black" "White" "Green") :basket ()))
    (out "~%Black is dragged into the basket:")
    (drag run page "Black" "Basket: empty")
    (await-model '(:teas ("White" "Green") :basket ("Black")))
    (out "~%The basket is dragged onto the teas. The page says what it drags, and the rule refuses:")
    (let ((*package* (symbol-package 'shelf)) (*print-pretty* nil))
      (out "  ~(~{~S~^ ~}~)" (rest +basket-stays+)))
    (drag run page "Basket: Black" "White")
    (drag run page "White" "Basket: Black")
    (out "White went after it into the basket, and that is all that changed:")
    (await-model '(:teas ("Green") :basket ("Black" "White")))))

(defun demo-shelf ()
  (let ((build (ufl:find-web-build))
        (program (browser:find-browser-executable)))
    (cond ((null build)
           (out "The page: not run, no web build. Give RUN-DEMOS its directory as :WEB-BUILD."))
          ((null program)
           (out "The page in a browser: not run, no Chrome, Chromium or Edge found."))
          (t (call-with-shelf-page build program #'shelf-page))))
  (out "~%What is no origin is refused, before anything listens:")
  (with-counter (run endpoint)
    (when (ufl:find-web-build)
      (out "(serve-shell endpoint :asset-origins '(\"https://assets.example/pot.png\"))")
      (let ((origin nil))
        (ufl:stop-served-shell
         (handler-bind ((ufl:asset-origin-error
                          (lambda (c)
                            (report c)
                            (setf origin (ufl:asset-origin-error-origin c))
                            (out "  taken: continue")
                            (continue c))))
           (ufl:serve-shell endpoint :asset-origins '("https://assets.example/pot.png"))))
        (check origin "https://assets.example/pot.png" "what was no origin")))))

;;; The film ------------------------------------------------------------------

(defun call-with-shelf-film (frames web-build function)
  "Write pictures of the page of the shelf, ten a second, to frame-0001.png and on in the
directory FRAMES while FUNCTION runs. It is called with the page, the run, and a function that
films for a number of seconds; with none, a single picture. No window is opened."
  (let ((ufl:*web-build* web-build)
        (frames (uiop:ensure-directory-pathname frames))
        (count 0))
    (ensure-directories-exist frames)
    (call-with-shelf-page
     (ufl:find-web-build) (browser:find-browser-executable)
     (lambda (page run origin)
       (declare (ignore origin))
       (labels ((frame ()
                  (with-open-file (file (merge-pathnames (format nil "frame-~4,'0D.png" (incf count))
                                                         frames)
                                        :direction :output :if-exists :supersede
                                        :element-type '(unsigned-byte 8))
                    (write-sequence (browser:screenshot page) file)))
                (film (&optional seconds)
                  (cond (seconds (loop repeat (round (* 10 seconds))
                                       do (linger run 1/20)
                                          (frame)))
                        (t (headless:ui-step run)
                           (frame)))))
         (run-until "the pot" run '() (lambda () (picture-p page "A pot")))
         (film 2)
         (funcall function page run #'film)
         (film 1)
         (assert (equal '(:teas ("Green") :basket ("Black" "White")) (ui:ui-model run)))
         (out "FILM: ~D frames" count))))))

(defun film-shelf (frames &key (web-build ufl:*web-build*))
  "Film the drags of the demo, as CALL-WITH-SHELF-FILM does."
  (call-with-shelf-film
   frames web-build
   (lambda (page run film)
     (flet ((drag-slowly (from to height)
              (drag run page from to :height height :each-move film)
              (funcall film 3/2)))
       (drag-slowly "Green" "White" 0.9)
       (drag-slowly "Black" "Basket: empty" 0.5)
       (drag-slowly "Basket: Black" "White" 0.5)
       (drag-slowly "White" "Basket: Black" 0.5)))))
