;;;; world.lisp -- load the application on the native VM and save a world.
;;;; FIBER_DEMO_TREES  ":"-separated directories with the systems
;;;; FIBER_DEMO_WORK   where the compiled files and the world go
;;;; MISER_ASDF        asdf.lisp

(load (miser-sys:getenv "MISER_ASDF"))

(asdf:initialize-source-registry
 `(:source-registry
   ,@(loop for directory in (uiop:split-string (uiop:getenv "FIBER_DEMO_TREES") :separator ":")
           collect `(:tree ,directory))
   :ignore-inherited-configuration))

(asdf:initialize-output-translations
 `(:output-translations (t (,(uiop:getenv "FIBER_DEMO_WORK") "fasl" :**/ :*.*.*))
                        :ignore-inherited-configuration))

(asdf:load-system "cl-stack-executors")

(asdf:load-system "event-protocol/promises")

(load (merge-pathnames "app.lisp" *load-truename*))

(miser-exe:save-the-world (concatenate 'string (uiop:getenv "FIBER_DEMO_WORK") "/app") :exit t)
