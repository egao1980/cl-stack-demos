;;;; harness-demos-routes: http-server-protocol 0.5.2 named routes (#15) over
;;;; real HTTP. Sections 1-10 here; the Werkzeug cross-check is werkzeug.lisp.

(in-package #:harness-demos-routes)

(defun show-match (method path)
  "MATCH-ROUTE in process: the template, the params and their Lisp types."
  (let ((m (srv:match-route *router* method path)))
    (out "  ~7a ~30a → ~a ~s~%          types: ~{~a~^, ~}~%" method path
         (srv:match-template m) (srv:match-params m)
         (loop for (k v) on (srv:match-params m) by #'cddr
               collect (format nil "~(~a~) ~(~a~)" k (type-of v))))
    m))

;;; 2. Templates and converters ------------------------------------------------------

(defun demo-converters ()
  (out "Built-in converters, over HTTP:~%")
  (show :get "/users/42" :expect "match user id=42" :note "int")
  (show :get "/users/007" :expect "match user id=7" :note "int: leading zeros parse")
  (show :get "/users/-1" :expect "match user_by_name name=\"-1\"" :note "int is digits only")
  (show :get "/price/1.5" :expect "match price x=1.5" :note "float")
  (show :get "/price/1" :expect "404" :note "float needs a dot")
  (show :get "/items/0F14D0AB-9605-4A62-A9E4-5ED26688389B"
        :expect "match item u=0f14d0ab-9605-4a62-a9e4-5ed26688389b" :note "uuid, lowercased")
  (show :get "/items/not-a-uuid" :expect "404")
  (show :get "/files/a/b/c" :expect "match file p=\"a/b/c\"" :note "path: several segments")
  (out "~%The custom converter: (defclass day-converter (segment-converter) …), name \"date\",~%")
  (out "priority 50, PARSE-ROUTE-VALUE checks the calendar, FORMAT-ROUTE-VALUE prints ISO.~%")
  (out "  registered: ~s~%" (srv:find-route-converter "date"))
  (show :get "/archive/2026-12-07" :expect "match archive_day d=2026-12-07")
  (show :get "/archive/2024-02-29" :expect "match archive_day d=2024-02-29" :note "leap day")
  (show :get "/archive/2026-02-29" :expect "match archive_slug slug=\"2026-02-29\""
        :note "no such day: falls to {slug}")
  (out "~%The same in process, MATCH-ROUTE, with the Lisp types of the values:~%")
  (show-match :get "/users/42")
  (show-match :get "/price/10.25")
  (show-match :get "/items/0f14d0ab-9605-4a62-a9e4-5ed26688389b")
  (show-match :get "/files/a/b/meta")
  (let ((m (show-match :get "/archive/2026-12-07")))
    (check (type-of (getf (srv:match-params m) :d)) 'day "day value"))
  (out "~%Bad templates signal ROUTE-TEMPLATE-ERROR:~%")
  (dolist (template '("users" "/users/{id" "/files/{name}.json" "/a/{x}/{x}"
                      "/a/{x:nope}" "/a/{}"))
    (handler-case (progn (srv:parse-route-template template)
                         (check :parsed :error template))
      (srv:route-template-error (c)
        (incf *checks*)
        (out "  ~22s → ~a~%" template c)))))

;;; 3. Match order and backtracking ------------------------------------------------------

(defun demo-order ()
  (out "Per segment: static, then int / float / uuid / date (priority 50), then string (100),~%")
  (out "then path (200), then mounts. A dead end goes back and tries the next one.~%")
  (show :get "/users/new" :expect "match user_new" :note "static beats {id:int} and {name}")
  (show :get "/users/42" :expect "match user id=42" :note "int beats {name}")
  (show :get "/users/bob" :expect "match user_by_name name=\"bob\"")
  (show :get "/users/42/posts" :expect "match user_posts id=42")
  (show :get "/users/42/tab" :expect "match user_tab name=\"42\""
        :note "{id:int} has no /tab: back to {name}")
  (show :get "/users/bob/posts" :expect "404" :note "only {id:int} has /posts")
  (show :get "/files/a/meta" :expect "match file_meta p=\"a\"")
  (show :get "/files/a/b/meta" :expect "match file_meta p=\"a/b\"" :note "path stops before the static /meta")
  (show :get "/files/a/meta/meta" :expect "match file_meta p=\"a/meta\"")
  (show :get "/archive/latest" :expect "match archive_slug slug=\"latest\"")
  (show :get "/archive/2026-13-45" :expect "match archive_slug slug=\"2026-13-45\""
        :note "date refuses month 13: back to {slug}"))

;;; 4. Methods ----------------------------------------------------------------------------------

(defun demo-methods ()
  (show :put "/users/42" :expect "match user_put id=42" :note "same template, PUT route")
  (show :delete "/users/42" :expect "405 GET, HEAD, PUT")
  (show :put "/users/bob" :expect "405 GET, HEAD")
  (show :post "/" :expect "405 GET, HEAD")
  (show :options "/about" :expect "405 GET, HEAD")
  (show :delete "/items/0f14d0ab-9605-4a62-a9e4-5ed26688389b"
        :expect "match item u=0f14d0ab-9605-4a62-a9e4-5ed26688389b")
  (show :patch "/any" :expect "match any" :note ":method t takes any method")
  (show :delete "/any" :expect "match any")
  (out "~%HEAD on a GET route: the GET handler runs, the server drops the body.~%")
  (multiple-value-bind (status body r) (fetch :head "/users/42")
    (out "  HEAD /users/42 → ~d, X-Route: ~a, Content-Type: ~a, body ~d bytes~%"
         status (header r "x-route") (header r "content-type") (length body))
    (check (list status (header r "x-route") (length body)) '(200 "user" 0) "HEAD"))
  (multiple-value-bind (status body r) (fetch :get "/users/42")
    (out "  GET  /users/42 → ~d, X-Route: ~a, body ~s~%" status (header r "x-route") body)))

;;; 5. Trailing slash ---------------------------------------------------------------------------

(defun demo-slash ()
  (out "A route /users/ answers /users with 308 to /users/. 308 keeps the method.~%")
  (show :get "/users" :expect "308 /users/")
  (show :get "/users?page=2&sort=name" :expect "308 /users/?page=2&sort=name" :note "query kept")
  (show :post "/users" :expect "308 /users/" :note "POST route too")
  (show :get "/admin/audit" :expect "404" :note "a mount prefix alone is no route")
  (show :get "/orgs/acme/repos" :expect "308 /orgs/acme/repos/" :note "inside a mount")
  (out "~%Following the redirect with the client (:max-redirects 1):~%")
  (multiple-value-bind (status body r) (fetch :get "/users?page=2" :max-redirects 1)
    (out "  GET /users?page=2 → ~d ~s, final URL ~a~%" status body (hp:response-url r))
    (check (list status body) '(200 "match users") "follow 308"))
  (out "~%A route /about does not answer /about/:~%")
  (show :get "/about" :expect "match about")
  (show :get "/about/" :expect "404")
  (multiple-value-bind (status body) (fetch :get "/about/")
    (out "  body of the 404 from the :not-found app: ~d ~s~%" status body)
    (check body "no route for /about/" ":not-found body")))

;;; 6. Percent-encoding -------------------------------------------------------------------------

(defun demo-percent ()
  (out "Segments are split on the raw path, then each one is percent-decoded.~%")
  (show :get "/users/a%20b" :expect "match user_by_name name=\"a b\"")
  (show :get "/users/caf%C3%A9" :expect "match user_by_name name=\"café\"")
  (show :get "/users/a%2Fb" :expect "match user_by_name name=\"a/b\"" :note "%2F stays in its segment")
  (show :get "/users/a%2Fb/tab" :expect "match user_tab name=\"a/b\"")
  (show :get "/files/a%2Fb" :expect "match file p=\"a/b\"")
  (show :get "/files/a%2Fb/meta" :expect "match file_meta p=\"a/b\"")
  (out "~%A malformed escape or bad UTF-8 is the router's 400 Bad Request (text/plain).
  Hunchentoot passes the raw request-uri on (http-server-backend-hunchentoot 0.3.1, #29):~%")
  (loop for (path note) in '(("/users/%ZZ" "not hex") ("/users/abc%2" "cut short")
                             ("/users/%C3%28" "not UTF-8"))
        do (multiple-value-bind (status body r) (fetch :get path)
             (out "  GET     ~14a → ~d ~s, ~a   (~a)~%"
                  path status (if (> (length body) 36) (concatenate 'string (subseq body 0 36) "…") body)
                  (header r "content-type") note)
             (check status 400 path)
             (check (and (search "text/plain" (or (header r "content-type") "")) t) t
                    (format nil "~a: the router's 400" path))))
  (out "~%In process the same path signals ROUTE-BAD-PATH with the decoder's condition as cause:~%")
  (handler-case (srv:match-route *router* :get "/users/%C3%28")
    (srv:route-bad-path (c)
      (incf *checks*)
      (out "  ~a~%  cause: ~a ~a~%" (type-of c) (type-of (srv:http-server-error-cause c))
           (srv:http-server-error-cause c)))))

;;; 7. Mounts -------------------------------------------------------------------------------------

(defun demo-mounts ()
  (out "A sub-router under /admin, namespace \"admin\", with a nested router under /audit:~%")
  (show :get "/admin/stats" :expect "match admin:stats")
  (show :post "/admin/stats" :expect "405 GET, HEAD")
  (show :get "/admin/reports/2026" :expect "match admin:report year=2026")
  (show :get "/admin/reports/x" :expect "404")
  (show :get "/admin/audit/log" :expect "match admin:audit:log")
  (out "~%A parameterised prefix /orgs/{org}: the mount's parameter joins the route's:~%")
  (show :get "/orgs/acme/repos/3" :expect "match org:repo n=3 org=\"acme\"")
  (show :get "/orgs/a%20b/repos/" :expect "match org:repos org=\"a b\"")
  (let ((m (srv:match-route *router* :get "/orgs/acme/repos/3")))
    (out "  match-route: template ~a, params ~s~%" (srv:match-template m) (srv:match-params m))
    (check (srv:match-params m) '(:org "acme" :n 3) "org params"))
  (out "~%A plain Clack app under /static gets :script-name and :path-info:~%")
  (show :get "/static/css/site.css"
        :expect "static-app script-name=\"/static\" path-info=\"/css/site.css\"")
  (show :post "/static/upload" :expect "static-app script-name=\"/static\" path-info=\"/upload\""
        :note "an app mount takes any method")
  (show :get "/static" :expect "static-app script-name=\"/static\" path-info=\"\"")
  (out "~%A router app mounted as a plain app under /legacy (raw segments past its :script-name, 0.5.1):~%")
  (show :get "/legacy/hello/"
        :expect "legacy hello script-name=\"/legacy\" path-info=\"/hello/\"")
  (show :get "/legacy/hello" :expect "308 /legacy/hello/" :note "its 308 keeps the script-name")
  (show :get "/legacy/n/bob" :expect "match legacy:n name=\"bob\"")
  (show :get "/legacy/n/a%2Fb" :expect "match legacy:n name=\"a/b\""
        :note "%2F stays in its segment here too (#30)")
  (show :get "/legacy/nope" :expect "404"))

;;; 8. url-for ----------------------------------------------------------------------------------------

(defun show-url (expected name &rest params)
  (let ((url (apply #'srv:url-for *router* name params)))
    (out "  (url-for r ~s~{ ~s~}) → ~a~%" name params url)
    (check url expected (format nil "url-for ~a" name))
    url))

(defun demo-url-for ()
  (show-url "/" "index")
  (show-url "/users/42" "user" :id 42)
  (show-url "/users/42?tab=posts&page=2" "user" :id 42 :tab "posts" :page 2)
  (show-url "/?q=x+y" "index" :q "x y")
  (show-url "/users/a%20b" "user_by_name" :name "a b")
  (show-url "/users/caf%C3%A9" "user_by_name" :name "café")
  (show-url "/users/a%2Fb" "user_by_name" :name "a/b")
  (show-url "/files/a/b%20c" "file" :p "a/b c")
  (show-url "/price/1.5" "price" :x 1.5d0)
  (show-url "/archive/2026-12-07" "archive_day" :d (make-day 2026 12 7))
  (out "~%Namespaced names, through the mounts:~%")
  (show-url "/admin/stats" "admin:stats")
  (show-url "/admin/reports/2026?format=csv" "admin:report" :year 2026 :format "csv")
  (show-url "/admin/audit/log" "admin:audit:log")
  (show-url "/orgs/acme/repos/3" "org:repo" :org "acme" :n 3)
  (show-url "/orgs/a%20b/repos/" "org:repos" :org "a b")
  (out "~%Round trip: url-for → GET over HTTP → the same values back:~%")
  (loop for (name . params) in '(("user_by_name" :name "a/b")
                                 ("user_by_name" :name "caf é")
                                 ("file" :p "dir/x y.txt")
                                 ("archive_slug" :slug "a?b#c")
                                 ("org:repo" :org "ACME & co" :n 12))
        do (let* ((url (apply #'srv:url-for *router* name params)))
             (multiple-value-bind (status body) (fetch :get url)
               (out "  ~a ~s → ~a → ~d ~a~%" name params url status body))))
  (out "~%A handler builds links from :route.router in its env:~%")
  (show :get "/links" :expect "user=/users/7 report=/admin/reports/2025"))

;;; 9. route-properties, map-routes, route-parameters ----------------------------------------------

(defun demo-map-routes ()
  (out "Set properties after the fact with (setf route-properties):~%")
  (let ((user (srv:match-route-object (srv:match-route *router* :get "/users/1"))))
    (setf (srv:route-properties user) '(:summary "One user by id" :tags ("users")))
    (out "  ~s → ~s~%" user (srv:route-properties user)))
  (out "~%MAP-ROUTES: every route, mounted ones included, with its full template and~%")
  (out "qualified name. Parameters from ROUTE-PARAMETERS. An OpenAPI-like table:~%")
  (let ((n 0))
    (srv:map-routes
     (lambda (route template name)
       (incf n)
       (out "  ~22a ~16a ~31a~@[ params: ~{~a~^, ~}~]~@[ ~s~]~%"
            (or name "-")
            (let ((m (srv:route-methods route)))
              (if (eq m t) "*" (format nil "~{~a~^,~}" m)))
            template
            (mapcar (lambda (p) (format nil "~a:~a" (srv:parameter-name p)
                                        (srv:converter-name (srv:parameter-converter p))))
                    (srv:route-parameters route))
            (srv:route-properties route)))
     *router*)
    (out "  ~d routes (the router app under /legacy and the /static app are not routers: not walked)~%" n)
    (check n 23 "route count")))

;;; 10. Conditions and restarts ---------------------------------------------------------------------

(defun signalled (c)
  (out "  signalled ~a: ~a~%" (type-of c) c))

(defun demo-conditions ()
  (out "MATCH-ROUTE offers USE-VALUE on every ROUTING-ERROR:~%")
  (dolist (case '((:get "/nope") (:delete "/users/42") (:get "/users") (:get "/users/%ZZ")))
    (destructuring-bind (method path) case
      (let ((result
              (handler-bind ((srv:routing-error
                               (lambda (c)
                                 (signalled c)
                                 (typecase c
                                   (srv:route-method-not-allowed
                                    (out "    allowed: ~s~%" (srv:route-allowed-methods c)))
                                   (srv:route-redirect
                                    (out "    location: ~s~%" (srv:route-redirect-location c))))
                                 (out "    invoking USE-VALUE :fallback~%")
                                 (invoke-restart 'use-value :fallback))))
                (srv:match-route *router* method path))))
        (out "  (match-route r ~s ~s) returned ~s~%" method path result)
        (check result :fallback "use-value"))))
  (out "~%URL-FOR offers USE-VALUE on URL-BUILD-ERROR and ROUTE-NOT-DEFINED:~%")
  (dolist (case '(("nope") ("admin:nope") ("user") ("user" :id "abc") ("user" :id -1)
                  ("item" :u "xyz") ("archive_day" :d "2026-12-07")))
    (let ((result
            (handler-bind ((srv:url-build-error
                             (lambda (c)
                               (signalled c)
                               (out "    invoking USE-VALUE \"#\"~%")
                               (invoke-restart 'use-value "#"))))
              (apply #'srv:url-for *router* case))))
      (out "  (url-for r~{ ~s~}) returned ~s~%" case result)
      (check result "#" "url-for use-value")))
  (out "~%ADD-ROUTE on the live router: a second \"version\" route. REPLACE-ROUTE swaps it in:~%")
  (show :get "/version" :expect "v1")
  (handler-bind ((srv:route-conflict
                   (lambda (c)
                     (signalled c)
                     (out "    existing: ~s~%" (srv:route-conflict-existing c))
                     (out "    invoking REPLACE-ROUTE~%")
                     (invoke-restart 'srv:replace-route))))
    (srv:add-route *router* "/version"
                   (lambda (env) (declare (ignore env)) '(200 (:content-type "text/plain") ("v2")))
                   :name "version"))
  (show :get "/version" :expect "v2" :note "the server answers with the new route")
  (out "~%On a scratch router: same shape with an overlapping method, no name.~%")
  (let ((r (srv:make-router)))
    (srv:add-route r "/u/{id:int}" (endpoint "u-get") :name "u-get")
    (srv:add-route r "/u/{x:int}" (endpoint "u-del") :name "u-del" :method :delete)
    (out "  /u/{id:int} GET and /u/{x:int} DELETE: no overlap, no conflict~%")
    (handler-case (srv:add-route r "/u/{n:int}" (endpoint "u-any") :method t)
      (srv:route-conflict (c)
        (signalled c)
        (out "    handler-case: the conflict stops ADD-ROUTE, the table is unchanged~%")))
    (handler-bind ((srv:route-conflict
                     (lambda (c)
                       (signalled c)
                       (out "    invoking REPLACE-ROUTE~%")
                       (invoke-restart 'srv:replace-route))))
      (srv:add-route r "/u/{n:int}" (endpoint "u-any") :name "u-any" :method t))
    (let ((names '()))
      (srv:map-routes (lambda (route tpl name) (declare (ignore route)) (push (list name tpl) names)) r)
      (out "  routes now: ~s~%" (reverse names))
      (check (reverse names) '(("u-any" "/u/{n:int}")) "replace-route")))
  (out "~%MOUNT with a namespace already taken:~%")
  (let ((r (srv:make-router)) (a (srv:make-router)) (b (srv:make-router)))
    (srv:add-route a "/x" (endpoint "a") :name "x")
    (srv:add-route b "/y" (endpoint "b") :name "y")
    (srv:mount r "/one" a :namespace "ns")
    (handler-bind ((srv:route-conflict
                     (lambda (c)
                       (signalled c)
                       (out "    invoking REPLACE-ROUTE~%")
                       (invoke-restart 'srv:replace-route))))
      (srv:mount r "/two" b :namespace "ns"))
    (out "  (url-for r \"ns:y\") → ~a~%" (srv:url-for r "ns:y"))
    (check (srv:url-for r "ns:y") "/two/y" "mount replace")
    (handler-case (srv:match-route r :get "/one/x")
      (srv:route-not-found (c) (incf *checks*) (out "  /one/x is gone: ~a~%" c))))
  (out "~%ADD-ROUTE argument errors:~%")
  (handler-case (srv:add-route (srv:make-router) "/x" (endpoint "x") :name "a:b")
    (srv:route-template-error (c) (incf *checks*) (signalled c))))

;;; Entry ----------------------------------------------------------------------------------------------

(defun version-of (system)
  (asdf:component-version (asdf:find-system system)))

(defun run-demos (&key (port *port*))
  (setf http-backend-async:*event-backend-maker* #'event-backend-libuv:make-libuv-backend)
  (let* ((*port* port)
         (*checks* 0) (*mismatches* 0) (*failed-sections* '())
         (*print-pretty* nil)
         (*router* (progn (setf *match-log* '()) (build-router)))
         (hp:*http-backend* (http-backend-async:make-async-backend))
         (hp:*http-client* (hp:make-http-client hp:*http-backend*)))
    (out "http-server-protocol ~a, http-server-backend-hunchentoot ~a,~%"
         (version-of "http-server-protocol") (version-of "http-server-backend-hunchentoot"))
    (out "http-protocol ~a, http-backend-async ~a on event-backend-libuv ~a,~%"
         (version-of "http-protocol") (version-of "http-backend-async")
         (version-of "event-backend-libuv"))
    (out "encoding-protocol ~a (~a ~a)~%" (version-of "encoding-protocol")
         (lisp-implementation-type) (lisp-implementation-version))
    (srv:with-server (server (demo-app *router*) :port port)
      (progn
        (section "1. One router, one loopback server"
          (out "  serving (router-app *router* :on-match … :not-found …) on http://~a:~d/~%"
               (srv:server-host server) (srv:server-port server))
          (out "  client: http:request through http-backend-async, :max-redirects 0~%")
          (out "  each route's handler answers \"match <name> <param>=<value> …\"~%"))
        (section "2. Templates and converters" (demo-converters))
        (section "3. Match order and backtracking" (demo-order))
        (section "4. Method dispatch: HEAD, 405 + Allow" (demo-methods))
        (section "5. Trailing slash: 308" (demo-slash))
        (section "6. Percent-encoding: %2F, 400 on a bad escape" (demo-percent))
        (section "7. Mounts" (demo-mounts))
        (section "8. url-for" (demo-url-for))
        (section "9. route-properties, map-routes, route-parameters" (demo-map-routes))
        (section "10. Conditions and restarts" (demo-conditions))
        (section "11. Cross-check: the same table through Werkzeug" (demo-werkzeug))
        (section "12. :on-match access log"
          (out "  ~d requests dispatched to a route or mount; the last five:~%" (length *match-log*))
          (loop for (method path template) in (subseq *match-log* 0 (min 5 (length *match-log*)))
                do (out "    ~7a ~32a template ~a~%" method path template)))))
    (out "~&~%server stopped~%")
    (banner "Summary")
    (out "~d checks, ~d mismatches~:[~;, sections stopped: ~:*~{~a~^; ~}~]~%"
         *checks* *mismatches* (reverse *failed-sections*))
    (values *mismatches*)))
