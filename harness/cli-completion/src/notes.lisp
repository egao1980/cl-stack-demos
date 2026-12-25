;;;; notes, the dynamic app (cli-protocol 0.6.0, cli-protocol#17): its
;;;; completions are computed at TAB time from files in the current
;;;; directory. Loaded alone by the bin/notes wrapper the shells call back.

(defpackage #:harness-demos-cli-completion.notes
  (:use #:cl)
  (:local-nicknames (#:cli #:cli-protocol))
  (:export #:*notes-dir* #:make-dynamic-app #:notes-main))

(in-package #:harness-demos-cli-completion.notes)

(defvar *notes-dir* nil
  "Directory the callbacks read; NIL means the current directory.")

(defun notes-file (name)
  (merge-pathnames name (or *notes-dir* (uiop:getcwd))))

(defun remotes (incomplete)
  "sync arguments: one (name . url) per line \"NAME URL\" of ./remotes."
  (declare (ignore incomplete))
  (let ((file (notes-file "remotes")))
    (when (probe-file file)
      (loop for line in (uiop:read-file-lines file)
            for words = (uiop:split-string line :separator " ")
            when (first words)
              collect (cons (first words) (second words))))))

(defun note-names (incomplete)
  "open arguments: the names of the ./*.md notes."
  (declare (ignore incomplete))
  (sort (mapcar #'pathname-name
                (directory (merge-pathnames "*.md" (notes-file ""))))
        #'string<))

(defun tags (incomplete)
  "open --tag values: the lines of ./tags. No ./tags file is a FILE-ERROR."
  (declare (ignore incomplete))
  (with-open-file (in (notes-file "tags"))
    (loop for line = (read-line in nil) while line collect line)))

(defun make-dynamic-app ()
  "notes with values computed at TAB time."
  (cli-backend-clingon:use-clingon-backend)
  (flet ((cmd (name help &rest keys)
           (apply #'cli:make-command :name name :description help
                                     :handler (lambda (opts free) (list opts free))
                                     keys)))
    (cmd "notes" "Keep notes in Markdown"
         :options (list (cli:make-option :name "config" :long "config" :complete :file
                                         :help "Config file"))
         :subcommands
         (list (cmd "open" "Open a note"
                    :arguments 'note-names
                    :options (list (cli:make-option :name "tag" :long "tag" :complete 'tags
                                                    :help "Only notes with this tag")
                                   (cli:make-option :name "format" :long "format"
                                                    :kind :choice
                                                    :choices '("html" "pdf")
                                                    :help "Render as")))
               (cmd "sync" "Sync with a remote" :arguments 'remotes)))))

(defun notes-main ()
  "The binary: answers _NOTES_COMPLETE, else runs the command line (the words
after --end-toplevel-options)."
  (let ((tail (member "--end-toplevel-options" (uiop:raw-command-line-arguments)
                      :test #'string=)))
    (cli:main (make-dynamic-app)
              :argv (if tail (rest tail) (uiop:command-line-arguments)))))
