(in-package #:harness-demos-open-url)

(defvar *failures* 0)

(defun check (label ok)
  (unless ok (incf *failures*))
  (format t "  [~:[FAIL~;ok~]] ~A~%" ok label))

(defun section (title) (format t "~&~%== ~A~%" title))

(defun recorder (file)
  "An opener that writes its arguments, one per line, to FILE: a child Lisp."
  (append (stack-process:fresh-image-command)
          (list "--non-interactive" "--no-sysinit" "--no-userinit"
                "--eval"
                (format nil "(with-open-file (s ~S :direction :output :if-exists :supersede) (format s \"~~{~~A~~%~~}\" (rest (member \"--url\" sb-ext:*posix-argv* :test (function equal)))))"
                        (uiop:native-namestring file))
                "--end-toplevel-options" "--url")))

(defun refused (url &rest keys)
  "The report and scheme when OPEN-URL refuses URL, or NIL."
  (handler-case (progn (apply #'stack-process:open-url url keys) nil)
    (stack-process:url-refused (c)
      (format t "  ~A~%" c)
      c)))

(defun show-system-opener ()
  (section "The system's program (named only, not started)")
  (let ((opener (let ((stack-process:*url-opener* nil)) (stack-process:find-url-opener))))
    (format t "  ~S~%" opener)
    (check "a program was found" (consp opener))))

(defun show-one-argument (file)
  (section "One argument, no shell")
  (let ((url "https://example.org/a%20b?q=%22x%22&next=$(id)&it='s';#top"))
    (format t "  (open-url ~S)~%" url)
    (check "open-url returned T" (eq t (stack-process:open-url url :timeout 60)))
    (let ((lines (uiop:read-file-lines file)))
      (format t "  the program got ~D argument~:P: ~{~A~^ | ~}~%" (length lines) lines)
      (check "the URL arrived unchanged as one argument" (equal (list url) lines)))))

(defun show-refusals ()
  (section "Refused before anything runs")
  (let* ((ran 0)
         (stack-process:*url-opener* (lambda (url) (declare (ignore url)) (incf ran))))
    (dolist (url '("file:///etc/passwd" "javascript:alert(1)" "C:\\Windows\\System32\\calc.exe"))
      (let ((c (refused url)))
        (check (format nil "~A" url)
               (and c (eq :scheme (stack-process:url-refused-reason c))))))
    (dolist (url (list "example.org" "http:///x" "http://x/a b" "http://x/\"&calc"
                       (format nil "http://x/~Cy" #\Newline)))
      (let ((c (refused url)))
        (check (prin1-to-string url)
               (and c (eq :syntax (stack-process:url-refused-reason c))))))
    (let ((c (refused "ftp://x/?token=s3cret")))
      (check "the report does not hold the URL"
             (and c (null (search "s3cret" (princ-to-string c))))))
    (check "no opener ran" (zerop ran))
    (section "The caller allows one more scheme")
    (stack-process:open-url "mailto:a@example.org" :schemes '("mailto"))
    (check "mailto: opened with :schemes" (= 1 ran))))

(defun show-missing-opener ()
  (section "A missing program, and USE-VALUE")
  (let ((stack-process:*url-opener* "no-such-opener")
        (shown nil))
    (handler-bind ((stack-process:url-opener-error
                     (lambda (c)
                       (format t "  ~A~%" c)
                       (use-value (lambda (url) (setf shown url)) c))))
      (stack-process:open-url "http://127.0.0.1:8080/"))
    (format t "  the application shows it itself: ~A~%" shown)
    (check "use-value took another opener" (equal "http://127.0.0.1:8080/" shown))))

(defun run-demos ()
  (setf *failures* 0)
  (format t "open-url, process-protocol ~A~%"
          (asdf:component-version (asdf:find-system "process-protocol")))
  (show-system-opener)
  (uiop:with-temporary-file (:pathname file)
    (let ((stack-process:*url-opener* (recorder file)))
      (show-one-argument file)))
  (show-refusals)
  (show-missing-opener)
  (format t "~%~:[~D check~:P failed~;all checks passed~]~%" (zerop *failures*) *failures*)
  (zerop *failures*))
