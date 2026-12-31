(defpackage #:greeter
  (:use #:cl)
  (:export #:main))
(in-package #:greeter)

;;; `greeter': prints a greeting. `--where' also prints where the packaged program
;;; found its resource file, through app-package-runtime.

(defun print-resource ()
  (let ((path (app-package-runtime:resource-path "motto.txt")))
    (cond ((null path)
           (format t "not installed: no layout file beside the executable~%"))
          (t
           (format t "package format: ~(~a~)~%" (getf (app-package-runtime:layout) :format))
           (format t "resource: ~a~%" (uiop:native-namestring path))
           (format t "motto: ~a~%" (string-trim '(#\Return #\Newline)
                                                 (stack-pathlib:read-text path)))))))

(defun greet (options arguments)
  (declare (ignore arguments))
  (let ((every (stack-cli:get-option options :every)))
    (loop
      (format t "Hello, ~a!~%" (stack-cli:get-option options :name))
      (when (stack-cli:get-option options :where)
        (print-resource))
      (finish-output)
      (unless every (return))
      (sleep every))))

(defun make-app ()
  (stack-cli:make-command
   :name "greeter" :description "Print a greeting" :version "1.0.0"
   :options (list (stack-cli:make-option :name "name" :long "name" :short #\n
                                         :kind :string :key :name :default "world"
                                         :help "Who to greet")
                  (stack-cli:make-option :name "where" :long "where"
                                         :kind :flag :key :where
                                         :help "Also print where the resource file is")
                  (stack-cli:make-option :name "every" :long "every"
                                         :kind :integer :key :every
                                         :help "Greet again every so many seconds, as the service does"))
   :handler #'greet))

(defun main ()
  (cl-stack-cli:main (make-app)))
