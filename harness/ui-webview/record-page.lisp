;;;; For record-page.sh: the pictures go into the directory $FRAMES.

(unless (uiop:symbol-call :harness-demos-ui-webview/page
                          (if (equal (uiop:getenv "DEMO") "editing") :run-editing :run-demo)
                          :frames (uiop:ensure-directory-pathname (uiop:getenv "FRAMES")))
  (uiop:quit 1))
