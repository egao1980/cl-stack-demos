(in-package #:harness-demos-command-lines)

(defvar *checks* 0)
(defvar *bad* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *bad*))
  (format t "  [~:[FAIL~;ok~]] ~A~%" ok label)
  ok)

(defun section (title)
  (format t "~%== ~A~%" title))

(defun show (label argv)
  (format t "  ~A~%    -> ~S~%" label argv)
  argv)

(defun naive-split (string)
  "What callers did before: split on single spaces."
  (uiop:split-string string :separator " "))

(defun grammars ()
  (section "parse-command-line: two grammars, no shell")
  (let ((posix (show "posix  echo 'a b' \"c\\\"d\" $HOME *"
                     (proc:parse-command-line "echo 'a b' \"c\\\"d\" $HOME *" :syntax :posix)))
        (windows (show "windows \"C:\\Program Files\\x.exe\" a\\\\\"b c\" C:\\dir\\"
                       (proc:parse-command-line "\"C:\\Program Files\\x.exe\" a\\\\\"b c\" C:\\dir\\"
                                                :syntax :windows))))
    (check "posix: quotes group, backslash escapes, no $ or glob expansion"
           (equal '("echo" "a b" "c\"d" "$HOME" "*") posix))
    (check "windows: CRT rules, a backslash not before a quote stays"
           (equal '("C:\\Program Files\\x.exe" "a\\b c" "C:\\dir\\") windows))
    (check "runs of spaces give no empty arguments"
           (equal '("ros" "+Q" "run") (proc:parse-command-line "ros   +Q  run" :syntax :posix)))))

(defun words ()
  (section "command-line-words: each word's span and quoted flag")
  (let* ((text "C:/Program Files/Git/bin/sh.exe -c \"echo hi\"")
         (ws (proc:command-line-words text :syntax :windows)))
    (format t "  ~S~%" text)
    (dolist (w ws)
      (format t "    ~3D-~3D ~:[unquoted~;quoted  ~] ~S~%"
              (proc:command-line-word-start w) (proc:command-line-word-end w)
              (proc:command-line-word-quoted-p w) (proc:command-line-word-text w)))
    (check "an unquoted word's span is its text"
           (every (lambda (w)
                    (or (proc:command-line-word-quoted-p w)
                        (string= (proc:command-line-word-text w)
                                 (subseq text (proc:command-line-word-start w)
                                         (proc:command-line-word-end w)))))
                  ws))))

(defun syntax-error ()
  (section "an unterminated quote (posix) is a process-error")
  (handler-case (proc:parse-command-line "deploy --token=s3cret 'prod" :syntax :posix)
    (proc:command-line-syntax-error (e)
      (format t "  ~A: ~A~%" (type-of e) e)
      (check "position is the opening quote"
             (= 22 (proc:command-line-syntax-error-position e)))
      (check "it is a process-error" (typep e 'proc:process-error))
      (check "the report names the program, not the arguments"
             (not (search "s3cret" (princ-to-string e)))))))

(defun program-search ()
  (section "resolve-command-line: the CreateProcess search (memory filesystem)")
  (let ((fs:*filesystem* (fs:make-memory-filesystem)))
    (fs:mkdir "/Program Files/Git/bin" :parents t)
    (fs:write-text "/Program Files/Git/bin/sh.exe" "x")
    (let* ((text "/Program Files/Git/bin/sh.exe -c 'echo hi'")
           (split (show "split on spaces" (naive-split text)))
           (argv (show "resolve-command-line"
                       (fs:resolve-command-line text :syntax :posix :pathext nil))))
      (check "split on spaces runs /Program" (equal "/Program" (first split)))
      (check "resolve-command-line finds the program with spaces"
             (equal '("/Program Files/Git/bin/sh.exe" "-c" "echo hi") argv))
      (check "a quoted program is never searched"
             (equal '("/Program" "Files/Git/bin/sh.exe")
                    (fs:resolve-command-line "'/Program' Files/Git/bin/sh.exe"
                                             :syntax :posix :pathext nil))))))

(defun run-program (argv)
  (let ((proc:*process-backend* (or proc:*process-backend*
                                    (process-backend-uiop:use-uiop-process-backend))))
    (multiple-value-bind (code out) (proc:run argv :output :string)
      (format t "  exit ~D, output ~S~%" code (string-right-trim '(#\Return #\Newline) out))
      (values code out))))

(defun real-run ()
  (section "a real program whose path holds a space")
  (if (uiop:os-windows-p)
      (let ((sh "C:/Program Files/Git/bin/sh.exe"))
        (if (not (fs:file-p sh))
            (format t "  skipped: ~A not installed~%" sh)
            (let ((argv (show (format nil "~A -c \"echo hello from sh\"" sh)
                              (fs:resolve-command-line
                               (format nil "~A -c \"echo hello from sh\"" sh)))))
              (check "argv[0] is the whole path" (equal sh (first argv)))
              (multiple-value-bind (code out) (run-program argv)
                (check "it ran" (and (eql 0 code) (search "hello from sh" out)))))))
      (fs:with-temp-directory (d :prefix "cmdline-demo-")
        (let* ((dir (fs:join d "my tools"))
               (script (fs:join dir "hello")))
          (fs:mkdir dir :parents t)
          (fs:write-text script (format nil "#!/bin/sh~%echo hello from $0~%"))
          (fs:fs-chmod (fs:path-filesystem script) (fs:path-pathname script) #o755)
          (let* ((text (format nil "~A x" (fs:as-posix script)))
                 (argv (show text (fs:resolve-command-line text))))
            (check "argv[0] is the whole path" (equal (fs:as-posix script) (first argv)))
            (multiple-value-bind (code out) (run-program argv)
              (check "it ran" (and (eql 0 code) (search "hello from" out)))))))))

(defun run-demos ()
  "Run every section; T when every check passed."
  (setf *checks* 0 *bad* 0)
  (format t "~A ~A on ~A, process-protocol ~A, cl-stack-pathlib ~A~%"
          (lisp-implementation-type) (lisp-implementation-version) (software-type)
          (asdf:component-version (asdf:find-system "process-protocol"))
          (asdf:component-version (asdf:find-system "cl-stack-pathlib")))
  (grammars)
  (words)
  (syntax-error)
  (program-search)
  (real-run)
  (format t "~%~D checks, ~D failed~%" *checks* *bad*)
  (zerop *bad*))
