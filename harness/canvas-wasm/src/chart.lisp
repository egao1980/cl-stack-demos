(defpackage #:harness-demos-canvas-wasm
  (:use #:cl)
  (:nicknames #:live-chart)
  (:export #:start #:stop #:publish #:current-module))
(in-package #:harness-demos-canvas-wasm)

(defvar *lock* (stack-concurrency:make-lock :name "Chart revision"))
(defvar *changed* (stack-concurrency:make-condition-variable))
(defvar *lifecycle* (stack-concurrency:make-lock :name "Chart listener"))
(defvar *server* nil)
(defvar *run* nil)

(defun transform-bytes (expression)
  (let ((module (stack-wasm:read-wat-forms
                 `((module
                    (func (export "transform") (param f64 f64) (result f64)
                          ,expression)))))
        (rejection nil))
    ;; A diagnostic handler may resume validation via SKIP-FIELD. This
    ;; function is the entire module, so there is no usable partial result.
    (handler-bind ((stack-wasm:wasm-validation-error
                     (lambda (condition) (setf rejection condition))))
      (stack-wasm:validate-module module))
    (when rejection (error rejection))
    (stack-wasm:write-wasm module)))

;; Install the initial curve once, retaining live publications on reload.
(defvar *current*
  (cons 1 (transform-bytes
           '(f64.mul (local.get 1)
             (f64.mul (local.get 0)
                      (f64.sub (f64.mul (f64.const 2.5d0)
                                        (f64.mul (local.get 0) (local.get 0)))
                               (f64.const 1.75d0)))))))

(defun publish (expression)
  "Compile a folded WAT expression and return the new revision."
  (let ((bytes (transform-bytes expression)))
    (stack-concurrency:with-lock (*lock*)
      (let ((revision (1+ (car *current*))))
        (setf *current* (cons revision bytes))
        (stack-concurrency:condition-broadcast *changed*)
        revision))))

(defun current-module ()
  "Return a private copy of the current Wasm octets and their revision."
  (let ((snapshot (stack-concurrency:with-lock (*lock*) *current*)))
    (values (copy-seq (cdr snapshot)) (car snapshot))))

(defun module-response ()
  (multiple-value-bind (bytes revision) (current-module)
    (list 200 (list :content-type "application/wasm" :cache-control "no-store"
                    :x-revision (format nil "~D" revision))
          bytes)))

(defun stream-revisions (run out)
  ;; Each connection starts from scratch. Only a revision number survives
  ;; across writes, so a slow tab cannot build a backlog of old modules.
  (loop with previous = nil
        for revision = (stack-concurrency:with-lock (*lock*)
                         (when (and (eq run *run*) (eql previous (car *current*)))
                           (stack-concurrency:condition-wait *changed* *lock* :timeout 10))
                         (when (eq run *run*) (car *current*)))
        while revision
        do (if (eql previous revision)
               (stack-sse:write-sse-keepalive out :style :comment)
               (stack-sse:write-sse-event out
                                          (stack-sse:make-sse-event :data (format nil "~D" revision))
                                          :flush t))
           (setf previous revision)))

(defun example (title code)
  (canvas:el :article nil
             (canvas:el :header nil
                        (canvas:el :h3 nil title)
                        (canvas:el :button '(:type "button" :class "copy") "Copy"))
             (canvas:el :pre nil (canvas:el :code nil code))))

(defun chart-page ()
  (canvas:el :main '(:id "lab")
             (canvas:el :link '(:rel "stylesheet" :href "/canvas-assets/live/chart.css"))
             (canvas:el :header '(:class "mast")
                        (canvas:el :div '(:class "brand")
                                   (canvas:el :svg '(:width "32" :height "32" :aria-hidden "true")
                                              (canvas:el :path '(:d "M3 23 C11 -20 20 53 29 9" :fill "none"
                                                                 :stroke "currentColor" :stroke-width "3.5" :stroke-linecap "round")))
                                   "Curve Lab")
                        (canvas:el :div '(:id "connection" :role "status") "Connecting"))
             (canvas:el :section '(:class "intro")
                        (canvas:el :h1 nil "Live transform")
                        (canvas:el :p nil "Publish a function from Common Lisp and explore it here with WebAssembly."))
             (canvas:el :div '(:class "instrument")
                        (canvas:el :figure nil
                                   (canvas:el :figcaption nil
                                              (canvas:el :span '(:class "legend") "transform(x, gain)")
                                              (canvas:el :span '(:id "revision" :aria-live "polite") "Loading…"))
                                   (canvas:el :svg '(:id "plot" :role "img"
                                                     :aria-label "Transform from x equals minus one to one. Orange dot at x equals 0.5.")))
                        (canvas:el :aside '(:aria-label "Transform controls")
                                   (canvas:el :div '(:class "control")
                                              (canvas:el :div '(:class "row")
                                                         (canvas:el :label '(:for "gain") "Gain")
                                                         (canvas:el :output '(:id "value" :for "gain") "1.00"))
                                              (canvas:el :input '(:id "gain" :type "range" :min "0.5" :max "1.5" :step "0.01" :value "1"))
                                              (canvas:el :div '(:class "ticks" :aria-hidden "true")
                                                         (canvas:el :span nil "0.5") (canvas:el :span nil "1") (canvas:el :span nil "1.5")))
                                   (canvas:el :div '(:class "probe")
                                              (canvas:el :label '(:for "sample") "Sample at x = 0.5")
                                              (canvas:el :output '(:id "sample" :for "gain") "—"))
                                   (canvas:el :p '(:id "error" :role "alert"))))
             (canvas:el :section '(:class "examples")
                        (canvas:el :h2 nil "Try it in the REPL")
                        (canvas:el :p nil "Evaluate either form to replace the curve in every connected tab. Your gain stays local.")
                        (canvas:el :div '(:class "pair")
                                   (example "Quadratic · gain × x²"
                                            "(live-chart:publish
 '(f64.mul (local.get 1)
   (f64.mul (local.get 0) (local.get 0))))")
                                   (example "Cubic · gain × x³"
                                            "(live-chart:publish
 '(f64.mul (local.get 1)
   (f64.mul (local.get 0)
    (f64.mul (local.get 0) (local.get 0)))))")))))

(defun application (run)
  (dolist (file '("chart.css" "chart.js"))
    (canvas:register-asset (concatenate 'string "live/" file)
                           :file (concatenate 'string "assets/" file)
                           :system "harness-demos-canvas-wasm"))
  (let* ((transport
           (stack-rpc-htmx-canvas:make-canvas-htmx-transport
            :prefix "/" :index 'chart-page :page-title "Curve Lab · Live transform"
            :page-scripts '((t "live/chart.js"))
            :asset-cache-control "no-cache"
            :csp "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'"))
         (page (stack-rpc-htmx:htmx-app transport
                                        (stack-rpc-htmx:make-htmx-handlers '(chart-page :methods (:get)))))
         (events (sse-backend-clack:make-sse-stream-app
                  (lambda (env)
                    (declare (ignore env))
                    (lambda (out) (stream-revisions run out))))))
    (stack-middleware-cross-origin:wrap-cross-origin
     (lambda (env)
       (let ((path (getf env :path-info)))
         (cond ((not (eq :get (getf env :request-method)))
                '(405 (:allow "GET") ("GET required")))
               ((string= path "/current.wasm") (module-response))
               ((string= path "/events") (funcall events env))
               (t (funcall page env))))))))

(defun stop-listener ()
  (stack-concurrency:with-lock (*lock*)
    (setf *run* nil)
    (stack-concurrency:condition-broadcast *changed*))
  (when *server*
    (stack-http-server:stop *server*)
    (setf *server* nil)))

(defun stop ()
  "Release the listener and event streams, keeping the current function."
  (stack-concurrency:with-lock (*lifecycle*) (stop-listener)))

(defun start (&key (port 18468))
  "Start or restart the local demo and return its URL."
  (stack-concurrency:with-lock (*lifecycle*)
    (stop-listener)
    (let* ((run (gensym "CHART-"))
           (app (application run))
           (backend (http-server-backend-hunchentoot:make-hunchentoot-backend
                     :max-thread-count 32 :max-accept-count 40)))
      (stack-concurrency:with-lock (*lock*) (setf *run* run))
      (setf *server* (stack-http-server:serve app :host "127.0.0.1" :port port
                                                  :backend backend))
      (format nil "http://127.0.0.1:~D/" (stack-http-server:server-port *server*)))))
