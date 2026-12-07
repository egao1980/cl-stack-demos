;;;; Section 11: the main route table through Werkzeug and through the router.
;;;;
;;;; python/werkzeug_routes.py has the same routes, requests and builds. Its
;;;; output is python/werkzeug-output.txt (regenerate: see README). Here the
;;;; same requests go over HTTP to the live server, the same builds go through
;;;; URL-FOR, each as one line of the same shape, and the lines are compared.

(in-package #:harness-demos-routes)

(defparameter +requests+
  ;; The REQUESTS of python/werkzeug_routes.py, in order.
  '((:get "/") (:head "/") (:post "/")
    (:get "/users/") (:post "/users/") (:get "/users") (:get "/users?page=2")
    (:get "/users/new") (:get "/users/42") (:get "/users/007")
    (:put "/users/42") (:delete "/users/42") (:put "/users/bob")
    (:get "/users/bob") (:get "/users/-1") (:get "/users/42/")
    (:get "/users/42/posts") (:get "/users/bob/posts") (:get "/users/42/tab")
    (:get "/users/a%20b") (:get "/users/caf%C3%A9")
    (:get "/users/a%2Fb") (:get "/users/a%2Fb/tab") (:get "/users/%ZZ")
    (:get "/files/a") (:get "/files/a/b/c") (:get "/files/a%2Fb")
    (:get "/files/a/meta") (:get "/files/a/b/meta") (:get "/files/a/meta/meta")
    (:get "/files") (:get "/files/")
    (:get "/price/1.5") (:get "/price/10.25") (:get "/price/1") (:get "/price/-1.5")
    (:get "/items/0F14D0AB-9605-4A62-A9E4-5ED26688389B")
    (:delete "/items/0f14d0ab-9605-4a62-a9e4-5ed26688389b")
    (:post "/items/0f14d0ab-9605-4a62-a9e4-5ed26688389b")
    (:get "/items/not-a-uuid")
    (:get "/about") (:get "/about/") (:options "/about")
    (:get "/archive/2026-12-07") (:get "/archive/2026-13-45") (:get "/archive/latest")
    (:get "/admin/stats") (:post "/admin/stats") (:get "/admin/reports/2026")
    (:get "/admin/reports/x") (:get "/nope")))

(defparameter +builds+
  ;; The BUILDS of python/werkzeug_routes.py, in order.
  `(("index") ("index" :q "x y") ("users")
    ("user" :id 42) ("user_by_name" :name "a b")
    ("user_by_name" :name "café") ("user_by_name" :name "a/b")
    ("user_posts" :id 7 :page "2")
    ("file" :p "a/b c") ("price" :x 1.5d0)
    ("item" :u "0f14d0ab-9605-4a62-a9e4-5ed26688389b")
    ("archive_day" :d ,(make-day 2026 12 7))
    ("admin:stats") ("admin:report" :year 2026 :format "csv")))

(defparameter +expected-differences+
  ;; Left-hand side of the line → why the router answers otherwise.
  '(("GET /users/a%2Fb"
     "%2F stays inside its segment: one {name}. Werkzeug decodes first: /users/a/b, no route (README)")
    ("GET /users/a%2Fb/tab"
     "same: {name}=\"a/b\" then /tab. Werkzeug sees /users/a/b/tab")
    ("GET /users/%ZZ"
     "a bad escape is 400 here (from Hunchentoot itself, #29). WSGI's unquote keeps %ZZ as text")
    ("GET /archive/2026-13-45"
     "a converter that refuses a value backtracks to {slug}. Werkzeug's ValidationError ends in 404")
    ("build user_by_name name=\"a/b\""
     "url-for encodes / in a {name} as %2F, so the URL matches the route again. Werkzeug's /users/a/b matches nothing")))

(defun request-line (method path)
  (format nil "~a ~a -> ~a" method path (reply-line method path)))

(defun build-line (name &rest params)
  (format nil "build ~a~{ ~a~} -> ~a" name
          (sort (loop for (k v) on params by #'cddr
                      collect (format nil "~(~a~)=~a" k
                                      (typecase v
                                        (string (format nil "\"~a\"" v))
                                        (double-float (format nil "~f" v))
                                        (t (princ-to-string v)))))
                #'string<)
          (apply #'srv:url-for *router* name params)))

(defun line-key (line)
  (subseq line 0 (search " -> " line)))

(defun read-werkzeug-output ()
  (with-open-file (in (asdf:system-relative-pathname "harness-demos-routes"
                                                     "python/werkzeug-output.txt")
                      :external-format :utf-8)
    (loop for line = (read-line in nil) while line collect line)))

(defun demo-werkzeug ()
  (let* ((wz (read-werkzeug-output))
         (ours (append (loop for (method path) in +requests+ collect (request-line method path))
                       (loop for build in +builds+ collect (apply #'build-line build))))
         (same 0) (expected 0) (unexpected 0))
    (out "  ~a (python/werkzeug-output.txt, from python/werkzeug_routes.py) vs this router.~%"
         (first wz))
    (out "  ~d requests over HTTP + ~d url-for builds. One line each; a difference shows both.~%~%"
         (length +requests+) (length +builds+))
    (check (length (rest wz)) (length ours) "line count")
    (loop for w in (rest wz)
          for o in ours
          do (check (line-key o) (line-key w) "same request")
             (cond ((string= o w)
                    (incf same)
                    (out "  same  ~a~%" o))
                   (t
                    (let ((why (second (assoc (line-key o) +expected-differences+
                                              :test #'string=))))
                      (if why (incf expected) (incf unexpected))
                      (out "  ~:[DIFF~;known~] router:   ~a~%        werkzeug: ~a~%~@[        why: ~a~%~]"
                           why o w why)
                      (unless why (check o w "werkzeug line"))))))
    (out "~%  ~d same, ~d known differences, ~d unexpected~%" same expected unexpected)
    (check expected (length +expected-differences+) "known differences")))
