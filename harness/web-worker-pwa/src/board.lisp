(in-package #:web-worker-board)

;;; A departures board. The document comes from the page's own origin and is kept in a file.
;;; When there is a stored copy the program starts with it and asks nobody.

(defun condition-text (condition)
  (format nil "~a: ~a" (type-of condition) condition))

;;; The stored copy.

(defun board-file ()
  (merge-pathnames "departures.json" (storage:storage-mount storage:*storage*)))

(defun stored-board ()
  "The board in the file, or NIL when there is none."
  (when (path:exists-p (board-file))
    (json-protocol:decode (path:read-text (board-file)))))

(defun store-board (text)
  "Keep TEXT, the document. NIL when that is done, else why it is not kept, a string."
  (path:write-text (board-file) text)
  (handler-case (progn (storage:flush) *storage-problem*)
    (storage:storage-error (condition) (condition-text condition))))

;;; The request. The answer is a later message to the program: (:fetched board unsaved) or
;;; (:failed text).

(defun take-response (response)
  (hp:raise-for-status response)
  (let* ((text (encoding-protocol:decode (hp:response-body response) :encoding :utf-8))
         (board (json-protocol:decode text)))
    (list :fetched board (store-board text))))

(defun request-board ()
  (flet ((failed (condition) (list :failed (condition-text condition))))
    (handler-case
        (progn
          (hp:send-async hp:*http-backend* (hp:make-http-client hp:*http-backend*)
                         (hp:make-http-request
                          :method :get :url (config:get-string config:*config* "board.url")
                          ;; Refresh asks the server. Without this the browser may answer
                          ;; from its HTTP cache, with no network too.
                          :headers '(("cache-control" . "no-cache")))
                         :callback (lambda (response)
                                     (tell (handler-case (take-response response)
                                             (error (condition) (failed condition)))))
                         :error-callback (lambda (condition) (tell (failed condition))))
          nil)
      (error (condition) (failed condition)))))

;;; The program.

(defclass board () ()
  (:documentation "Model: (:board document :origin :stored or :fetched :asking boolean
:failure text :unsaved text)."))

(defmethod ui:ui-init ((program board))
  (let ((stored (stored-board)))
    (if stored
        (list :board stored :origin :stored)
        (values '(:asking t) (ui:effect #'request-board)))))

(defmethod ui:ui-update ((program board) model message)
  (destructuring-bind (kind &optional value unsaved) (if (consp message) message (list message))
    (ecase kind
      (:refresh (values (list* :asking t :failure nil model) (ui:effect #'request-board)))
      (:fetched (list :board value :origin :fetched :unsaved unsaved))
      (:failed (list* :asking nil :failure value model)))))

(defun departure-row (departure)
  (flet ((cell (name) (ui:text (gethash name departure) :key name)))
    (ui:stack (list (cell "time") (cell "to") (cell "platform"))
              :key (gethash "time" departure) :direction :horizontal)))

(defun origin-text (model)
  (cond ((null (getf model :board)) "Nothing is stored in this browser yet.")
        ((eq (getf model :origin) :stored) "This is the copy stored in this browser.")
        ((getf model :unsaved) "Fetched from the server, but not stored.")
        (t "Fetched from the server and stored in this browser.")))

(defmethod ui:ui-view ((program board) model)
  (let ((board (getf model :board))
        (asking (getf model :asking))
        (failure (getf model :failure))
        (unsaved (getf model :unsaved)))
    (ui:window
     (list (ui:text (if board
                        (format nil "Edition ~d, issued at ~a"
                                (gethash "edition" board) (gethash "issued" board))
                        "No board")
                    :key "edition")
           (ui:text (origin-text model) :key "origin")
           (ui:item-list (map 'list #'departure-row (if board (gethash "departures" board) #()))
                         :key "departures")
           (ui:button (if asking "Asking the server…" "Refresh")
                      :key "refresh" :on-click :refresh :busy asking)
           (ui:text "The request failed, with this condition:"
                    :key "failed" :visible (and failure t))
           (ui:code-block (or failure "") :key "failure" :visible (and failure t))
           (ui:code-block (or unsaved "") :key "unsaved" :visible (and unsaved t)))
     :key "main" :title "Departures")))
