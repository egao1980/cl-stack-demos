(in-package #:harness-demos-git-remotes)

;;;; revision-backend-git: clone, fetch and push.
;;;; Two people, Alice and Bob, share a bare repository reached over file://.
;;;; The seed history and the local commits are made with the git CLI;
;;;; everything that talks to the remote goes through the backend.

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (label ok)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "  [~:[FAIL~;ok~]] ~A~%" ok label))

(defun section (n title)
  (format t "~%~D. ~A~%" n title))

(defun show (label value)
  (format t "  ~A~%    => ~S~%" label value))

(defun short (id) (if (stringp id) (subseq id 0 (min 10 (length id))) id))

(defun first-line (string)
  (subseq string 0 (or (position #\Newline string) (length string))))

(defun update-row (u)
  "A REMOTE-UPDATE as (ref old new status), ids shortened."
  (list (git:remote-update-ref u) (short (git:remote-update-old u))
        (short (git:remote-update-new u)) (git:remote-update-status u)))

(defun show-updates (label updates)
  (format t "  ~A~%" label)
  (if updates
      (dolist (u updates) (format t "    ~S~%" (update-row u)))
      (format t "    => NIL~%")))

(defun update-is (u ref old new status)
  (and (git:remote-update-p u)
       (equal ref (git:remote-update-ref u)) (equal old (git:remote-update-old u))
       (equal new (git:remote-update-new u)) (eq status (git:remote-update-status u))))

;;; ---- scratch repositories (git CLI) -----------------------------------

(defun native (p) (uiop:native-namestring p))

(defun git-cli (dir env &rest args)
  "Real git ARGS in DIR with ENV merged → stdout, trimmed; non-zero exit → error."
  (multiple-value-bind (code out err)
      (proc:run (cons "git" args) :directory dir :env env :output :string :error-output :string)
    (unless (zerop code) (error "git ~{~a~^ ~} exited ~a: ~a" args code err))
    (string-right-trim '(#\Newline) out)))

(defun isolated-env (home)
  "Own HOME and empty global config, fixed identity: never the user's git config."
  (let ((global (merge-pathnames ".gitconfig" home)))
    (ensure-directories-exist home)
    (with-open-file (s global :direction :output :if-exists :supersede) (write-string "" s))
    (list (cons "HOME" (native home))
          (cons "GIT_CONFIG_GLOBAL" (native global))
          (cons "GIT_CONFIG_NOSYSTEM" "1")
          (cons "GIT_AUTHOR_NAME" "Demo User") (cons "GIT_AUTHOR_EMAIL" "demo@example.invalid")
          (cons "GIT_COMMITTER_NAME" "Demo User") (cons "GIT_COMMITTER_EMAIL" "demo@example.invalid"))))

(defun commit-file (dir env name text message)
  "Write NAME in DIR, commit it → the new full commit id."
  (with-open-file (s (merge-pathnames name (uiop:ensure-directory-pathname dir)) :direction :output :if-exists :supersede)
    (write-line text s))
  (git-cli dir env "add" name)
  (git-cli dir env "commit" "-q" "-m" message)
  (git-cli dir env "rev-parse" "HEAD"))

(defun file-url (dir)
  (concatenate 'string "file://" (string-right-trim "/" (native dir))))

(defun make-root ()
  (let ((dir (uiop:ensure-directory-pathname
              (merge-pathnames (format nil "hd-git-remotes-~36r" (random (expt 36 8) (make-random-state t)))
                               (uiop:temporary-directory)))))
    (ensure-directories-exist dir)
    (truename dir)))

;;; ---- the demo -----------------------------------------------------------

(defun demo-clone (root env url ids)
  (section 1 "clone-repository: a working clone with progress, a bare shallow mirror")
  (let* ((calls '())
         (alice (git:clone-repository url (merge-pathnames "alice/" root) :env env
                                      :progress (lambda (phase done total)
                                                  (push (list phase done total) calls)))))
    (show "(git-store-p alice)" (git:git-store-p alice))
    (show "progress phases (last call of each)"
          (let ((seen '()))
            (dolist (c (reverse calls) (reverse seen))
              (let ((old (assoc (first c) seen :test #'string=)))
                (if old (setf (cdr old) (rest c)) (push c seen))))))
    (check "progress reports Receiving objects up to its total"
           (some (lambda (c) (and (string= (first c) "Receiving objects") (= (second c) (third c)))) calls))
    (check "HEAD of the clone = the remote's main"
           (equal (getf ids :c2) (git-cli (git:git-store-path alice) env "rev-parse" "HEAD")))
    (let ((mirror (git:clone-repository url (merge-pathnames "mirror.git/" root) :env env
                                        :bare t :depth 1)))
      (show "(git-store-bare-p mirror)" (git:git-store-bare-p mirror))
      (check ":bare t :depth 1 → a bare clone holding one commit"
             (and (git:git-store-bare-p mirror)
                  (equal "1" (string-trim '(#\Newline) (git:run-git mirror '("rev-list" "--count" "HEAD"))))))
      (git:close-git-store mirror))
    alice))

(defun demo-push (root env url ids)
  (section 2 "push-remote: Bob pushes a commit and a new branch")
  (let* ((bob (git:clone-repository
               url (merge-pathnames "bob/" root)
               :env env :permit-force (lambda (ref) (string= ref "refs/heads/release"))))
         (dir (git:git-store-path bob))
         (c3 (commit-file dir env "notes.txt" "Bob's notes" "Bob: notes")))
    (let ((u (git:push-remote bob :refspecs '("main"))))
      (show-updates "(push-remote bob :refspecs '(\"main\"))" u)
      (check "fast-forward, OLD = the remote's id before the push"
             (update-is (first u) "refs/heads/main" (getf ids :c2) c3 :fast-forward)))
    (let ((u (git:push-remote bob :refspecs '("main"))))
      (show-updates "same push again" u)
      (check "an unchanged ref is listed :up-to-date" (eq :up-to-date (git:remote-update-status (first u)))))
    (let ((u (git:push-remote bob :refspecs '("main:refs/heads/release"))))
      (show-updates "(push-remote bob :refspecs '(\"main:refs/heads/release\"))" u)
      (check "a new remote branch: OLD NIL" (update-is (first u) "refs/heads/release" nil c3 :new)))
    (values bob c3)))

(defun demo-fetch (alice bob ids)
  (section 3 "fetch-remote: Alice sees Bob's work; prune drops a deleted branch")
  (let ((u (git:fetch-remote alice)))
    (show-updates "(fetch-remote alice)" u)
    (check "main fast-forwards, release is new"
           (and (= 2 (length u))
                (some (lambda (x) (update-is x "refs/remotes/origin/main" (getf ids :c2) (getf ids :c3) :fast-forward)) u)
                (some (lambda (x) (update-is x "refs/remotes/origin/release" nil (getf ids :c3) :new)) u))))
  (show-updates "(fetch-remote alice) again" (git:fetch-remote alice))
  (let ((u (git:push-remote bob :refspecs '(":refs/heads/release"))))
    (show-updates "Bob: (push-remote bob :refspecs '(\":refs/heads/release\"))" u)
    (check "a deleted remote branch: NEW NIL" (eq :deleted (git:remote-update-status (first u)))))
  (let ((u (git:fetch-remote alice :prune t)))
    (show-updates "(fetch-remote alice :prune t)" u)
    (check "the pruned tracking ref is listed :deleted"
           (update-is (first u) "refs/remotes/origin/release" (getf ids :c3) nil :deleted))))

(defun demo-force-gate (origin env alice ids)
  "`+` and deletion refspecs ask the same permit; Alice's store has none."
  (dolist (refspec '("+main" ":main"))
    (multiple-value-bind (c force-offered)
        (block try
          (handler-bind ((git:push-rejected
                           (lambda (c) (return-from try (values c (and (find-restart 'rev:force c) t))))))
            (git:push-remote alice :refspecs (list refspec))
            (values nil nil)))
      (show (format nil "(push-remote alice :refspecs '(~S))" refspec) (and c (princ-to-string c)))
      (check (format nil "~S without the permit: push-rejected, no force restart, remote unchanged" refspec)
             (and c (not force-offered)
                  (equal (getf ids :c3) (git-cli origin env "rev-parse" "main")))))))

(defun demo-rejected (root env alice ids)
  (section 4 "push-rejected: Alice's main diverged; force only where permit-force-p allows")
  (let* ((dir (git:git-store-path alice))
         (origin (merge-pathnames "origin.git/" root))
         (c4 (commit-file dir env "draft.txt" "Alice's draft" "Alice: draft")))
    (multiple-value-bind (c force-offered)
        (block try
          (handler-bind ((git:push-rejected
                           (lambda (c) (return-from try (values c (and (find-restart 'rev:force c) t))))))
            (git:push-remote alice :refspecs '("main"))
            (values nil nil)))
      (show "(push-remote alice :refspecs '(\"main\"))" (and c (princ-to-string c)))
      (show "(list remote ref reason)" (and c (list (git:push-rejected-remote c) (git:push-rejected-ref c)
                                                     (git:push-rejected-reason c))))
      (check "push-rejected, a revision-error, reason non-fast-forward"
             (and (typep c 'rev:revision-error) (equal "non-fast-forward" (git:push-rejected-reason c))))
      (check "no force restart: the store was made without :permit-force" (not force-offered)))
    (check "the remote keeps Bob's commit" (equal (getf ids :c3) (git-cli origin env "rev-parse" "main")))
    (demo-force-gate origin env alice ids)
    (let ((gated (git:make-git-store dir :env env :permit-force (lambda (ref) (string= ref "main")))))
      (unwind-protect
           (let ((u (handler-bind ((git:push-rejected
                                     (lambda (c)
                                       (format t "  handler: ~A~%  -> invoke-restart 'rev:force (lease on ~A)~%"
                                               (git:push-rejected-reason c) (short (getf ids :c3)))
                                       (invoke-restart (find-restart 'rev:force c)))))
                      (git:push-remote gated :refspecs '("main")))))
             (show-updates "(push-remote gated :refspecs '(\"main\")) with :permit-force for main" u)
             (check "forced with a lease on the id ls-remote saw"
                    (update-is (first u) "refs/heads/main" (getf ids :c3) c4 :forced))
             (check "the remote's main is now Alice's commit" (equal c4 (git-cli origin env "rev-parse" "main"))))
        (git:close-git-store gated)))))

(defun demo-failures (alice)
  (section 5 "Failure paths: unknown remote, empty refspecs")
  (handler-case (progn (git:fetch-remote alice :remote "nope") (check "unknown remote refused" nil))
    (git:git-command-error (e)
      (show "(fetch-remote alice :remote \"nope\")" (first-line (princ-to-string e)))
      (check "git-command-error" t)))
  (handler-case (progn (git:push-remote alice :refspecs '()) (check "empty refspecs refused" nil))
    (type-error (e)
      (show "(push-remote alice :refspecs '())" (first-line (princ-to-string e)))
      (check "type-error before any git command" t))))

(defun run-demos ()
  (setf *checks* 0 *failures* 0)
  (format t "revision-backend-git ~A: clone-repository / fetch-remote / push-remote~%"
          (asdf:component-version (asdf:find-system "revision-backend-git")))
  (let* ((root (make-root))
         (env (isolated-env (merge-pathnames "home/" root)))
         (seed (merge-pathnames "seed/" root))
         (origin (merge-pathnames "origin.git/" root))
         (url (file-url origin))
         (ids '()))
    (unwind-protect
         (progn
           (ensure-directories-exist seed)
           (ensure-directories-exist origin)
           (git-cli origin env "init" "-q" "--bare" "-b" "main")
           (git-cli seed env "init" "-q" "-b" "main")
           (setf (getf ids :c1) (commit-file seed env "a.txt" "one" "first")
                 (getf ids :c2) (commit-file seed env "b.txt" "two" "second"))
           (git-cli seed env "push" "-q" url "main")
           (format t "~%Remote: a bare repository at ~A, main = ~A~%" url (short (getf ids :c2)))
           (let ((alice (demo-clone root env url ids)))
             (multiple-value-bind (bob c3) (demo-push root env url ids)
               (setf ids (list* :c3 c3 ids))
               (unwind-protect
                    (progn (demo-fetch alice bob ids)
                      (demo-rejected root env alice ids)
                      (demo-failures alice))
                 (git:close-git-store alice)
                 (git:close-git-store bob)))))
      (uiop:delete-directory-tree root :validate t :if-does-not-exist :ignore)))
  (format t "~%~D checks, ~D mismatches~%" *checks* *failures*)
  (zerop *failures*))
