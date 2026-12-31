(defpackage #:harness-demos-cli-facade/counter
  (:use #:cl)
  (:export #:make-app
           #:toplevel
           #:no-such-file
           #:skip-file))
(in-package #:harness-demos-cli-facade/counter)

;;; `counter': a small command-line program. Every package it uses came with
;;; cl-stack-cli: stack-cli (arguments), stack-log, stack-config, stack-process,
;;; stack-pathlib.

(define-condition no-such-file (error)
  ((name :initarg :name :reader no-such-file-name))
  (:report (lambda (condition stream)
             (format stream "no such file: ~a" (no-such-file-name condition)))))

;; 66 is EX_NOINPUT in sysexits.h.
(defmethod cl-stack-cli:condition-exit-code ((condition no-such-file))
  66)

(defun environment-alist ()
  ;; cl-stack-config reads the environment by itself on SBCL only
  ;; (cl-stack-config#20); process-protocol lists it on every Lisp.
  (mapcar (lambda (entry)
            (let ((split (position #\= entry :start 1)))
              (cons (subseq entry 0 split)
                    (if split (subseq entry (1+ split)) ""))))
          (stack-process:environment)))

(defun unit (options)
  "What to count: --unit, else `unit' in the --config file with COUNTER_UNIT
over it, else lines."
  (or (stack-cli:get-option options :unit)
      (let ((file (stack-cli:get-option options :config)))
        (and file
             (stack-config:get-string
              ;; a pathname: cl-stack-config#19
              (stack-config:load (uiop:parse-native-namestring file)
                                 :prefix "COUNTER" :environ (environment-alist))
              "unit" :default nil)))
      "lines"))

(defun count-text (text unit)
  (cond ((string= unit "lines") (count #\Newline text))
        ((string= unit "words")
         (length (remove "" (uiop:split-string text :separator '(#\Space #\Newline #\Tab #\Return))
                         :test #'string=)))
        ((string= unit "chars") (length text))
        (t (error 'stack-cli:cli-usage-error
                  :message (format nil "cannot count ~s (lines, words, chars)" unit)))))

(defun count-file (name unit)
  "The count for the file NAME, or NIL when the SKIP-FILE restart is taken."
  (let ((path (stack-pathlib:path name)))
    (restart-case
        (progn
          (unless (stack-pathlib:exists-p path)
            (error 'no-such-file :name name))
          (count-text (stack-pathlib:read-text path) unit))
      (skip-file ()
        :report "Leave this file out."
        nil))))

(defun count-files (options files)
  (let ((unit (unit options))
        (total 0))
    (stack-log:info "counting" :unit unit :files (length files))
    (handler-bind ((no-such-file
                     (lambda (condition)
                       (when (stack-cli:get-option options :skip-missing)
                         (stack-log:warn "skipped" :file (no-such-file-name condition))
                         (invoke-restart 'skip-file)))))
      (dolist (file files)
        (let ((n (count-file file unit)))
          (when n
            (incf total n)
            (format t "~6d ~a~%" n file)))))
    (format t "~6d ~a in all~%" total unit)))

(defun where (options arguments)
  (declare (ignore options arguments))
  (multiple-value-bind (code output)
      (stack-process:run (if (stack-process:windows-p)
                             '("cmd" "/c" "echo" "a child process of counter")
                             '("echo" "a child process of counter"))
                         :output :string)
    (format t "the child wrote: ~a~%the child's exit code: ~d~%"
            (string-trim '(#\Space #\Return #\Newline) output) code)))

(defun make-app ()
  (stack-cli:make-command
   :name "counter"
   :description "Count lines, words or characters"
   :version "0.1.0"
   :options (list (cl-stack-cli:log-level-option :env "COUNTER_LOG_LEVEL"))
   :subcommands
   (list (stack-cli:make-command
          :name "count" :description "Count in the given files"
          :options (list (stack-cli:make-option :name "unit" :long "unit" :short #\u
                                                :kind :string :key :unit
                                                :help "lines, words or chars")
                         (stack-cli:make-option :name "config" :long "config"
                                                :kind :string :key :config
                                                :help "A TOML file with `unit'; COUNTER_UNIT overrides it")
                         (stack-cli:make-option :name "skip-missing" :long "skip-missing"
                                                :kind :flag :key :skip-missing
                                                :help "Leave out files that do not exist"))
          :handler #'count-files)
         (stack-cli:make-command :name "where" :description "Run a child process"
                                 :handler #'where))))

(defun toplevel (&optional (argv (uiop:command-line-arguments)))
  (cl-stack-cli:main (make-app) :argv argv))
