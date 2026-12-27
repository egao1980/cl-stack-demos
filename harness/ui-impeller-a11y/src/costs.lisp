(in-package #:harness-demos-ui-impeller-a11y)

;;; What accessibility costs, and what is refused with a condition.

(defun median (numbers)
  (nth (floor (length numbers) 2) (sort (copy-list numbers) #'<)))

(defun time-turns (stage count)
  "Change one label COUNT times -> medians in ms: the whole turn as the program's other thread
sees it, then the backend's own time for the update and the drawing."
  (loop for i from 1 to count
        for start = (get-internal-real-time)
        do (ui:ui-send (list :put :status (format nil "Turn ~d." i)) (stage-run stage))
           (on-ui (stage) t)
           (on-ui (stage) t)
        collect (/ (- (get-internal-real-time) start) (/ internal-time-units-per-second 1000.0)) into turns
        collect (first (getf (backend:impeller-frame-statistics (stage-backend stage)) :update)) into updates
        collect (first (getf (backend:impeller-frame-statistics (stage-backend stage)) :draw)) into draws
        finally (settle stage)
                (return (mapcar #'median (list turns updates draws)))))

(defun say-costs (stage label)
  (let ((statistics (backend:impeller-accessibility-statistics (stage-backend stage)))
        (times (time-turns stage 60)))
    (out "  ~a: ~(~s~)" label statistics)
    (out "  60 turns that change one label: median ~,1f ms a turn, of it ~,2f ms update and ~,2f ms drawing"
         (first times) (second times) (third times))
    statistics))

(defun cost-before (stage)
  (title "0. Nobody has asked: no tree is made")
  (let ((statistics (say-costs stage "statistics")))
    (check (and (eq (getf statistics :state) :waiting) (eql (getf statistics :trees) 0)
                (eql (getf statistics :updates) 0) (eql (getf statistics :requests) 0))
           "nothing is made before a client asks: ~s" statistics))
  (check (and (eql (told stage :trees) 0) (eql (told stage :updates) 0))
         "nor by the 60 turns"))

(defun cost-after (stage)
  (title "8. After the client's visit")
  (let* ((before (told stage :updates))
         (statistics (say-costs stage "statistics"))
         (sent (- (told stage :updates) before)))
    (check (and (eq (getf statistics :state) :active) (eql (getf statistics :trees) 1))
           "one whole tree was given: ~s" statistics)
    (check (null (getf statistics :error)) "no error of accessibility")
    (check (and (eql (getf statistics :refused) 0) (eql (getf statistics :dropped) 0))
           "nothing that reached the program was refused or lost")
    (out "  ~d updates were sent for the 60 turns" sent)
    (check (<= 1 sent 60) "at most one update a turn, not ~d" sent)
    (put stage :status "Lent to Bob: The Sea Atlas, 5 weeks.")
    (beat stage 2 "What it cost" :then-title "What the backend counted"
                                 :then (list "Before the client asked: nothing was made"
                                             (format nil "Whole trees given: ~d" (getf statistics :trees))
                                             (format nil "Updates during the visit: ~d" (getf statistics :updates))
                                             (format nil "Requests done: ~d, refused: ~d" (getf statistics :requests)
                                                     (getf statistics :refused))))))

(defun describe-refusal (condition)
  (out "  ~(~a~): ~a" (type-of condition) (one-line (princ-to-string condition))))

(defun refuse-a-client ()
  "On the person's desktop no client starts."
  (title "On this desktop no client starts")
  (handler-case (progn (desktop:require-private-desktop)
                       (check nil "a client is refused on this desktop"))
    (desktop:private-desktop-error (condition)
      (describe-refusal condition)
      (check (eq (desktop:private-desktop-error-reason condition) :not-private)
             "the reason is ~s" (desktop:private-desktop-error-reason condition)))))

(defun call-with-plain-window (function)
  "FUNCTION on the handle of a window of Windows' own class STATIC, never shown."
  (cffi:with-foreign-string (class "STATIC")
    (let ((window (cffi:foreign-funcall "CreateWindowExA"
                                        :uint32 0 :pointer class :pointer (cffi:null-pointer)
                                        :uint32 #x80000000 :int 0 :int 0 :int 200 :int 100
                                        :pointer (cffi:null-pointer) :pointer (cffi:null-pointer)
                                        :pointer (cffi:null-pointer) :pointer (cffi:null-pointer)
                                        :pointer)))
      (unwind-protect (funcall function (cffi:pointer-address window))
        (cffi:foreign-funcall "DestroyWindow" :pointer window :int)))))

(defun refuse-a-tree ()
  "What a backend with a mistake in it would meet. AccessKit itself ends the process for such a
tree; its Lisp layer looks first."
  (title "9. A tree that is none is refused before AccessKit sees it")
  (call-with-plain-window
   (lambda (window)
     (accesskit:with-accesskit-float-traps
       (accesskit:with-accesskit-adapter
           (adapter window
                    :tree (lambda ()
                            '(:root 1 :nodes ((:id 1 :role :window :label "Desk" :children (2))
                                              (:id 2 :role :button :label "Lend"))))
                    :action #'identity)
         ;; WM_GETOBJECT with UiaRootObjectId: the question with which a client begins
         (cffi:foreign-funcall "SendMessageW" :pointer (cffi:make-pointer window)
                                              :uint32 #x3D :uint64 0 :int64 -25 :int64)
         (flet ((update (&rest nodes)
                  (accesskit:update-accesskit-adapter adapter (lambda () (list :nodes nodes)))))
           (out "  an update whose button has a child, 7, that is nowhere")
           (let ((answer
                   (handler-bind
                       ((accesskit:accesskit-invalid-tree
                          (lambda (condition)
                            (describe-refusal condition)
                            (check (and (eq (accesskit:accesskit-invalid-tree-reason condition)
                                            :missing-child)
                                        (equal (accesskit:accesskit-invalid-tree-ids condition) '(7)))
                                   "the reason is ~s"
                                   (accesskit:accesskit-invalid-tree-reason condition))
                            (let ((restart (find-restart 'continue condition)))
                              (out "  restart continue: ~a" restart)
                              (invoke-restart restart)))))
                     (update '(:id 2 :role :button :label "Lend" :children (7))))))
             (out "  the update answers ~s" answer)
             (check (null answer) "nothing was sent"))
           (let ((answer (update '(:id 2 :role :button :label "Lend it"))))
             (out "  the next one, a new label, answers ~s: the client still has its tree" answer)
             (check (eq answer t) "the adapter goes on"))))))))
