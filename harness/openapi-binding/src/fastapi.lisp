;;;; Section 8: the same requests against this server and against FastAPI.
;;;;
;;;; cases.json holds the requests. python/fastapi_items.py serves the same
;;;; API in FastAPI on loopback, sends them with httpx and writes
;;;; python/fastapi-output.json (regenerate: see README). Here they go over
;;;; HTTP to the Lisp server, from an empty store, and the two are compared:
;;;; status, the 422 error locations, and the JSON of each 2xx body.

(in-package #:harness-demos-openapi-binding)

(defparameter +known-differences+
  ;; case name → why the two answer differently. By design in openapi-protocol 0.2.0.
  '(("bad-json" "known: not JSON is 400 here, 422 (loc body.<offset>) in FastAPI")
    ("unknown-field" "known: schema-protocol forbids unknown fields; Pydantic ignores them")
    ("form-body" "by design: 415 for a non-JSON media type; FastAPI tries JSON, 422")
    ("too-large" "by design: 413 over 1 MiB; FastAPI has no body limit")))

(defun read-json-file (name)
  (json:decode (uiop:read-file-string (project-file name))))

(defun json-equal (a b)
  "JSON values equal: numbers by =, objects regardless of key order."
  (cond ((and (numberp a) (numberp b)) (= a b))
        ((and (hash-table-p a) (hash-table-p b))
         (and (= (hash-table-count a) (hash-table-count b))
              (loop for k being the hash-keys of a using (hash-value v)
                    always (multiple-value-bind (w found) (gethash k b)
                             (and found (json-equal v w))))))
        ((and (vectorp a) (vectorp b) (not (stringp a)) (not (stringp b)))
         (and (= (length a) (length b)) (every #'json-equal a b)))
        (t (equal a b))))

(defun send-case (case)
  "→ status, sorted locs, decoded 2xx body (or NIL)."
  (let ((method (intern (string-upcase (gethash "method" case)) :keyword))
        (path (gethash "path" case)))
    (multiple-value-bind (status body)
        (multiple-value-call #'fetch method path
          (multiple-value-bind (json found) (gethash "json" case)
            (if found (values :json json) (values)))
          (if (gethash "raw" case) (values :raw (gethash "raw" case)) (values))
          (if (gethash "big" case)
              (values :json (obj "name" (make-string (gethash "big" case) :initial-element #\x)
                                 "price" 1))
              (values))
          (if (gethash "content_type" case)
              (values :content-type (gethash "content_type" case))
              (values)))
      (values status
              (if (= status 422) (locs body) '())
              (and (<= 200 status 299) (json:decode body))))))

(defun demo-fastapi ()
  (let* ((cases (read-json-file "cases.json"))
         (gold (read-json-file "python/fastapi-output.json"))
         (fa (gethash "cases" gold))
         (same 0) (known 0) (diff 0))
    (out "FastAPI ~a, Pydantic ~a, uvicorn ~a (python/fastapi-output.json, from~%"
         (gethash "fastapi" gold) (gethash "pydantic" gold) (gethash "uvicorn" gold))
    (out "python/fastapi_items.py over loopback). ~d requests from cases.json, an empty store:~%~%"
         (length cases))
    (reset-store)
    (out "  ~18a ~4a ~4a  ~a~%" "case" "lisp" "fapi" "422 locations (lisp | fastapi), notes")
    (loop for case across cases
          for f across fa
          for name = (gethash "name" case)
          do (multiple-value-bind (status locs body) (send-case case)
               (let* ((f-status (gethash "status" f))
                      (f-locs (coerce (gethash "locs" f) 'list))
                      (f-body (gethash "body" f))
                      (bodies-ok (or (null body) (null f-body) (json-equal body f-body)))
                      (agree (and (= status f-status) (equal locs f-locs) bodies-ok))
                      (why (second (assoc name +known-differences+ :test #'string=)))
                      (mark (cond (agree (incf same) "same")
                                  (why (incf known) "KNOWN")
                                  (t (incf diff) "DIFF"))))
                 (out "  ~18a ~4d ~4d  ~a~%" name status f-status
                      (cond ((and (null locs) (null f-locs))
                             (if (and body f-body) (if bodies-ok "2xx bodies equal" "2xx BODIES DIFFER") ""))
                            ((equal locs f-locs) (format nil "~{~a~^ ~}" locs))
                            (t (format nil "~{~a~^ ~} | ~{~a~^ ~}" locs f-locs))))
                 (unless agree (out "  ~18a ~a ~@[~a~]~%" "" mark why))
                 (check (or agree (and why t)) t (format nil "fastapi ~a" name)))))
    (take-notes)
    (out "~%  ~d same, ~d known differences, ~d unexplained~%" same known diff)
    (let ((detail (gethash "detail" (find "all-three-wrong" fa
                                          :key (lambda (f) (gethash "name" f)) :test #'string=))))
      (out "~%FastAPI's 422 for all-three-wrong (its \"detail\" list; ours is \"errors\" in problem+json):~%")
      (loop for e across detail
            do (out "    loc ~a  msg ~s  input ~a~%"
                    (json:encode (gethash "loc" e)) (gethash "msg" e)
                    (json:encode (gethash "input" e)))))))
