;;;; The UI part: `hello-window' (../hello-window/), a ui-protocol program with the webview
;;;; backend, packaged for Windows and started from the package. It needs a desktop, so it
;;;; is an entry of its own and not a step of RUN-DEMOS.

(in-package #:harness-demos-app-packaging)

(defun demo-file (name)
  (asdf:system-relative-pathname "harness-demos-app-packaging" name))

(defun describe-hello-window (bundle)
  "BUNDLE has the executable, built for a window, its native libraries and the webview's
helper program. The picture is a file of the page, a resource."
  (make-application
   :name "hello-window" :version "1.0.0" :display-name "Hello window"
   :identifier "org.example.hello-window" :summary "Shows a window"
   :payloads (list (make-payload :source bundle :role :program)
                   (make-payload :source (icon-png-octets 192)
                                 :role :resource :destination "www/picture.png"))
   :entry-points (list (make-entry-point :name "hello-window" :executable "hello-window"
                                         :kind :gui))
   :icons (make-icon-set :sources (list (icon-png-octets 256)))
   :desktop-entry (make-desktop-entry :categories '("Utility"))))

(defun start-installed-window (result directory video)
  "Unpack RESULT under DIRECTORY and have ../start-window.ps1 start and check its program.
True when every check held."
  (section "4. Unpack the package and start the program as a double click does")
  (unpack-package result directory)
  (let ((program (installed-program result directory))
        (powershell (or (stack-process:find-program "pwsh")
                        (error "No pwsh (PowerShell 7) on PATH."))))
    (multiple-value-bind (code output errors)
        (stack-process:run
         (append (list powershell "-NoProfile" "-File"
                       (uiop:native-namestring (demo-file "start-window.ps1"))
                       "-Program" program "-Title" "Hello from a package")
                 (when video
                   (list "-Video" (uiop:native-namestring video))))
         :output :string :error-output :string)
      (say-text (format nil "~a --close-after 7" (path-text program)) (path-text output))
      (unless (equal errors "")
        (say-text "standard error:" (path-text errors)))
      (eql code 0))))

(defun run-ui-demo (&key (video (demo-file "hello-window.mp4")))
  "Package a program with a window and start it from the package, on Windows with a desktop.
VIDEO is the film to write (needs ffmpeg), or NIL. True when each step did what it should."
  (unless (uiop:os-windows-p)
    (format t "The UI part packages for Windows and opens a window there; this is ~(~a~).~%"
            (host-os))
    (return-from run-ui-demo nil))
  (stack-pathlib:with-temp-directory (temporary :prefix "app-packaging-ui-")
    (let* ((temporary (uiop:ensure-directory-pathname (stack-pathlib:path-pathname temporary)))
           (sources (demo-file "hello-window/"))
           (*labels* (append (directory-labels temporary "<tmp>/")
                             (directory-labels sources "hello-window/")))
           (application (describe-hello-window (build-program "hello-window" sources :gui t))))
      (show-description application)
      (section "3. Package it for Windows")
      (let* ((result (report-package
                      application (app-package-backend-windows:make-windows-portable-backend)
                      (merge-pathnames "packages/" temporary)))
             (ok (and result
                      (start-installed-window result (merge-pathnames "installed/" temporary)
                                              video))))
        (format t "~%~:[Something did not go as expected.~;Every step did what it should.~]~%" ok)
        ok))))
