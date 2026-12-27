;;;; For record-rules.sh: the pictures go into the directory $FRAMES.

(uiop:symbol-call :harness-demos-ui-layout/film :write-film
                  (uiop:ensure-directory-pathname (uiop:getenv "FRAMES")))
