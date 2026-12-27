;;;; For record-views.sh: the pictures go into the directory $FRAMES.

(uiop:symbol-call :harness-demos-ui-layout/film-views :write-film
                  (uiop:ensure-directory-pathname (uiop:getenv "FRAMES")))
