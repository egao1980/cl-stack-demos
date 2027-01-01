(defsystem "harness-demos-http-fetch"
  :version "0.3.0"
  :description "Demo of http-backend-fetch 0.3.0: HTTP requests of a Lisp image in a web worker, in a browser (web/) and with the loopback bridge standing in for the browser: a JSON document, a binary download, a streamed response, a request the browser refuses and options it does not leave to a script, each as its condition, and the browser's cache mode"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-http-fetch/app"
               (:version "http-backend-fetch" "0.3.0"))
  :serial t
  :pathname "src"
  :components ((:file "demo")))

;;; The application: what is in the .wasm. It names the facade and protocols, no backend.
(defsystem "harness-demos-http-fetch/app"
  :depends-on ((:version "cl-stack-web-worker" "0.5.1")
               (:version "http-protocol" "0.17.0")
               (:version "js-bridge-protocol" "0.2.0")
               (:version "json-protocol" "0.22.0")
               (:version "encoding-protocol" "0.26.1")
               (:version "cl-stack-config" "0.3.2"))
  ;; cl-repo bundle --target emscripten/wasm32: what worker.js calls by name, and the file
  ;; that puts the JavaScript halves of the loaded systems into the bundle.
  :properties (:cl-repo (:bundle (:name "app"
                                  :keep-functions ("http-fetch-app:start" "http-fetch-app:entry")
                                  :after-load "web/js-modules.lisp")))
  :pathname "src"
  :components ((:file "app")))

;;; Worlds to compare, each stripped to what its functions reach: the facade's other
;;; dependencies, the same with http-protocol, and that with http-backend-fetch.
(defsystem "harness-demos-http-fetch/without"
  :depends-on ("js-bridge-protocol" (:feature :miser "js-bridge-backend-miser") "json-protocol"
               "event-protocol" "log-protocol" "cl-stack-config" "cl-stack-pathlib"
               "web-worker-storage")
  :properties (:cl-repo (:bundle (:name "without"
                                  :keep-functions ("js-bridge-protocol:handle-message"
                                                   "js-bridge-protocol:js-call-async"
                                                   "js-bridge-backend-miser:make-miser-bridge"
                                                   "event-protocol:sleep*"
                                                   "log-protocol:log-record"
                                                   "cl-stack-config:load-config"
                                                   "web-worker-storage:mount-storage")))))

(defsystem "harness-demos-http-fetch/with-protocol"
  :depends-on ("harness-demos-http-fetch/without" "http-protocol")
  :properties (:cl-repo (:bundle (:name "with-protocol"
                                  :keep-functions ("js-bridge-protocol:handle-message"
                                                   "js-bridge-protocol:js-call-async"
                                                   "js-bridge-backend-miser:make-miser-bridge"
                                                   "event-protocol:sleep*"
                                                   "log-protocol:log-record"
                                                   "cl-stack-config:load-config"
                                                   "web-worker-storage:mount-storage"
                                                   "http:get"
                                                   "http-protocol:send-async"
                                                   "http-protocol:make-http-client"
                                                   "http-protocol:cancel-request"
                                                   "http-protocol:body-pipe-on-data")))))

(defsystem "harness-demos-http-fetch/with-backend"
  :depends-on ("harness-demos-http-fetch/with-protocol" "http-backend-fetch")
  :properties (:cl-repo (:bundle (:name "with-backend"
                                  :keep-functions ("js-bridge-protocol:handle-message"
                                                   "js-bridge-protocol:js-call-async"
                                                   "js-bridge-backend-miser:make-miser-bridge"
                                                   "event-protocol:sleep*"
                                                   "log-protocol:log-record"
                                                   "cl-stack-config:load-config"
                                                   "web-worker-storage:mount-storage"
                                                   "http:get"
                                                   "http-protocol:send-async"
                                                   "http-protocol:make-http-client"
                                                   "http-protocol:cancel-request"
                                                   "http-protocol:body-pipe-on-data"
                                                   "http-backend-fetch:make-fetch-backend")))))
