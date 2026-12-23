(require :asdf)

(asdf:initialize-source-registry
 (list :source-registry
       (list :tree (uiop:getenv-absolute-directory "CL_REPOSITORY_CLIENT_DIR"))
       (list :tree (uiop:getenv-absolute-directory "CL_REPOSITORY_DEST"))
       :ignore-inherited-configuration))

(asdf:load-system "cl-repository-client")
(asdf:load-system "process-backend-uiop")
(asdf:load-system "bordeaux-threads")

(cl-repo:add-registry "https://ghcr.io" :namespace "egao1980/cl-systems")

(defun run-demo ()
  "Populate a private store, then load from its versioned registry in a fresh SBCL."
  (let* ((root (cl-repo:systems-root))
         (client-copy (asdf:system-source-file "bordeaux-threads")))
    (assert (not (uiop:subpathp client-copy root)))
    (format t "~&[ok] The parent already has bordeaux-threads outside the store~%")
    (multiple-value-bind (names form)
        (cl-repo:ensure-systems '("bordeaux-threads") :for-image :fresh)
      (assert (equal names '("bordeaux-threads")))
      (assert (equal form (nth-value 1 (cl-repo:ensure-systems names :for-image :fresh))))
      (format t "~&[ok] The second request returned the same registry~%")
      (let* ((cmd (or (process-protocol:fresh-image-command) (error "No fresh SBCL command")))
             (program
               (format nil "(progn (asdf:initialize-source-registry '~S)
                              (asdf:load-system \"bordeaux-threads\")
                              (dolist (s '(\"bordeaux-threads\" \"alexandria\"))
                                (assert (uiop:subpathp (asdf:system-source-file s) ~S)))
                              (write-line \"private-load-ok\"))"
                       form (truename root))))
        (multiple-value-bind (status out err)
            (process-protocol:run (append cmd (list "--eval" "(require :asdf)" "--eval" program))
                                  :output :string :error-output :string)
          (unless (and (zerop status) (search "private-load-ok" out))
            (error "Child failed ~D ~A ~A" status out err))
          (format t "~&[ok] The child loaded bordeaux-threads and alexandria from the private store~%"))))))

(run-demo)
