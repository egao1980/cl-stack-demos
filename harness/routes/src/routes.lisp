;;;; harness-demos-routes: the route table, a custom converter, the HTTP client.
;;;;
;;;; One router (BUILD-ROUTER) is served by Hunchentoot on 127.0.0.1 for the
;;;; whole run. Its main table is the one python/werkzeug_routes.py gives
;;;; Werkzeug, so section 11 can compare the two line by line.

(in-package #:harness-demos-routes)

;;; Output and self-checks ------------------------------------------------------

(defvar *port* 18519)
(defvar *checks* 0)
(defvar *mismatches* 0)
(defvar *failed-sections* '())

(defun out (control &rest args) (apply #'format t control args))

(defun banner (title)
  (format t "~&~%~78,,,'=a~%== ~a~%~78,,,'=a~%" "" title ""))

(defun check (actual expected label &key (test #'equal))
  "Count one self-check; print it only when it fails. Returns ACTUAL."
  (incf *checks*)
  (unless (funcall test actual expected)
    (incf *mismatches*)
    (out "  !! MISMATCH ~a: got ~s, expected ~s~%" label actual expected))
  actual)

(defmacro section (title &body body)
  "Run BODY under a banner; an error ends this section only."
  `(progn
     (banner ,title)
     (handler-case (progn ,@body)
       (error (c)
         (push ,title *failed-sections*)
         (out "~&!! section stopped on an error: ~a~%   (~s)~%" c (type-of c))))
     (finish-output)))

;;; A custom converter: {d:date} → a DAY ------------------------------------------

(defstruct (day (:constructor make-day (year month date)))
  year month date)

(defmethod print-object ((d day) stream)
  (if *print-escape*
      (print-unreadable-object (d stream :type t)
        (format stream "~4,'0d-~2,'0d-~2,'0d" (day-year d) (day-month d) (day-date d)))
      (format stream "~4,'0d-~2,'0d-~2,'0d" (day-year d) (day-month d) (day-date d))))

(defun days-in-month (year month)
  (case month
    ((1 3 5 7 8 10 12) 31)
    ((4 6 9 11) 30)
    (2 (if (and (zerop (mod year 4))
                (or (plusp (mod year 100)) (zerop (mod year 400))))
           29 28))
    (t 0)))

(defclass day-converter (srv:segment-converter) ()
  (:default-initargs :name "date" :priority 50)
  (:documentation "YYYY-MM-DD, a real calendar day. Priority 50: tried before {name}."))

(defmethod srv:parse-route-value ((c day-converter) string)
  (if (and (= (length string) 10)
           (char= (char string 4) #\-) (char= (char string 7) #\-)
           (every #'digit-char-p (remove #\- string))
           (= 2 (count #\- string)))
      (let ((y (parse-integer string :end 4))
            (m (parse-integer string :start 5 :end 7))
            (d (parse-integer string :start 8)))
        (if (<= 1 d (days-in-month y m))
            (values (make-day y m d) t)
            (values nil nil)))
      (values nil nil)))

(defmethod srv:format-route-value ((c day-converter) value)
  (and (day-p value) (princ-to-string value)))

(srv:register-route-converter (make-instance 'day-converter))

;;; Handlers ---------------------------------------------------------------------------

(defun show-value (value converter)
  "One parameter value the way python/werkzeug_routes.py prints it."
  (typecase value
    (integer (format nil "~d" value))
    (double-float (format nil "~f" value))
    (day (princ-to-string value))
    (string (if (and converter (string= (srv:converter-name converter) "uuid"))
                value
                (format nil "\"~a\"" value)))
    (t (format nil "~s" value))))

(defun params-text (route params)
  "\" key=value …\" sorted by key, for every entry of PARAMS (the :route.params
plist: a mount prefix's parameters come first). The converter comes from
ROUTE-PARAMETERS when the parameter is ROUTE's own."
  (format nil "~{ ~a~}"
          (sort (loop for (key value) on params by #'cddr
                      for p = (find key (srv:route-parameters route) :key #'srv:parameter-key)
                      collect (format nil "~(~a~)=~a" key
                                      (show-value value (and p (srv:parameter-converter p)))))
                #'string<)))

(defun endpoint (name)
  "A Clack app answering \"match NAME key=value …\". X-Route carries NAME, for HEAD."
  (lambda (env)
    (list 200 (list :content-type "text/plain; charset=utf-8" :x-route name)
          (list (format nil "match ~a~a" name
                        (params-text (srv:env-route env) (srv:route-params env)))))))

(defun echo-app (label)
  "A plain Clack app (not a router): shows the :SCRIPT-NAME / :PATH-INFO it got."
  (lambda (env)
    (list 200 '(:content-type "text/plain; charset=utf-8")
          (list (format nil "~a script-name=~s path-info=~s" label
                        (getf env :script-name) (getf env :path-info))))))

;;; The route table ----------------------------------------------------------------------

(defparameter +routes+
  ;; name, method, template: the same rows as ROUTES in python/werkzeug_routes.py.
  '(("index" :get "/")
    ("users" (:get :post) "/users/")
    ("user_new" :get "/users/new")
    ("user" :get "/users/{id:int}")
    ("user_put" :put "/users/{id:int}")
    ("user_by_name" :get "/users/{name}")
    ("user_posts" :get "/users/{id:int}/posts")
    ("user_tab" :get "/users/{name}/tab")
    ("file" :get "/files/{p:path}")
    ("file_meta" :get "/files/{p:path}/meta")
    ("price" :get "/price/{x:float}")
    ("item" (:get :delete) "/items/{u:uuid}")
    ("about" :get "/about")
    ("archive_day" :get "/archive/{d:date}")
    ("archive_slug" :get "/archive/{slug}")))

(defparameter +admin-routes+
  '(("stats" :get "/stats")
    ("report" :get "/reports/{year:int}")))

(defvar *router* nil "The router behind the server.")
(defvar *match-log* '() "(method path template) of each dispatched request, newest first.
A global: the handler runs on a Hunchentoot worker thread.")

(defun links-app (env)
  "A handler that builds links with URL-FOR on the router in its env (:ROUTE.ROUTER)."
  (let ((r (getf env :route.router)))
    (list 200 '(:content-type "text/plain")
          (list (format nil "user=~a report=~a"
                        (srv:url-for r "user" :id 7)
                        (srv:url-for r "admin:report" :year 2025))))))

(defun build-router ()
  "The demo's router: the Werkzeug table, the admin sub-router (with a nested
audit router), a parameterised org mount, a plain Clack app and a router app
mounted as a plain app."
  (let ((r (srv:make-router :name "demo"))
        (admin (srv:make-router :name "admin"))
        (audit (srv:make-router :name "audit"))
        (org (srv:make-router :name "org"))
        (legacy (srv:make-router :name "legacy")))
    (loop for (name method template) in +routes+
          do (srv:add-route r template (endpoint name) :name name :method method))
    (loop for (name method template) in +admin-routes+
          do (srv:add-route admin template (endpoint (format nil "admin:~a" name))
                            :name name :method method))
    (srv:add-route audit "/log" (endpoint "admin:audit:log") :name "log")
    (srv:mount admin "/audit" audit :namespace "audit")
    (srv:mount r "/admin" admin :namespace "admin")
    (srv:add-route org "/repos/" (endpoint "org:repos") :name "repos")
    (srv:add-route org "/repos/{n:int}" (endpoint "org:repo") :name "repo"
                   :properties '(:summary "One repository of an org" :tags ("repos")))
    (srv:mount r "/orgs/{org}" org :namespace "org")
    (srv:mount r "/static" (echo-app "static-app"))
    (srv:add-route legacy "/hello/" (echo-app "legacy hello") :name "hello")
    (srv:add-route legacy "/n/{name}" (endpoint "legacy:n") :name "n")
    (srv:mount r "/legacy" (srv:router-app legacy))
    (srv:add-route r "/any" (endpoint "any") :name "any" :method t)
    (srv:add-route r "/links" #'links-app :name "links")
    (srv:add-route r "/version" (lambda (env) (declare (ignore env))
                                  '(200 (:content-type "text/plain") ("v1")))
                   :name "version")
    r))

(defun demo-app (router)
  "ROUTER-APP with :ON-MATCH (an access log of templates) and :NOT-FOUND."
  (srv:router-app router
                  :on-match (lambda (env match)
                              (push (list (getf env :request-method) (getf env :path-info)
                                          (srv:match-template match))
                                    *match-log*))
                  :not-found (lambda (env)
                               (list 404 '(:content-type "text/plain")
                                     (list (format nil "no route for ~a"
                                                   (getf env :path-info)))))))

;;; The client ---------------------------------------------------------------------------

(defun body-text (body)
  (cond ((null body) "")
        ((stringp body) body)
        (t (enc:decode-utf-8-strict body))))

(defun fetch (method path &key (max-redirects 0))
  "METHOD PATH on the loopback server through http-backend-async.
→ status, body text, response."
  (let ((r (http:request method (format nil "http://127.0.0.1:~d~a" *port* path)
                         :timeout 10 :max-redirects max-redirects)))
    (values (hp:response-status r) (body-text (hp:response-body r)) r)))

(defun header (response name)
  (hp:response-header response name))

(defun reply-line (method path)
  "The reply as one line: \"match …\", \"308 <Location>\", \"405 <Allow>\", \"404\", \"400\"."
  (multiple-value-bind (status body r) (fetch method path)
    (case status
      (200 (if (eq method :head)
               (format nil "match ~a" (header r "x-route"))
               body))
      (308 (format nil "308 ~a" (header r "location")))
      (405 (format nil "405 ~a" (header r "allow")))
      (t (format nil "~d" status)))))

(defun show (method path &key expect note)
  "Send one request, print it with its reply line; check the line against EXPECT."
  (let ((line (reply-line method path)))
    (out "  ~7a ~38a → ~a~@[   (~a)~]~%" method path line note)
    (when expect (check line expect (format nil "~a ~a" method path)))
    line))
