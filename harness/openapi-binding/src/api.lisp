;;;; harness-demos-openapi-binding: the Items API, declared once.
;;;;
;;;; Each operation names schema-protocol schemas for its path, query and
;;;; body. ADD-OPERATION checks a request against them before the handler
;;;; runs; MAKE-DOCUMENT :ROUTER emits the same schemas. python/fastapi_items.py
;;;; is the same API in FastAPI.

(in-package #:harness-demos-openapi-binding)

;;; Schemas ---------------------------------------------------------------------

(sch:defschema item ()
  "What a client sends: POST /items, PUT /items/{item_id}."
  (name string :min-length 1)
  (price number :minimum 0)
  (tags (vector string) :default #()))

(sch:defschema item-out ()
  "A stored item."
  (id integer)
  (version integer)
  (name string)
  (price number)
  (tags (vector string)))

(sch:defschema item-page ()
  "GET /items."
  (total integer)
  (items (vector item-out)))

(sch:defschema item-path ()
  (item-id integer)
  (:key-style :snake))

(sch:defschema list-query ()
  (q string :optional t)
  (limit integer :minimum 1 :maximum 100 :default 10)
  (tag (vector string) :optional t))

(sch:defschema update-query ()
  "VERSION: optimistic concurrency; a stale one is the handler's 409."
  (version integer :minimum 1 :optional t))

(defun opt (instance slot)
  "SLOT of INSTANCE, NIL when an optional slot was not sent."
  (and (slot-boundp instance slot) (slot-value instance slot)))

;;; Store -------------------------------------------------------------------------

(defvar *store* (make-hash-table) "id → ITEM-OUT.")
(defvar *next-id* 0)
(defvar *store-lock* (bt:make-lock "items"))

(defun reset-store ()
  (bt:with-lock-held (*store-lock*)
    (clrhash *store*)
    (setf *next-id* 0)))

;;; What each handler got, for the output. Handlers run on Hunchentoot
;;; worker threads, so this is a global under a lock.

(defvar *handler-log* '())
(defvar *log-lock* (bt:make-lock "handler-log"))

(defun note (control &rest args)
  (bt:with-lock-held (*log-lock*)
    (push (apply #'format nil control args) *handler-log*)))

(defun take-notes ()
  (bt:with-lock-held (*log-lock*)
    (prog1 (reverse *handler-log*) (setf *handler-log* '()))))

(defun show-instance (instance)
  "#<ITEM {\"name\":…}>: the schema class and its JSON."
  (if instance
      (format nil "#<~a ~a>" (type-of instance) (json:encode (sch:dump instance)))
      "NIL"))

(defun show-bound (env)
  (note "handler got path ~a, query ~a, body ~a"
        (show-instance (oa:bound-path env))
        (show-instance (oa:bound-query env))
        (show-instance (oa:bound-body env))))

;;; Handlers -----------------------------------------------------------------------

(defun json-response (status value)
  (list status '(:content-type "application/json") (list (json:encode value))))

(defun problem (status title detail)
  "A plain RFC 9457 body for the handlers' own 404 / 409."
  (let ((ht (make-hash-table :test #'equal)))
    (setf (gethash "type" ht) "about:blank"
          (gethash "title" ht) title
          (gethash "status" ht) status
          (gethash "detail" ht) detail)
    (list status '(:content-type "application/problem+json") (list (json:encode ht)))))

(defun store-item (id version item)
  (setf (gethash id *store*)
        (make-instance 'item-out :id id :version version
                                 :name (slot-value item 'name)
                                 :price (slot-value item 'price)
                                 :tags (slot-value item 'tags))))

(defun create-item (env)
  (show-bound env)
  (let ((out (bt:with-lock-held (*store-lock*)
               (store-item (incf *next-id*) 1 (oa:bound-body env)))))
    (json-response 201 (sch:dump out))))

(defun page (query)
  "ITEM-PAGE for a LIST-QUERY instance."
  (let* ((q (opt query 'q))
         (tags (coerce (or (opt query 'tag) #()) 'list))
         (hits (bt:with-lock-held (*store-lock*)
                 (loop for id from 1 to *next-id*
                       for stored = (gethash id *store*)
                       when (and stored
                                 (or (null q) (search q (slot-value stored 'name)))
                                 (or (null tags)
                                     (intersection tags (coerce (slot-value stored 'tags) 'list)
                                                   :test #'string=)))
                         collect stored))))
    (make-instance 'item-page
                   :total (length hits)
                   :items (coerce (subseq hits 0 (min (length hits) (slot-value query 'limit)))
                                  'vector))))

(defun list-items (env)
  (show-bound env)
  ;; A schema instance as the result: BINDING-APP sends it as JSON, 200.
  (page (oa:bound-query env)))

(defun get-item (env)
  (show-bound env)
  (let ((it (bt:with-lock-held (*store-lock*)
              (gethash (slot-value (oa:bound-path env) 'item-id) *store*))))
    (if it it (problem 404 "Not Found" "no such item"))))

(defun update-item (env)
  (show-bound env)
  (let ((id (slot-value (oa:bound-path env) 'item-id))
        (want (opt (oa:bound-query env) 'version)))
    (bt:with-lock-held (*store-lock*)
      (let ((old (gethash id *store*)))
        (cond ((null old) (problem 404 "Not Found" "no such item"))
              ((and want (/= want (slot-value old 'version)))
               (problem 409 "Conflict" (format nil "version is ~d" (slot-value old 'version))))
              (t (store-item id (1+ (slot-value old 'version)) (oa:bound-body env))))))))

;;; A route that binds by hand: BIND-REQUEST under HANDLER-BIND. A bad query
;;; is not a 422 here: the USE-VALUE restart puts the defaults in its place.

(defparameter *lenient-spec*
  (oa:make-operation-spec :query 'list-query :operation-id "listItemsLenient"
                          :summary "GET /items, but a bad query falls back to the defaults"
                          :responses '((200 . item-page))))

(defun lenient-list (env)
  (multiple-value-bind (path query)
      (handler-bind ((oa:request-validation-error
                       (lambda (c)
                         (note "handler-bind saw ~a: ~{~a~^; ~}" (type-of c)
                               (mapcar (lambda (i)
                                         (format nil "~{~a~^.~} ~a"
                                                 (sch:schema-issue-path i)
                                                 (sch:schema-issue-message i)))
                                       (oa:request-validation-error-issues c)))
                         (note "invoking USE-VALUE with (:query <defaults>)")
                         (invoke-restart 'use-value
                                         (list :query (sch:parse 'list-query
                                                                 (make-hash-table :test #'equal)))))))
        (oa:bind-request *lenient-spec* env))
    (declare (ignore path))
    (note "handler got query ~a" (show-instance query))
    (json-response 200 (sch:dump (page query)))))

;;; The router ------------------------------------------------------------------------

(defun build-router ()
  (let ((r (srv:make-router :name "items")))
    (oa:add-operation r "/items" #'create-item
                      :method :post :name "create_item" :operation-id "createItem"
                      :summary "Create an item" :tags '("items")
                      :body 'item :responses '((201 . item-out)))
    (oa:add-operation r "/items" #'list-items
                      :method :get :name "list_items" :operation-id "listItems"
                      :summary "List items" :tags '("items")
                      :query 'list-query :responses '((200 . item-page)))
    (oa:add-operation r "/items/{item_id}" #'get-item
                      :method :get :name "get_item" :operation-id "getItem"
                      :tags '("items")
                      :path 'item-path
                      :responses '((200 . item-out) (404 . "No such item")))
    (oa:add-operation r "/items/{item_id}" #'update-item
                      :method :put :name "update_item" :operation-id "updateItem"
                      :tags '("items")
                      :path 'item-path :query 'update-query :body 'item
                      :responses '((200 . item-out) (404 . "No such item")
                                   (409 . "Stale version")))
    (srv:add-route r "/lenient/items" #'lenient-list
                   :name "lenient_items" :method :get
                   :properties (list :openapi *lenient-spec*))
    r))

(defvar *router* nil)
(defvar *document* nil)

(defun build-app ()
  "The router, with the document it describes at /openapi.json and /openapi.yaml."
  (setf *router* (build-router)
        *document* (oa:make-document :title "Items" :version "1.0.0" :router *router*))
  (oa:wrap-app (srv:router-app *router*) *document*))
