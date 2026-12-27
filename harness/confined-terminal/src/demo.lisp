(in-package #:harness-demos-confined-terminal)

(defvar *mismatches* 0)

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun check (label ok)
  (format t "~&  ~:[!! ~;ok ~]~a~%" ok label)
  (unless ok (incf *mismatches*)))

(defun read-all (pty)
  "What the child of PTY prints until it ends."
  (with-output-to-string (out)
    (loop for octets = (pty:pty-read pty :timeout 5)
          while octets
          do (write-string (remove #\Return (encoding-protocol:decode-octets octets :encoding :utf-8)) out))))

(defun trimmed (text) (string-trim '(#\Newline #\Space) text))

(defun demo-open-pty ()
  (section "1. A pty before its child: open-pty, pty-start")
  (let ((p (pty:open-pty :cols 100 :rows 30)))
    (unwind-protect
         (progn
           (format t "~&  the terminal has a name and no child yet~%")
           (check "its name is a device under /dev" (sc:terminal-device-name-p (pty:pty-terminal-name p)))
           (handler-case (progn (pty:pty-read p :timeout 1) (check "reading is refused" nil))
             (pty:pty-not-started-error (c)
               (format t "~&  reading now: ~a~%" (type-of c))
               (check "reading is refused" t)))
           (pty:pty-start p '("sh" "-c" "tty; stty size"))
           (let ((lines (uiop:split-string (trimmed (read-all p)) :separator '(#\Newline))))
             (check "the child's tty is that device" (equal (first lines) (pty:pty-terminal-name p)))
             (format t "~&  stty size in the child: ~a~%" (second lines))
             (check "30 rows, 100 columns" (equal (second lines) "30 100"))))
      (pty:pty-close p))))

(defun sh (tools command)
  (at:call-shell-tool tools "bash"
                      (json-protocol:encode (alexandria:plist-hash-table (list "command" command) :test 'equal))))

(defun try (tools label command expect)
  "Run COMMAND in the sandbox; its result must contain EXPECT."
  (let ((result (sh tools command)))
    (format t "~&  $ ~a~%~{    ~a~%~}" label
            (remove "" (uiop:split-string result :separator '(#\Newline)) :test #'string=))
    (check (format nil "says ~s" expect) (search expect result))))

(defun call-with-confined-tools (executor function)
  (let* ((area (uiop:ensure-directory-pathname
                (merge-pathnames (format nil "confined-terminal-~36r" (random (expt 36 8) (make-random-state t)))
                                 (uiop:temporary-directory)))))
    (ensure-directories-exist area)
    (let ((tools (at:make-shell-tools :root area :executor executor
                                      :confinement (sc:make-confinement :writable (list area) :read :system
                                                                        :network :none)
                                      :compute-backend (seatbelt:make-seatbelt-backend))))
      (unwind-protect (funcall function tools)
        (at:close-shell-tools tools)
        (uiop:delete-directory-tree area :validate (lambda (path) (search "confined-terminal-" (namestring path))))))))

(defun demo-own-terminal ()
  (section "2. A sandboxed command and its own terminal (agent-tools, the pty executor)")
  (pty:with-pty (other '("sleep" "60"))
    (call-with-confined-tools
     :pty
     (lambda (tools)
       (try tools "echo to-the-terminal > /dev/tty" "echo to-the-terminal > /dev/tty" "to-the-terminal")
       (try tools "stty size < /dev/tty" "stty size < /dev/tty" "50 512")
       (format t "~&  another terminal of the same user, opened by its name:~%")
       (try tools "exec 3<>/dev/ttysNNN"
            (format nil "if (exec 3<>~a) 2>/dev/null; then echo open; else echo refused; fi"
                    (pty:pty-terminal-name other))
            "refused")))))

(defun demo-no-terminal ()
  (section "3. The process executor: no pty, so no terminal")
  (call-with-confined-tools
   :process
   (lambda (tools)
     (try tools "exec 3<>/dev/tty"
          "if (exec 3<>/dev/tty) 2>/dev/null; then echo open; else echo refused; fi" "refused"))))

(defun run-demos ()
  (let ((*mismatches* 0))
    (format t "~&~{~a ~a~^, ~}~%"
            (loop for name in '("pty-protocol" "pty-backend-native" "compute-protocol"
                                "compute-backend-seatbelt" "agent-tools")
                  append (list name (asdf:component-version (asdf:find-system name)))))
    (demo-open-pty)
    (cond ((uiop:os-macosx-p)
           (demo-own-terminal)
           (demo-no-terminal))
          (t (format t "~&~%Parts 2 and 3 need Seatbelt (macOS): skipped.~%")))
    (format t "~&~%mismatches: ~d~%" *mismatches*)
    (zerop *mismatches*)))
