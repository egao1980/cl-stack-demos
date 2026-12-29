(defun choose-value ()
  (let ((restart (find-restart 'use-value)))
    (if (miser-ext:restart-interactive-p restart)
        (invoke-restart-interactively restart)
        (invoke-restart restart 21))))

(format t "Caller supplied ~D~%"
        (restart-case (choose-value)
          (use-value (value) value)))

(format t "Reader supplied ~D~%"
        (restart-case (choose-value)
          (use-value (value)
            :interactive (lambda () (list 42))
            value)))
