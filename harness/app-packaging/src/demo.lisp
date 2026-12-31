;;;; `greeter' (../greeter/), built once, described once, packaged for three targets.

(in-package #:harness-demos-app-packaging)

(defun greeter-directory ()
  (asdf:system-relative-pathname "harness-demos-app-packaging" "greeter/"))

;;; 1. The executable

(defun cl-repo-program ()
  ;; On Windows `cl-repo' is a .cmd, and FIND-PROGRAM looks for a name without a type
  ;; as .exe only (egao1980/process-protocol#71), so the file is named in full there.
  (or (stack-process:find-program (if (uiop:os-windows-p) "cl-repo.cmd" "cl-repo"))
      (error "No cl-repo on PATH.")))

(defun build-program (system directory &key gui)
  "Bundle SYSTEM, whose sources are in DIRECTORY, and return the directory with its
executable. GUI: a program with a window, which needs no console."
  (section "1. Build the executable")
  (say "in ~a/: ~{~a~^ ~}" system (bundle-command system :gui gui))
  (let* ((bundle (bundle-application system :directory directory :gui gui
                                            :cl-repo (cl-repo-program)))
         (manifest (or (bundle-manifest bundle)
                       (error "~a has no bundle.sexp: cl-repo 0.57.0 or later is needed."
                              (path-text bundle)))))
    (say "=> ~a" (path-text bundle))
    (destructuring-bind (&key executable application-type os arch libraries helpers
                         &allow-other-keys)
        manifest
      (say "bundle.sexp: ~a, a ~(~a~) program for ~a/~a" executable application-type os arch)
      (say "  native libraries: ~d, helper programs: ~:[none~;~:*~{~a~^, ~}~]"
           (length libraries) helpers))
    bundle))

;;; 2. The description

(defun icon-png-octets (side)
  "A SIDE x SIDE PNG made in memory: a disc on a transparent ground."
  (let ((pixels (make-array (* 4 side side) :element-type '(unsigned-byte 8)
                                            :initial-element 0))
        (radius (/ side 2)))
    (dotimes (y side)
      (dotimes (x side)
        (when (< (+ (expt (- x radius -1/2) 2) (expt (- y radius -1/2) 2))
                 (expt radius 2))
          (replace pixels (list 40 (floor (* 200 y) side) 180 255)
                   :start1 (* 4 (+ x (* y side)))))))
    (image-protocol:encode-image
     (image-protocol:make-image :width side :height side :format :rgba :pixels pixels)
     :png)))

