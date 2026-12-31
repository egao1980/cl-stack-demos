;;;; Package a description for one target and print what came out. Nothing here
;;;; knows which application it is: REPORT-PACKAGE takes any description and backend.

(in-package #:harness-demos-app-packaging)

;;; Output. Absolute paths are printed under a label, so that two runs print the same.

(defvar *labels* '()
  "Directories and the labels to print for them: a list of (native-namestring . label).")

(defun directory-labels (directory label)
  "Entries of *LABELS* for DIRECTORY, as it was given and with links and short names resolved."
  (loop for path in (list directory (truename directory))
        for native = (uiop:native-namestring path)
        collect (cons native label)
        collect (cons (substitute #\/ #\\ native) label)))

(defun labelled (text)
  (loop for (native . label) in *labels*
        do (setf text (uiop:frob-substrings text (list native) label)))
  text)

(defun path-text (path)
  "PATH, a pathname or a native namestring, as it is printed: labelled, with / between names."
  (substitute #\/ #\\ (labelled (if (pathnamep path) (uiop:native-namestring path) path))))

(defun section (title)
  (format t "~&~%== ~a~%~%" title))

(defun say (control &rest arguments)
  (format t "~&  ~a~%"
          (string-right-trim " " (labelled (apply #'format nil control arguments)))))

(defun say-text (title text)
  "Print TEXT, a generated file or a program's output, line by line under TITLE."
  (say "~a" title)
  (dolist (line (uiop:split-string (string-right-trim '(#\Newline #\Return) text)
                                   :separator '(#\Newline)))
    (say "  | ~a" (string-right-trim '(#\Return) line))))

;;; Targets

(defun host-os ()
  "This machine's OS, as BACKEND-OS names it."
  (cond ((uiop:os-windows-p) :windows)
        ((uiop:os-macosx-p) :darwin)
        (t :linux)))

(defun host-backend-p (backend)
  (eq (backend-os backend) (host-os)))

;;; Reading a package back

(defgeneric open-package-files (backend path)
  (:documentation "The archive in the package at PATH that holds the installed files.")
  (:method ((backend app-package-backend-deb:deb-backend) path)
    (let ((package (compression-protocol:open-archive path :format :ar)))
      (unwind-protect
           (compression-protocol:open-archive
            (compression-protocol:read-entry package "data.tar.gz") :format :tar.gz)
        (compression-protocol:close-archive package))))
  (:method ((backend app-package-backend-macos:macos-app-backend) path)
    (compression-protocol:open-archive path :format :tar.gz))
  (:method ((backend app-package-backend-windows:windows-portable-backend) path)
    (compression-protocol:open-archive path :format :zip)))

(defun call-with-package-files (function result)
  "Call FUNCTION with the archive of the installed files of RESULT and its file entries."
  (let ((archive (open-package-files (package-result-backend result)
                                     (package-result-path result))))
    (unwind-protect
         (funcall function archive
                  (remove-if #'compression-protocol:archive-entry-directory-p
                             (compression-protocol:archive-entries archive)))
      (compression-protocol:close-archive archive))))

(defun say-files (result)
  (call-with-package-files
   (lambda (archive entries)
     (declare (ignore archive))
     (say "files, read back from the package (~d):" (length entries))
     (dolist (entry entries)
       (say "  ~@[~4,'0o ~]~a" (compression-protocol:archive-entry-mode entry)
            (compression-protocol:archive-entry-name entry))))
   result))

(defun unpack-package (result directory)
  "Write the installed files of RESULT under DIRECTORY, with their modes."
  (call-with-package-files
   (lambda (archive entries)
     (dolist (entry entries)
       (let ((path (stack-pathlib:joinpath
                    directory (compression-protocol:archive-entry-name entry))))
         (stack-pathlib:mkdir (stack-pathlib:parent path))
         (stack-pathlib:write-bytes path (compression-protocol:read-entry archive entry)
                                    :mode (or (compression-protocol:archive-entry-mode entry)
                                              #o644)))))
   result)
  directory)

;;; What each target makes of the description

(defgeneric say-target-facts (backend application result)
  (:documentation "Print a few generated files of the package RESULT.")
  (:method ((backend app-package-backend-deb:deb-backend) application result)
    (declare (ignore result))
    (say-text "control:" (app-package-backend-deb:control-file application backend))
    (dolist (service (application-services application))
      (say-text (format nil "~a.service:" (service-name service))
                (app-package-backend-deb:systemd-unit application service backend))))
  (:method ((backend app-package-backend-macos:macos-app-backend) application result)
    (declare (ignore result))
    (say-text "Info.plist:" (app-package-backend-macos:info-plist application backend))
    (dolist (service (application-services application))
      (let ((plist (app-package-backend-macos:launchd-plist application service backend)))
        (when plist
          (say-text (format nil "launchd agent ~a:" (service-name service)) plist)))))
  (:method ((backend app-package-backend-windows:windows-portable-backend) application result)
    (let ((entry-point (application-primary-entry-point application))
          (services (app-package-backend-windows:services-json application backend)))
      (call-with-package-files
       (lambda (archive entries)
         (declare (ignore entries))
         (say "PE subsystem of the packaged ~a: ~(~a~)"
              (entry-point-name entry-point)
              (app-package-backend-windows:pe-subsystem
               (compression-protocol:read-entry
                archive (entry-point-path entry-point application backend)))))
       result)
      (when services
        (say-text "services.json:" services)))))

(defun say-problems (condition)
  (dolist (problem (invalid-application-problems condition))
    (say "  ~(~s~): ~a" (problem-kind problem) (problem-message problem))))

(defun report-package (application backend directory)
  "Build the package of APPLICATION for BACKEND in DIRECTORY and print what the target
cannot express, the package and what is in it. Returns the PACKAGE-RESULT, or NIL and the
INVALID-APPLICATION when the backend refuses the description."
  (say "-- ~(~a~), for ~(~a~) --" (backend-format backend) (backend-os backend))
  (handler-case
      (let ((result (handler-bind
                        ((unsupported-feature
                           (lambda (warning)
                             (say "left out: ~(~s~): ~a" (unsupported-feature-name warning)
                                  (unsupported-feature-reason warning))
                             (muffle-warning warning))))
                      (build-package application backend :output-directory directory))))
        (say "~a, ~:d bytes" (file-namestring (package-result-path result))
             (package-result-size result))
        (say "sha256 ~a" (package-result-checksum result))
        (say (if (host-backend-p backend)
                 "the executable inside is this machine's: the package is a real one"
                 "built here, but the executable inside is this machine's: it would not run there"))
        (say-target-facts backend application result)
        (say-files result)
        (terpri)
        result)
    (invalid-application (condition)
      (say "refused, no package:")
      (say-problems condition)
      (values nil condition))))
