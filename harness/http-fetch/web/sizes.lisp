;;;; sizes.lisp -- Worlds to compare: the facade's other dependencies, the same with
;;;; http-protocol, and that with http-backend-fetch. build-site.sh sets *WORLD* to one of
;;;; them, and strips each world to what *ROOTS* reach.

(in-package #:cl-user)

(defvar *systems*)
(defvar *fasls*)
(defvar *world*)

(asdf:initialize-source-registry
 (list :source-registry (list :tree *systems*) :ignore-inherited-configuration))
(asdf:initialize-output-translations
 (list :output-translations (list t *fasls*) :ignore-inherited-configuration))

(defvar *roots* '() "The functions that the world is for.")

(defun add (systems functions)
  (map nil #'asdf:load-system systems)
  (dolist (function functions)
    (push (uiop:find-symbol* (second function) (first function)) *roots*)))

(add '("js-bridge-protocol" "js-bridge-backend-miser" "json-protocol" "event-protocol"
       "log-protocol" "cl-stack-config" "cl-stack-pathlib" "web-worker-storage")
     '((:js-bridge-protocol :handle-message) (:js-bridge-protocol :js-call-async)
       (:js-bridge-backend-miser :make-miser-bridge) (:event-protocol :sleep*)
       (:log-protocol :log-record) (:cl-stack-config :load-config)
       (:web-worker-storage :mount-storage)))
(unless (string= *world* "without")
  (add '("http-protocol")
       '((:http :get) (:http-protocol :send-async) (:http-protocol :make-http-client)
         (:http-protocol :cancel-request) (:http-protocol :body-pipe-on-data))))
(when (string= *world* "with-backend")
  (add '("http-backend-fetch") '((:http-backend-fetch :make-fetch-backend))))