(defun describe-greeter (bundle &key (maintainer "Jane Doe <jane@example.org>")
                                  (kind :console))
  "The one description. BUNDLE is the directory `cl-repo bundle' wrote."
  (make-application
   :name "greeter" :version "1.0.0" :display-name "Greeter"
   :identifier "org.example.greeter" :maintainer maintainer
   :summary "Prints a greeting"
   :payloads (list (make-payload :source bundle :role :program)
                   (make-payload :source (format nil "Describe once, package three times.~%")
                                 :role :resource :destination "motto.txt"))
   :entry-points (list (make-entry-point :name "greeter" :executable "greeter"
                                         :kind kind :on-path t))
   :icons (make-icon-set :sources (list (icon-png-octets 256)))
   :desktop-entry (make-desktop-entry :categories '("Utility"))
   :services (list (make-service :name "greeter-hourly"
                                 :description "Greets every hour"
                                 :entry-point "greeter" :arguments '("--every" "3600")
                                 :restart :on-failure :restart-delay 5
                                 :after '(:network)))
   :requirements (list (make-requirement :format :deb :name "libc6" :version ">= 2.31"))))

(defun show-description (application)
  (section "2. Describe the application, once")
  (say "~a ~a (~a)" (application-name application) (application-version application)
       (application-identifier application))
  (dolist (payload (application-payloads application))
    (say "payload ~(~s~): ~a" (payload-role payload)
         (if (pathnamep (payload-source payload))
             (path-text (payload-source payload))
             (payload-destination payload))))
  (say "features used:~{~%    ~(~s~)~}" (mapcar #'car (application-features application))))

;;; 3. Three targets

(defun backends ()
  (list (app-package-backend-deb:make-deb-backend)
        (app-package-backend-macos:make-macos-app-backend)
        (app-package-backend-windows:make-windows-portable-backend)))

(defun foreign-executable-p (condition)
  "True when all that CONDITION complains about is that the executable is another OS's."
  (every (lambda (problem)
           (member (problem-kind problem) '(:missing-executable :not-a-pe-executable)))
         (invalid-application-problems condition)))

(defun package-for-all (application directory)
  "Package APPLICATION for every target. Returns the result for this machine's OS, or NIL
when a target failed for another reason than a foreign executable."
  (section "3. Package it for three targets")
  (let ((host-result nil) (ok t))
    (dolist (backend (backends) (and ok host-result))
      (multiple-value-bind (result condition) (report-package application backend directory)
        (cond ((host-backend-p backend) (setf host-result result))
              (result)
              ((foreign-executable-p condition)
               (say "skipped on this machine: the bundle's executable is a ~(~a~) one~%"
                    (host-os)))
              (t (setf ok nil)))))))

;;; 4. The installed program

(defun installed-program (result directory)
  "The native namestring of the primary executable of RESULT, unpacked under DIRECTORY."
  (let* ((application (package-result-application result))
         (path (entry-point-path (application-primary-entry-point application)
                                 application (package-result-backend result))))
    (uiop:native-namestring
     (merge-pathnames (uiop:parse-unix-namestring path) directory))))

(defun run-installed (result directory)
  "Unpack RESULT under DIRECTORY and run its program there. True when it found its resource."
  (section "4. Unpack this machine's package and run the program from it")
  (unpack-package result directory)
  (let ((program (installed-program result directory)))
    (multiple-value-bind (code output errors)
        (stack-process:run (list program "--name" "package" "--where")
                           :output :string :error-output :string)
      (say-text (format nil "~a --name package --where" (path-text program))
                (path-text output))
      (unless (equal errors "")
        (say-text "standard error:" errors))
      (say "exit code ~d" code)
      (and (eql code 0)
           (search "motto: Describe once, package three times." output)
           t))))

;;; 5. When it does not work

(defun replace-existing (result)
  "Build RESULT's package again in the same directory. True when PACKAGE-EXISTS was
signalled and its CONTINUE restart wrote the same bytes."
  (let ((path (package-result-path result))
        (checksum (package-result-checksum result))
        (signalled nil))
    (say "the same package into the same directory:")
    (let ((again (handler-bind
                     ((unsupported-feature #'muffle-warning)
                      (package-exists
                        (lambda (condition)
                          (setf signalled t)
                          (say "package-exists: ~a" condition)
                          (say "=> the CONTINUE restart: replace it")
                          (continue condition))))
                   (build-package (package-result-application result)
                                  (package-result-backend result)
                                  :output-directory (uiop:pathname-directory-pathname path)))))
      (let ((same (equal checksum (package-result-checksum again))))
        (say "replaced; same sha256 as before: ~:[no~;yes~]" same)
        (and signalled same)))))

(defun refused-for (problem application backend)
  "True when BACKEND refuses APPLICATION with a problem of the kind PROBLEM."
  (handler-case
      (handler-bind ((unsupported-feature #'muffle-warning))
        (validate-application application backend)
        nil)
    (invalid-application (condition)
      (say "invalid-application:")
      (say-problems condition)
      (and (find problem (invalid-application-problems condition) :key #'problem-kind)
           t))))

(defun without-maintainer (bundle)
  "True when the .deb backend refuses a description with no maintainer."
  (terpri)
  (say "a .deb of a description without a maintainer:")
  (refused-for :missing-maintainer (describe-greeter bundle :maintainer nil)
               (app-package-backend-deb:make-deb-backend)))

(defun console-for-a-window (bundle)
  "True when the Windows backend refuses the console program in BUNDLE as one with a
window. BUNDLE's bundle.sexp says which it is."
  (terpri)
  (say "a Windows package that takes this console program for one with a window:")
  (refused-for :console-bundle (describe-greeter bundle :kind :gui)
               (app-package-backend-windows:make-windows-portable-backend)))

(defun run-demos ()
  "Run every step. True when each did what it should."
  (stack-pathlib:with-temp-directory (temporary :prefix "app-packaging-")
    (let* ((temporary (uiop:ensure-directory-pathname (stack-pathlib:path-pathname temporary)))
           (packages (merge-pathnames "packages/" temporary))
           (installed (merge-pathnames "installed/" temporary))
           (*labels* (append (directory-labels temporary "<tmp>/")
                             (directory-labels (greeter-directory) "greeter/")))
           (bundle (build-program "greeter" (greeter-directory)))
           (application (describe-greeter bundle)))
      (show-description application)
      (let* ((result (package-for-all application packages))
             (ran (and result (run-installed result installed)))
             (replaced (progn (section "5. Conditions and restarts")
                         (and result (replace-existing result))))
             (refused (without-maintainer bundle))
             (console (console-for-a-window bundle))
             (ok (and result ran replaced refused console)))
        (format t "~%~:[Something did not go as expected.~;Every step did what it should.~]~%" ok)
        (and ok t)))))
