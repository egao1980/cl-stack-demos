;;;; For record-page.sh: the pictures go into the directory $FRAMES.

(unless (uiop:symbol-call :harness-demos-ui-webview/page
                          (cdr (assoc (uiop:getenv "DEMO") '(("page" . :run-demo) ("editing" . :run-editing) ("charts" . :run-charts)
                                                             ("drawings" . :run-drawings))
                                      :test #'equal))
                          :frames (uiop:ensure-directory-pathname (uiop:getenv "FRAMES")))
  (uiop:quit 1))
